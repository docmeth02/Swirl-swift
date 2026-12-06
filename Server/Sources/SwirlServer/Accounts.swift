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
            let parts = Self.fields(of: line)
            guard parts.count >= 3, !parts[0].isEmpty else { return nil }
            return UserAccount(name: parts[0], password: parts[1], group: parts[2],
                               privileges: Privileges(fields: parts.dropFirst(3)))
        }
        groups = try Self.lines(groupsURL).compactMap { line in
            let parts = Self.fields(of: line)
            guard parts.count >= 1, !parts[0].isEmpty else { return nil }
            return GroupAccount(name: parts[0], privileges: Privileges(fields: parts.dropFirst(1)))
        }
        // Files from before they were written for the owner only, or carried
        // over from the original server.
        for url in [usersURL, groupsURL] where FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    /// The fields of a line. Split at every ":" code point: splitting a String
    /// by Character would miss a ":" that forms one Character with a mark next
    /// to it, and every field behind it would move one place.
    private static func fields(of line: String) -> [String] {
        line.unicodeScalars.split(separator: ":", omittingEmptySubsequences: false).map { String(String.UnicodeScalarView($0)) }
    }

    private enum File { case users, groups }

    private func write(_ file: File) throws {
        let (url, lines): (URL, [String])
        switch file {
        case .users: (url, lines) = (usersURL, users.map { ([$0.name, $0.password, $0.group] + $0.privileges.fields).joined(separator: ":") })
        case .groups: (url, lines) = (groupsURL, groups.map { ([$0.name] + $0.privileges.fields).joined(separator: ":") })
        }
        try Self.replace(url, with: header + lines.joined(separator: "\n") + "\n")
    }

    /// Replaces a file in one step, with a new one that only the owner can
    /// read from the moment it exists: a password checksum in the users file
    /// is all a client needs to log in as that account.
    private static func replace(_ url: URL, with text: String) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent)-\(UUID().uuidString)")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: Data(text.utf8))
            try handle.close()
            guard rename(temporary.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        } catch {
            unlink(temporary.path)
            throw error
        }
    }

    /// Makes `change` to the accounts and writes `files`, in that order. If
    /// that fails, the change is taken back, in memory and in the files that
    /// were already written, so that the two don't drift apart.
    private func update(_ files: [File], _ change: () throws -> Void) throws {
        let before = (users, groups)
        var written: [File] = []
        do {
            try change()
            for file in files {
                try write(file)
                written.append(file)
            }
        } catch {
            (users, groups) = before
            for file in written { try? write(file) }
            throw error
        }
    }

    private let header = "# Managed by Swirl. Format compatible with the original wired server.\n"

    private static func lines(_ url: URL) throws -> [String] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try String(contentsOf: url, encoding: .utf8).unicodeScalars
            .split(whereSeparator: CharacterSet.newlines.contains)
            .map { String(String.UnicodeScalarView($0)).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.unicodeScalars.first != "#" }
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

    /// A name that comes back unchanged when the files are read again, by
    /// this server or by the original: no field or line separator, no other
    /// control character, no "#" in front (the line would be read as a
    /// comment) and no space in front (it would be trimmed) or behind (where
    /// it can't be seen). Judged by code point, the way the files are read.
    static func validName(_ name: String) -> Bool {
        let scalars = name.unicodeScalars
        guard let first = scalars.first, let last = scalars.last, first != "#" else { return false }
        return !CharacterSet.whitespaces.contains(first) && !CharacterSet.whitespaces.contains(last)
            && !scalars.contains { $0 == ":" || CharacterSet.newlines.contains($0) || $0.properties.generalCategory == .control }
    }

    func createUser(_ account: UserAccount) throws {
        guard user(account.name) == nil else { throw WiredError(.accountExists) }
        try update([.users]) { users.append(account) }
    }

    func createGroup(_ account: GroupAccount) throws {
        guard group(account.name) == nil else { throw WiredError(.accountExists) }
        try update([.groups]) { groups.append(account) }
    }

    func editUser(_ account: UserAccount) throws {
        guard let i = users.firstIndex(where: { $0.name == account.name }) else { throw WiredError(.accountNotFound) }
        try update([.users]) { users[i] = account }
    }

    func editGroup(_ account: GroupAccount) throws {
        guard let i = groups.firstIndex(where: { $0.name == account.name }) else { throw WiredError(.accountNotFound) }
        try update([.groups]) { groups[i] = account }
    }

    func deleteUser(_ name: String) throws {
        guard let i = users.firstIndex(where: { $0.name == name }) else { throw WiredError(.accountNotFound) }
        try update([.users]) { users.remove(at: i) }
    }

    func deleteGroup(_ name: String) throws {
        guard let i = groups.firstIndex(where: { $0.name == name }) else { throw WiredError(.accountNotFound) }
        // The groups file first: a member of a group that is gone gets its
        // own privileges either way, should the second write not happen.
        try update([.groups, .users]) {
            groups.remove(at: i)
            // Members of a deleted group fall back to their own privileges.
            for j in users.indices where users[j].group == name { users[j].group = "" }
        }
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
