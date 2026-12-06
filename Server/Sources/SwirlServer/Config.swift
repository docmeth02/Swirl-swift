import Foundation

/// Server settings, stored as `swirl.json` in the server root. Every key is
/// optional; anything missing falls back to the default shown here.
public struct ServerConfig: Codable {
    public var name = "Swirl"
    public var description = "A Wired 1.1 server written in Swift"
    /// Address to listen on. "::" listens on IPv6 and IPv4 where the system allows it.
    public var address = "::"
    /// Control port. The transfer port is always `port + 1` (RFC 2 §1.3).
    public var port = 2000
    /// Paths are relative to the server root unless absolute.
    public var filesDirectory = "files"
    public var bannerFile = "banner.png"
    public var certificateFile = "certificate.pem"
    public var privateKeyFile = "private-key.pem"
    /// "1.0", "1.1", "1.2" or "1.3". Classic Wired 1.x clients only speak TLS 1.0.
    public var minimumTLSVersion = "1.0"
    /// Adds plain-RSA AES-CBC suites that 2004-era OpenSSL clients need.
    public var allowLegacyCiphers = true
    /// Seconds without activity before a user is shown as idle.
    public var idleTime = 600
    /// Seconds a BAN keeps an IP address out.
    public var banTime = 900
    /// Maximum number of news posts kept; 0 keeps everything.
    public var newsLimit = 0
    /// Server-wide simultaneous transfers; the rest wait in the queue.
    public var totalDownloads = 10
    public var totalUploads = 10
    /// Seconds a new connection has to log in before it is closed; 0 waits forever.
    public var loginTimeout = 30
    /// Seconds a transfer may wait for its client: to connect to the transfer
    /// port after a 400, to send TRANSFER, and then to send or take more data.
    /// 0 waits forever.
    public var transferTimeout = 30
    public var showDotFiles = false
    /// Advertise the server on the local network with Bonjour (macOS only).
    public var bonjour = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ServerConfig()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? d.name
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? d.description
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? d.address
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? d.port
        filesDirectory = try c.decodeIfPresent(String.self, forKey: .filesDirectory) ?? d.filesDirectory
        bannerFile = try c.decodeIfPresent(String.self, forKey: .bannerFile) ?? d.bannerFile
        certificateFile = try c.decodeIfPresent(String.self, forKey: .certificateFile) ?? d.certificateFile
        privateKeyFile = try c.decodeIfPresent(String.self, forKey: .privateKeyFile) ?? d.privateKeyFile
        minimumTLSVersion = try c.decodeIfPresent(String.self, forKey: .minimumTLSVersion) ?? d.minimumTLSVersion
        allowLegacyCiphers = try c.decodeIfPresent(Bool.self, forKey: .allowLegacyCiphers) ?? d.allowLegacyCiphers
        idleTime = try c.decodeIfPresent(Int.self, forKey: .idleTime) ?? d.idleTime
        banTime = try c.decodeIfPresent(Int.self, forKey: .banTime) ?? d.banTime
        newsLimit = try c.decodeIfPresent(Int.self, forKey: .newsLimit) ?? d.newsLimit
        totalDownloads = try c.decodeIfPresent(Int.self, forKey: .totalDownloads) ?? d.totalDownloads
        totalUploads = try c.decodeIfPresent(Int.self, forKey: .totalUploads) ?? d.totalUploads
        loginTimeout = try c.decodeIfPresent(Int.self, forKey: .loginTimeout) ?? d.loginTimeout
        transferTimeout = try c.decodeIfPresent(Int.self, forKey: .transferTimeout) ?? d.transferTimeout
        showDotFiles = try c.decodeIfPresent(Bool.self, forKey: .showDotFiles) ?? d.showDotFiles
        bonjour = try c.decodeIfPresent(Bool.self, forKey: .bonjour) ?? d.bonjour
    }

    static func load(from url: URL) throws -> ServerConfig {
        try JSONDecoder().decode(ServerConfig.self, from: Data(contentsOf: url))
    }

    func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

/// Minimal timestamped logging to stdout (captured by launchd or the terminal).
public enum Log {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
    private static let lock = NSLock()

    public static func info(_ message: String) {
        lock.lock(); defer { lock.unlock() }
        print("\(formatter.string(from: Date())) \(message)")
        fflush(stdout)
    }
}
