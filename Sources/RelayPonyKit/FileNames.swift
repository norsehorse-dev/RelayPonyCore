//
//  FileNames.swift
//  RelayPonyKit
//
//  Filename hygiene for received files. The manifest carries a name the sender chose, and the
//  receiver writes a file by that name; without sanitisation a hostile or malformed name like
//  "../../secret" or "/etc/passwd" could escape the intended directory. Reduces any input to a
//  single safe path segment. Ported from the Android FileNames.
//

import Foundation

public enum FileNames {

    /// Reduce `displayName` to a single safe filename segment, or `fallback` if nothing usable
    /// remains.
    public static func sanitize(_ displayName: String?, fallback: String = "file.bin") -> String {
        let name = displayName ?? ""

        // Keep only the last path segment, dropping any directory components (either separator).
        let afterSlash = name.range(of: "/", options: .backwards)
            .map { String(name[$0.upperBound...]) } ?? name
        let lastSegment = afterSlash.range(of: "\\", options: .backwards)
            .map { String(afterSlash[$0.upperBound...]) } ?? afterSlash

        // Replace path separators and control characters with underscore.
        var scalars = String.UnicodeScalarView()
        for scalar in lastSegment.unicodeScalars {
            if scalar == "/" || scalar == "\\" || scalar.value <= 0x1f {
                scalars.append("_")
            } else {
                scalars.append(scalar)
            }
        }

        let cleaned = String(scalars)
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))

        return cleaned.isEmpty ? fallback : cleaned
    }
}
