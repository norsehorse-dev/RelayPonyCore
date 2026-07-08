//
//  BonjourTransport.swift
//  RelayPonyKit
//
//  mDNS / DNS-SD advertisement and discovery over `_relaypony._tcp`, the shared-Wi-Fi interop path.
//  The receiver advertises with an NWListener carrying the `name` and `rcpt` TXT records and binds an
//  ephemeral port; the sender browses with an NWBrowser and resolves peers from those TXT records.
//  This matches the Android NsdDiscovery, so iPhone and Android find each other.
//

import Foundation
import Network

public let relayPonyServiceType = "_relaypony._tcp"

/// Network parameters shared by the listener, browser, and outbound connection. Peer-to-peer is on,
/// so two iPhones can connect over Apple's peer-to-peer Wi-Fi with no shared router, the way AirDrop
/// does, while ordinary infrastructure Wi-Fi (including Android over the same service) keeps working
/// as the fallback. Enabling this is purely additive: it adds a path, it does not remove one.
public enum RelayPonyNetwork {
    public static func parameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        return parameters
    }
}

/// A discovered peer: its display name, its recipient handle (`age1...` from the `rcpt` TXT record),
/// and the endpoint to connect to.
public struct DiscoveredPeer: Identifiable, Sendable, Equatable {
    public let name: String
    public let recipientHandle: String
    public let endpoint: NWEndpoint
    public var id: String { recipientHandle }
}

/// Receiver side: advertises the service and hands each inbound connection to a callback.
public final class BonjourListener: @unchecked Sendable {

    private let deviceName: String
    private let recipientHandle: String
    private let queue = DispatchQueue(label: "relaypony.listener")
    private var listener: NWListener?

    public init(deviceName: String, recipientHandle: String) {
        self.deviceName = deviceName
        self.recipientHandle = recipientHandle
    }

    public func start(
        onConnection: @escaping @Sendable (NWConnection) -> Void,
        onError: @escaping @Sendable (Error) -> Void
    ) {
        do {
            let listener = try NWListener(using: RelayPonyNetwork.parameters())
            let txt = NWTXTRecord(["name": deviceName, "rcpt": recipientHandle])
            listener.service = NWListener.Service(
                name: nil,
                type: relayPonyServiceType,
                domain: nil,
                txtRecord: txt.data
            )
            listener.stateUpdateHandler = { state in
                if case .failed(let error) = state { onError(error) }
            }
            listener.newConnectionHandler = { connection in
                onConnection(connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            onError(error)
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }
}

/// Sender side: browses for peers and reports the current set whenever it changes.
public final class BonjourBrowser: @unchecked Sendable {

    private let queue = DispatchQueue(label: "relaypony.browser")
    private var browser: NWBrowser?

    public init() {}

    public func start(onPeers: @escaping @Sendable ([DiscoveredPeer]) -> Void) {
        let descriptor = NWBrowser.Descriptor.bonjourWithTXTRecord(type: relayPonyServiceType, domain: nil)
        let browser = NWBrowser(for: descriptor, using: RelayPonyNetwork.parameters())
        browser.browseResultsChangedHandler = { results, _ in
            let peers: [DiscoveredPeer] = results.compactMap { result in
                guard case let .bonjour(txtRecord) = result.metadata else { return nil }
                let dictionary = txtRecord.dictionary
                guard let handle = dictionary["rcpt"], !handle.isEmpty else { return nil }
                let name = dictionary["name"] ?? Self.serviceName(from: result.endpoint) ?? handle
                return DiscoveredPeer(name: name, recipientHandle: handle, endpoint: result.endpoint)
            }
            onPeers(peers)
        }
        browser.start(queue: queue)
        self.browser = browser
    }

    public func stop() {
        browser?.cancel()
        browser = nil
    }

    private static func serviceName(from endpoint: NWEndpoint) -> String? {
        if case let .service(name, _, _, _) = endpoint { return name }
        return nil
    }
}
