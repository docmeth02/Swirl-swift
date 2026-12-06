import Foundation
import Crypto

public struct UserAccount {
    public var name: String
    /// SHA-1 hex digest of the password, or "" for no password.
    public var password: String
    public var group: String
    public var privileges: Privileges
}

public struct GroupAccount {
    public var name: String
    public var privileges: Privileges
}

/// Stores accounts in the same colon-separated text format the original
/// wired server used:
///
///     users:   name:password:group:priv0:priv1:...:priv22
///     groups:  name:priv0:priv1:...:priv22
public final class AccountStore {
    let usersURL: URL
    let groupsURL: URL
    private(set) var users: [UserAccount] = []
    private(set) var groups: [GroupAccount] = []

    init(usersURL: URL, groupsURL: URL) {
        self.usersURL = usersURL
        self.groupsURL = groupsURL
    }

    func load() throws {
        users = try Self.lines(usersURL).compactMap { line in
            let parts = line.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3, !parts[0].isEmpty else { return nil }
            return UserAccount(name: parts[0], password: parts[1], group: parts[2],
                               privileges: Privileges(fields: parts.dropFirst(3)))
        }
        groups = try Self.lines(groupsURL).compactMap { line in
            let parts = line.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 1, !parts[0].isEmpty else { return nil }
            return GroupAccount(name: parts[0], privileges: Privileges(fields: parts.dropFirst(1)))
        }
    }

    func save() throws {
        let u = users.map { ([$0.name, $0.password, $0.group] + $0.privileges.fields).joined(separator: ":") }
        let g = groups.map { ([$0.name] + $0.privileges.fields).joined(separator: ":") }
        try (header + u.joined(separator: "\n") + "\n").write(to: usersURL, atomically: true, encoding: .utf8)
        try (header + g.joined(separator: "\n") + "\n").write(to: groupsURL, atomically: true, encoding: .utf8)
    }

    private let header = "# Managed by Swirl. Format compatible with the original wired server.\n"

    private static func lines(_ url: URL) throws -> [String] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try String(contentsOf: url, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    // MARK: Lookup

    func user(_ name: String) -> UserAccount? { users.first { $0.name == name } }
    func group(_ name: String) -> GroupAccount? { groups.first { $0.name == name } }

    /// RFC 2 §5: a user in a group gets the group's privileges instead of its own.
    func effectivePrivileges(for user: UserAccount) -> Privileges {
        if !user.group.isEmpty, let g = group(user.group) { return g.privileges }
        return user.privileges
    }

    func authenticate(login: String, password: String) -> UserAccount? {
        guard let account = user(login) else { return nil }
        let given = password.trimmingCharacters(in: .whitespaces).lowercased()
        return account.password.lowercased() == given ? account : nil
    }

    // MARK: Mutation

    static func validName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains(":") && !name.contains(where: \.isNewline)
    }

    func createUser(_ account: UserAccount) throws {
        guard user(account.name) == nil else { throw WiredError(.accountExists) }
        users.append(account)
        try save()
    }

    func createGroup(_ account: GroupAccount) throws {
        guard group(account.name) == nil else { throw WiredError(.accountExists) }
        groups.append(account)
        try save()
    }

    func editUser(_ account: UserAccount) throws {
        guard let i = users.firstIndex(where: { $0.name == account.name }) else { throw WiredError(.accountNotFound) }
        users[i] = account
        try save()
    }

    func editGroup(_ account: GroupAccount) throws {
        guard let i = groups.firstIndex(where: { $0.name == account.name }) else { throw WiredError(.accountNotFound) }
        groups[i] = account
        try save()
    }

    func deleteUser(_ name: String) throws {
        guard let i = users.firstIndex(where: { $0.name == name }) else { throw WiredError(.accountNotFound) }
        users.remove(at: i)
        try save()
    }

    func deleteGroup(_ name: String) throws {
        guard let i = groups.firstIndex(where: { $0.name == name }) else { throw WiredError(.accountNotFound) }
        groups.remove(at: i)
        // Members of a deleted group fall back to their own privileges.
        for j in users.indices where users[j].group == name { users[j].group = "" }
        try save()
    }

    // MARK: Passwords

    public static func sha1Hex(_ string: String) -> String {
        Insecure.SHA1.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func isSHA1Hex(_ string: String) -> Bool {
        string.count == 40 && string.allSatisfy { $0.isHexDigit }
    }

    /// Wired clients send password checksums, but be forgiving of clients that send
    /// plaintext when creating or editing accounts: anything that isn't already a
    /// SHA-1 hex digest is hashed before storing.
    static func normalizePassword(_ password: String) -> String {
        if password.isEmpty || isSHA1Hex(password) { return password.lowercased() }
        return sha1Hex(password)
    }
}
