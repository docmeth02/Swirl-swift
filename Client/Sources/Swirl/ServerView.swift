#if canImport(SwiftUI)
import AppKit
import SwiftUI
import SwirlKit

struct ServerView: View {
    @ObservedObject var model: SessionModel
    @ObservedObject private var bookmarks = BookmarkStore.shared
    @State private var bookmarkName = ""

    private var session: WiredSession { model.session }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 280)
        } detail: {
            // A fresh identity per selection makes the detail pane redraw
            // reliably when switching between different kinds of views.
            VStack(spacing: 0) {
                if session.isReconnecting {
                    ReconnectBanner(session: session)
                    Divider()
                }
                detail
                    .id(model.selection)
            }
        }
        .navigationTitle(session.serverInfo?.name ?? "Swirl")
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    session.disconnect()
                } label: {
                    Label("Disconnect", systemImage: "xmark.circle")
                }
                .help("Disconnect from this server")
            }
            ToolbarItem(placement: .navigation) {
                Button {
                    model.addBookmarkRequested = true
                } label: {
                    Label("Add Bookmark", systemImage: existingBookmark == nil ? "star" : "star.fill")
                }
                .help(existingBookmark.map { "Bookmarked as \"\($0.name)\"" } ?? "Add a bookmark for this server (⌘D)")
            }
        }
        .frame(minWidth: 820, minHeight: 520)
        .onChange(of: model.addBookmarkRequested) { requested in
            if requested {
                bookmarkName = existingBookmark?.name ?? session.serverInfo?.name ?? session.host
            }
        }
        .alert(existingBookmark == nil ? "Add Bookmark" : "Already Bookmarked", isPresented: $model.addBookmarkRequested) {
            if let existing = existingBookmark {
                Button("Update Saved Password") {
                    bookmarks.update(existing, password: model.lastPassword)
                }
                Button("Cancel", role: .cancel) {}
            } else {
                TextField("Name", text: $bookmarkName)
                Button("Save") {
                    let name = bookmarkName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    bookmarks.add(name: name, address: model.lastAddress, login: model.lastLogin, password: model.lastPassword)
                }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            if let existing = existingBookmark {
                Text("This server is saved as \"\(existing.name)\".")
            } else {
                Text("The password is kept in your Keychain.")
            }
        }
    }

    private var existingBookmark: Bookmark? {
        bookmarks.matching(address: model.lastAddress, login: model.lastLogin)
    }

    private var subtitle: String {
        if session.isReconnecting { return "\(session.host) — reconnecting…" }
        let count = session.users.count
        return "\(session.host) — \(count) user\(count == 1 ? "" : "s") online"
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $model.selection) {
            if let banner = session.banner, let image = NSImage(data: banner) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 60)
                    .frame(maxWidth: .infinity)
            }
            Section("Server") {
                row("Chat", "bubble.left.and.bubble.right", .chat(1), badge: session.publicRoom?.unread ?? 0)
                row("Messages", "envelope", .messages, badge: session.conversations.reduce(0) { $0 + $1.unread })
                row("News", "newspaper", .news)
                row("Files", "folder", .files)
                row("Transfers", "arrow.up.arrow.down", .transfers,
                    badge: session.transfers.filter { $0.state.isActive }.count)
            }
            if !session.privateRooms.isEmpty {
                Section("Private Chats") {
                    ForEach(session.privateRooms) { room in
                        row(title(of: room), "person.2", .chat(room.id), badge: room.unread)
                            .contextMenu {
                                Button("Leave Chat") { leave(room.id) }
                            }
                    }
                }
            }
            if session.privileges.has(.editAccounts) {
                Section("Administration") {
                    row("Accounts", "person.crop.circle.badge.checkmark", .accounts)
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func row(_ title: String, _ symbol: String, _ item: SidebarItem, badge: Int = 0) -> some View {
        // Plain tagged rows: the most reliable way to drive a sidebar's
        // selection on macOS (NavigationLink rows can swallow the click).
        Label(title, systemImage: symbol)
            .badge(badge)
            .tag(item)
    }

    private func title(of room: ChatRoom) -> String {
        let others = room.users.filter { $0.id != session.myID }.map(\.nick)
        return others.isEmpty ? "Private Chat" : others.joined(separator: ", ")
    }

    private func leave(_ id: UInt32) {
        session.leave(id)
        if model.selection == .chat(id) { model.selection = .chat(1) }
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        switch model.selection {
        case .chat(let id)?:
            if session.rooms[id] != nil {
                ChatView(model: model, roomID: id)
                    .id(id)
            } else {
                placeholder("This chat has ended.")
            }
        case .messages?:
            MessagesView(model: model)
        case .news?:
            NewsView(model: model)
        case .files?:
            FilesView(model: model)
        case .transfers?:
            TransfersView(model: model)
        case .accounts?:
            AccountsView(model: model)
        case nil:
            placeholder("Choose something from the sidebar.")
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
/// Shown above the content while a dropped connection is being re-established.
struct ReconnectBanner: View {
    let session: WiredSession

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            HStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundColor(.orange)
                Text(message(at: context.date))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Button("Reconnect Now") { session.reconnectNow() }
                Button("Disconnect") { session.disconnect() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.14))
        }
    }

    private func message(at now: Date) -> String {
        guard case .reconnecting(let next) = session.status else { return "" }
        let seconds = Int(next.timeIntervalSince(now).rounded(.up))
        var text = "Connection to \(session.host) lost. "
        text += seconds > 0 ? "Reconnecting in \(seconds) s" : "Reconnecting now"
        if session.reconnectAttempt > 1 { text += " (attempt \(session.reconnectAttempt))" }
        return text + "…"
    }
}
#endif
