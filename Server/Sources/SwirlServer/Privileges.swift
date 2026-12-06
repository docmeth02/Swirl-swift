import Foundation

/// The privilege mask from RFC 2 §2.9, in wire order.
public struct Privileges: Equatable {
    public enum Key: Int, CaseIterable {
        case getUserInfo = 0
        case broadcast
        case postNews
        case clearNews
        case download
        case upload
        case uploadAnywhere
        case createFolders
        case alterFiles
        case deleteFiles
        case viewDropboxes
        case createAccounts
        case editAccounts
        case deleteAccounts
        case elevatePrivileges
        case kickUsers
        case banUsers
        case cannotBeKicked
        case downloadSpeed   // bytes/s, 0 = unlimited
        case uploadSpeed     // bytes/s, 0 = unlimited
        case downloadLimit   // transfers per client, 0 = unlimited (1.1)
        case uploadLimit     // transfers per client, 0 = unlimited (1.1)
        case changeTopic     // (1.1)

        var isNumeric: Bool {
            switch self {
            case .downloadSpeed, .uploadSpeed, .downloadLimit, .uploadLimit: return true
            default: return false
            }
        }
    }

    public static let count = Key.allCases.count

    public private(set) var values: [Int]

    public init(values: [Int] = []) {
        var v = Array(values.prefix(Privileges.count))
        while v.count < Privileges.count { v.append(0) }
        for key in Key.allCases where !key.isNumeric {
            v[key.rawValue] = v[key.rawValue] != 0 ? 1 : 0
        }
        for key in Key.allCases where key.isNumeric {
            v[key.rawValue] = max(0, v[key.rawValue])
        }
        self.values = v
    }

    /// Parses privilege fields from a command; missing fields default to 0
    /// (RFC 2 §1.4: servers accept commands with a partial field set).
    init<S: Sequence>(fields: S) where S.Element == String {
        self.init(values: fields.map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 })
    }

    public subscript(key: Key) -> Int {
        get { values[key.rawValue] }
        set { values[key.rawValue] = key.isNumeric ? max(0, newValue) : (newValue != 0 ? 1 : 0) }
    }

    public func has(_ key: Key) -> Bool { values[key.rawValue] != 0 }

    public var fields: [String] { values.map(String.init) }

    public static let none = Privileges()

    public static let all: Privileges = {
        var p = Privileges()
        for key in Key.allCases where !key.isNumeric { p[key] = 1 }
        return p
    }()

    public static let guestDefault: Privileges = {
        var p = Privileges()
        p[.getUserInfo] = 1
        p[.download] = 1
        p[.upload] = 1
        p[.postNews] = 1
        return p
    }()

    /// True if `other` grants nothing beyond `self`: every boolean privilege in
    /// `other` is held by `self`, and no speed or transfer limit in `other` is
    /// looser than the one in `self` (0 means unlimited).
    func covers(_ other: Privileges) -> Bool {
        for key in Key.allCases {
            if key.isNumeric {
                let mine = self[key], theirs = other[key]
                if mine != 0 && (theirs == 0 || theirs > mine) { return false }
            } else if other.has(key) && !has(key) {
                return false
            }
        }
        return true
    }
}
