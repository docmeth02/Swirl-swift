#if canImport(SwiftUI)
import Foundation
import Security
import SwiftUI
import SwirlKit

struct Bookmark: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var address: String
    var login: String

    var detail: String { login.isEmpty ? address : "\(login) @ \(address)" }
}

/// Saved servers. The list lives in UserDefaults; passwords live in the Keychain.
final class BookmarkStore: ObservableObject {
    static let shared = BookmarkStore()

    @Published private(set) var bookmarks: [Bookmark] = []
    private let key = "bookmarks"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Bookmark].self, from: data) {
            bookmarks = saved
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(bookmarks) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func bookmark(_ id: UUID) -> Bookmark? { bookmarks.first { $0.id == id } }

    /// A bookmark for this address and login, if there is one.
    func matching(address: String, login: String) -> Bookmark? {
        bookmarks.first { $0.address.caseInsensitiveCompare(address) == .orderedSame && $0.login == login }
    }

    @discardableResult
    func add(name: String, address: String, login: String, password: String) -> Bookmark {
        let bookmark = Bookmark(name: name, address: address, login: login)
        bookmarks.append(bookmark)
        Keychain.setPassword(password, for: bookmark.id)
        save()
        return bookmark
    }

    /// Saves changes; a nil password keeps the stored one.
    func update(_ bookmark: Bookmark, password: String? = nil) {
        guard let i = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        bookmarks[i] = bookmark
        if let password { Keychain.setPassword(password, for: bookmark.id) }
        save()
    }

    func remove(_ id: UUID) {
        bookmarks.removeAll { $0.id == id }
        Keychain.setPassword("", for: id)
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        bookmarks.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func password(for id: UUID) -> String { Keychain.password(for: id) }
}

/// Bookmark passwords, stored as generic passwords in the login keychain.
enum Keychain {
    private static let service = "Swirl Wired bookmarks"

    private static func query(_ id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
        ]
    }

    /// Stores a password; an empty one removes it.
    static func setPassword(_ password: String, for id: UUID) {
        SecItemDelete(query(id) as CFDictionary)
        guard !password.isEmpty else { return }
        var item = query(id)
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrLabel as String] = "Swirl bookmark"
        SecItemAdd(item as CFDictionary, nil)
    }

    static func password(for id: UUID) -> String {
        var q = query(id)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// The Bookmarks menu in the menu bar.
struct BookmarksMenu: View {
    @ObservedObject private var store = BookmarkStore.shared
    @FocusedObject private var model: SessionModel?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Add Bookmark for This Server…") {
            model?.addBookmarkRequested = true
        }
        .keyboardShortcut("d")
        .disabled(model?.session.status != .connected)

        Divider()

        if store.bookmarks.isEmpty {
            Text("No Bookmarks")
        }
        ForEach(Array(store.bookmarks.enumerated()), id: \.element.id) { index, bookmark in
            if index < 9 {
                Button(bookmark.name) { open(bookmark) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            } else {
                Button(bookmark.name) { open(bookmark) }
            }
        }
    }

    /// Connects in the front window if it's free, otherwise in a new window.
    private func open(_ bookmark: Bookmark) {
        if let model, model.canConnectHere {
            model.connect(to: bookmark)
        } else {
            openWindow(value: bookmark.id)
        }
    }
}
#endif
