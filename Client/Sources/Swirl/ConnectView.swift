#if canImport(SwiftUI)
import SwiftUI
import SwirlKit

struct ConnectView: View {
    @ObservedObject var model: SessionModel
    @ObservedObject private var store = BookmarkStore.shared
    @AppStorage("lastAddress") private var address = ""
    @AppStorage("lastLogin") private var login = ""
    @State private var password = ""

    @State private var savingBookmark = false
    @State private var bookmarkName = ""
    @State private var renaming: Bookmark?
    @State private var renameText = ""
    @State private var deleting: Bookmark?

    private var connecting: Bool { model.session.status == .connecting }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 240)
            Divider()
            form
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, minHeight: 420)
        .navigationTitle("Swirl")
        .onChange(of: model.selectedBookmark) { id in fill(from: id) }
        .alert("Save as Bookmark", isPresented: $savingBookmark) {
            TextField("Name", text: $bookmarkName)
            Button("Save") {
                let name = bookmarkName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                let bookmark = store.add(name: name, address: address.trimmingCharacters(in: .whitespaces),
                                         login: login.trimmingCharacters(in: .whitespaces), password: password)
                model.selectedBookmark = bookmark.id
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The password is kept in your Keychain.")
        }
        .alert("Rename Bookmark", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
               presenting: renaming) { bookmark in
            TextField("Name", text: $renameText)
            Button("Rename") {
                var changed = bookmark
                changed.name = renameText.trimmingCharacters(in: .whitespaces)
                if !changed.name.isEmpty { store.update(changed) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \"\(deleting?.name ?? "")\"?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { bookmark in
            Button("Delete Bookmark", role: .destructive) {
                if model.selectedBookmark == bookmark.id { model.selectedBookmark = nil }
                store.remove(bookmark.id)
            }
        }
    }

    // MARK: Bookmarks

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Bookmarks")
                .font(.headline)
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 6)

            List(selection: $model.selectedBookmark) {
                ForEach(store.bookmarks) { bookmark in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bookmark.name).fontWeight(.semibold).lineLimit(1)
                        Text(bookmark.detail).font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    .padding(.vertical, 2)
                    .tag(bookmark.id)
                }
                .onMove { store.move(fromOffsets: $0, toOffset: $1) }
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let id = ids.first, let bookmark = store.bookmark(id) {
                    Button("Connect") { model.connect(to: bookmark) }
                    Divider()
                    Button("Rename…") {
                        renameText = bookmark.name
                        renaming = bookmark
                    }
                    Button("Update with Current Details") { update(bookmark) }
                    Divider()
                    Button("Delete…", role: .destructive) { deleting = bookmark }
                }
            } primaryAction: { ids in
                if let id = ids.first, let bookmark = store.bookmark(id), !connecting { model.connect(to: bookmark) }
            }
            .overlay {
                if store.bookmarks.isEmpty {
                    Text("No bookmarks yet.\n\nFill in the form, then choose “Save as Bookmark…”.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            .disabled(connecting)

            HStack {
                Button {
                    if let id = model.selectedBookmark { deleting = store.bookmark(id) }
                } label: {
                    Image(systemName: "minus")
                }
                .help("Delete the selected bookmark")
                .disabled(model.selectedBookmark == nil || connecting)
                Spacer()
                Text("Double-click to connect")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func fill(from id: UUID?) {
        guard let id, let bookmark = store.bookmark(id) else { return }
        address = bookmark.address
        login = bookmark.login
        password = store.password(for: id)
    }

    private func update(_ bookmark: Bookmark) {
        var changed = bookmark
        changed.address = address.trimmingCharacters(in: .whitespaces)
        changed.login = login.trimmingCharacters(in: .whitespaces)
        guard !changed.address.isEmpty else { return }
        store.update(changed, password: password)
    }

    // MARK: Form

    private var form: some View {
        VStack(spacing: 18) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
            Text("Connect to a Wired Server")
                .font(.title2.bold())

            Form {
                TextField("Address", text: $address, prompt: Text("server.example.com"))
                TextField("Login", text: $login, prompt: Text("guest"))
                SecureField("Password", text: $password, prompt: Text("none"))
            }
            .frame(width: 360)
            .disabled(connecting)

            if case .failed(let message) = model.session.status {
                Text(message)
                    .font(.callout)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            HStack(spacing: 12) {
                Button("Save as Bookmark…") {
                    let host = address.split(separator: ":").first.map(String.init) ?? address
                    bookmarkName = host.trimmingCharacters(in: .whitespaces)
                    savingBookmark = true
                }
                .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || connecting)

                Spacer().frame(width: 20)

                if connecting {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { model.session.disconnect() }
                }
                Button("Connect", action: connect)
                    .keyboardShortcut(.defaultAction)
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || connecting)
            }

            Text("Add \":port\" to the address if the server doesn't use port 2000.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(36)
    }

    private func connect() {
        model.connect(address: address.trimmingCharacters(in: .whitespaces),
                      login: login.trimmingCharacters(in: .whitespaces), password: password) { _ in }
    }
}
#endif
