import Foundation
import NIOCore
import Crypto

/// Wire-level constants and helpers for Wired 1.1 (Zanka Software RFC 2).
public enum Wired {
    static let EOT: UInt8 = 0x04
    static let FS: UInt8 = 0x1C
    static let SP: UInt8 = 0x20
    static let fs = "\u{1C}"
    static let gs = "\u{1D}"
    static let rs = "\u{1E}"

    public static let defaultPort = 2000
    public static let publicChat: UInt32 = 1
    public static let checksumLength = 1_048_576
    public static let partialSuffix = ".WiredTransfer"

    public static func sha1Hex(_ string: String) -> String {
        hex(Insecure.SHA1.hash(data: Data(string.utf8)))
    }

    static func hex<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// The "Wired checksum": SHA-1 of the first megabyte of a file.
    public static func checksum(of url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        var hasher = Insecure.SHA1()
        var remaining = checksumLength
        while remaining > 0 {
            guard let chunk = try? handle.read(upToCount: min(65536, remaining)), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
            remaining -= chunk.count
        }
        return hex(hasher.finalize())
    }

    static func fileSize(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }
}

/// One message from the server: a three-digit code and its FS-separated fields.
public struct WiredMessage: CustomStringConvertible {
    public let code: Int
    public let fields: [String]

    public subscript(index: Int) -> String { index < fields.count ? fields[index] : "" }

    func int(_ index: Int) -> Int { Int(self[index]) ?? 0 }
    func id(_ index: Int) -> UInt32 { UInt32(self[index]) ?? 0 }
    func int64(_ index: Int) -> Int64 { Int64(self[index]) ?? 0 }
    func bool(_ index: Int) -> Bool { self[index] == "1" }
    func date(_ index: Int) -> Date? { WiredDate.parse(self[index]) }

    init?(frame: ByteBuffer) {
        guard let bytes = frame.getBytes(at: frame.readerIndex, length: frame.readableBytes), bytes.count >= 3 else { return nil }
        guard let code = Int(String(decoding: bytes.prefix(3), as: UTF8.self)) else { return nil }
        self.code = code
        if bytes.count > 4, bytes[3] == Wired.SP {
            fields = bytes[4...].split(separator: Wired.FS, omittingEmptySubsequences: false)
                .map { String(decoding: $0, as: UTF8.self) }
        } else {
            fields = []
        }
    }

    init(code: Int, fields: [String]) {
        self.code = code
        self.fields = fields
    }

    public var description: String { "\(code) \(fields.joined(separator: " | "))" }
}

enum WiredDate {
    private static let lock = NSLock()
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ string: String) -> Date? {
        lock.lock(); defer { lock.unlock() }
        return plain.date(from: string) ?? withFraction.date(from: string)
    }
}

/// Splits the incoming byte stream into EOT-terminated frames.
final class EOTFrameDecoder: ByteToMessageDecoder {
    typealias InboundOut = ByteBuffer

    func decode(context: ChannelHandlerContext, buffer: inout ByteBuffer) throws -> DecodingState {
        let view = buffer.readableBytesView
        guard let index = view.firstIndex(of: Wired.EOT) else {
            if buffer.readableBytes > 64 * 1024 * 1024 { throw FrameTooLong() }
            return .needMoreData
        }
        let frame = buffer.readSlice(length: index - view.startIndex)!
        buffer.moveReaderIndex(forwardBy: 1)
        context.fireChannelRead(wrapInboundOut(frame))
        return .continue
    }

    struct FrameTooLong: Error {}
}

enum Encode {
    static func command(_ name: String, _ fields: [String], allocator: ByteBufferAllocator) -> ByteBuffer {
        var buffer = allocator.buffer(capacity: name.utf8.count + 2 + fields.reduce(0) { $0 + $1.utf8.count + 1 })
        buffer.writeString(name)
        if !fields.isEmpty {
            buffer.writeInteger(Wired.SP)
            for (i, field) in fields.enumerated() {
                if i > 0 { buffer.writeInteger(Wired.FS) }
                // Control characters would break framing; strip the two that matter.
                buffer.writeString(field.replacingOccurrences(of: "\u{04}", with: "")
                    .replacingOccurrences(of: "\u{1C}", with: ""))
            }
        }
        buffer.writeInteger(Wired.EOT)
        return buffer
    }
}

/// Paths are always "/a/b" style on the wire.
public enum WiredPath {
    public static func join(_ dir: String, _ name: String) -> String {
        dir == "/" || dir.isEmpty ? "/" + name : dir + "/" + name
    }

    /// The components of a path. It is split at every "/" byte, the way the
    /// file system does it. Splitting a String by Character would miss a "/"
    /// that forms one Character with a combining mark next to it.
    public static func components(_ path: String) -> [String] {
        path.utf8.split(separator: UInt8(ascii: "/")).map { String(decoding: $0, as: UTF8.self) }
    }

    public static func parent(_ path: String) -> String {
        "/" + components(path).dropLast().joined(separator: "/")
    }

    public static func name(_ path: String) -> String {
        components(path).last ?? "/"
    }

    /// Whether a path sent by a server can name a file or folder: it has at
    /// least one component, none is "." or "..", and it contains no NUL. Names
    /// from listings end up in local paths when downloading, so anything else
    /// is refused.
    static func isItemPath(_ path: String) -> Bool {
        let components = components(path)
        return !components.isEmpty && !path.utf8.contains(0) && !components.contains { $0 == "." || $0 == ".." }
    }
}
