//
//  NWConnectionTransport.swift
//  RelayPonyKit
//
//  Adapts a Network framework NWConnection to the synchronous ByteReader / ByteWriter abstraction
//  by blocking the calling thread on each send and receive with a semaphore. The session runs on a
//  background thread and blocks here; the connection's own callbacks fire on a separate queue, so
//  there is no deadlock. This is the whole reason Phase 4b-i existed: with the byte abstraction in
//  place, the bridge to NWConnection is this one small class.
//

import Foundation
import Network

public enum TransportError: Error, Equatable {
    case timeout
    case notReady
    case cancelled
}

/// A lock-protected box so completion handlers (which are @Sendable) can hand a result back to the
/// blocked caller without capturing a mutable local.
private final class ResultBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

public final class NWConnectionTransport: ByteReader, ByteWriter, @unchecked Sendable {

    private let connection: NWConnection
    private let queue: DispatchQueue
    private let readyGate = DispatchSemaphore(value: 0)
    private let state = ResultBox<(ready: Bool, error: Error?)>((false, nil))

    public init(connection: NWConnection, queue: DispatchQueue = DispatchQueue(label: "relaypony.connection")) {
        self.connection = connection
        self.queue = queue
    }

    /// Start the connection and block until it is ready, or throw on failure or timeout.
    public func start(timeout: TimeInterval = 15) throws {
        connection.stateUpdateHandler = { [weak self] newState in
            guard let self else { return }
            switch newState {
            case .ready:
                if self.state.value.error == nil { self.state.value = (true, nil) }
                self.readyGate.signal()
            case .failed(let error):
                if !self.state.value.ready { self.state.value = (false, error) }
                self.readyGate.signal()
            case .cancelled:
                if !self.state.value.ready && self.state.value.error == nil {
                    self.state.value = (false, TransportError.cancelled)
                }
                self.readyGate.signal()
            default:
                break  // setup, preparing, waiting
            }
        }
        connection.start(queue: queue)

        if readyGate.wait(timeout: .now() + timeout) == .timedOut {
            connection.cancel()
            throw TransportError.timeout
        }
        let snapshot = state.value
        if let error = snapshot.error { throw error }
        guard snapshot.ready else { throw TransportError.notReady }
    }

    public func cancel() {
        connection.cancel()
    }

    // MARK: - ByteWriter

    public func write(_ data: Data) throws {
        if data.isEmpty { return }
        let semaphore = DispatchSemaphore(value: 0)
        let errorBox = ResultBox<Error?>(nil)
        connection.send(content: data, completion: .contentProcessed { error in
            errorBox.value = error
            semaphore.signal()
        })
        semaphore.wait()
        if let error = errorBox.value { throw error }
    }

    // MARK: - ByteReader

    public func read(maxLength: Int) throws -> Data {
        let semaphore = DispatchSemaphore(value: 0)
        let dataBox = ResultBox<Data>(Data())
        let errorBox = ResultBox<Error?>(nil)
        connection.receive(minimumIncompleteLength: 1, maximumLength: max(1, maxLength)) { data, _, _, error in
            if let data { dataBox.value = data }
            errorBox.value = error
            semaphore.signal()
        }
        semaphore.wait()
        if let error = errorBox.value { throw error }
        return dataBox.value  // empty == EOF, which is the ByteReader contract
    }
}
