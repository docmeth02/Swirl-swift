import Foundation
import NIOCore

/// One connected control connection. All state is only touched on the
/// server's event loop.
final class Client {
    let id: UInt32
    let channel: Channel
    let ip: String
    var host: String

    var nick = ""
    var login = ""
    var icon = 0
    var status = ""
    var image = ""
    var clientVersion = ""
    var cipherName = ""
    var cipherBits = 0

    var account: UserAccount?
    var privileges = Privileges.none
    var saidHello = false
    var loggedIn = false
    var idle = false
    let connectTime = Date()
    var loginTime = Date()
    var lastActive = Date()

    /// Set when the client was kicked/banned, so its disconnect doesn't also
    /// produce a 303 on the public chat (the 306/307 already removed it).
    var removalAnnounced = false

    init(id: UInt32, channel: Channel, ip: String) {
        self.id = id
        self.channel = channel
        self.ip = ip
        self.host = ip
    }

    var admin: Bool { privileges.has(.kickUsers) || privileges.has(.banUsers) }

    func send(_ msg: Msg, _ fields: [String] = []) {
        guard channel.isActive else { return }
        let buffer = Encode.message(msg, fields, allocator: channel.allocator)
        channel.writeAndFlush(buffer, promise: nil)
    }

    func sendError(_ msg: Msg) {
        send(msg, msg.errorText.map { [$0] } ?? [])
    }

    /// Fields shared by 302 Client Join and 310 User List.
    func userListFields(chat: UInt32) -> [String] {
        [String(chat), String(id), Encode.bool(idle), Encode.bool(admin), String(icon),
         nick, login, ip, host, status, image]
    }

    var statusFields: [String] {
        [String(id), Encode.bool(idle), Encode.bool(admin), String(icon), nick, status]
    }
}

struct ChatTopic {
    var nick: String
    var login: String
    var ip: String
    var time: Date
    var topic: String

    func fields(chat: UInt32) -> [String] {
        [String(chat), nick, login, ip, WiredDate.string(time), topic]
    }
}

final class Chat {
    let id: UInt32
    /// Members in join order.
    var members: [Client] = []
    var invited: Set<UInt32> = []
    var topic: ChatTopic?

    init(id: UInt32) { self.id = id }

    func contains(_ client: Client) -> Bool { members.contains { $0 === client } }

    func remove(_ client: Client) { members.removeAll { $0 === client } }

    func broadcast(_ msg: Msg, _ fields: [String], except: Client? = nil) {
        for member in members where member !== except { member.send(msg, fields) }
    }
}

struct NewsPost: Codable {
    var nick: String
    var date: Date
    var post: String

    var fields: [String] { [nick, WiredDate.string(date), post] }
}

final class NewsStore {
    let url: URL
    let limit: Int
    private(set) var posts: [NewsPost] = []

    init(url: URL, limit: Int) {
        self.url = url
        self.limit = limit
    }

    func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        posts = (try? decoder.decode([NewsPost].self, from: data)) ?? []
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(posts) { try? data.write(to: url, options: .atomic) }
    }

    func add(_ post: NewsPost) {
        posts.append(post)
        if limit > 0 && posts.count > limit { posts.removeFirst(posts.count - limit) }
        save()
    }

    func clear() {
        posts.removeAll()
        save()
    }
}
