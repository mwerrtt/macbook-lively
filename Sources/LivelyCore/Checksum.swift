import CryptoKit
import Foundation

public enum Checksum {
    public static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Finds the digest for `name` in a `sha256sum`-style listing.
    public static func expected(for name: String, in listing: String) -> String? {
        for line in listing.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, fields[0].count == 64 else { continue }
            var file = String(fields[fields.count - 1])
            if file.hasPrefix("*") { file.removeFirst() }
            if (file as NSString).lastPathComponent == name { return fields[0].lowercased() }
        }
        return nil
    }
}
