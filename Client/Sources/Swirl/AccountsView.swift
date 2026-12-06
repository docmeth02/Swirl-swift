#if canImport(SwiftUI)
import SwiftUI
import SwirlKit

struct AccountRef: Hashable {
    let name: String
    let group: Bool
}

struct AccountsView: View {
    @ObservedObject var model: SessionModel
    @State private var selection: AccountRef?
    @State private var creating: AccountRef?
    @State private var confirmDelete = false

    private var session: WiredSession { model.session }

    var body: some View {
        HSplitView {
            List(selection: $selection) {
                Section("Users") {
                    ForEach(session.userAccounts, id: \.self) { name in
                        Label(name, systemImage: "person").tag(AccountRef(name: name, group: false))
                    }
                }
                Section("Groups") {
                    ForEach(session.groupAccounts, id: \.self) { name in
                        Label(name, systemImage: "person.3").tag(AccountRef(name: name, group: true))
                    }
                }
            }
            .frame(minWidth: 180, idealWidth: 210, maxWidth: 280)

            Group {
                if let creating {
                    AccountEditor(model: model, ref: creating, isNew: true) {
                        self.creating = nil
                        selection = nil
                    }
                    .id("new-\(creating.group)")
                } else if let selection {
                    AccountEditor(model: model, ref: selection, isNew: false) {}
                        .id("\(selection.group)-\(selection.name)")
                } else {
                    Text("Select an account")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { session.reloadAccounts() }
        .onChange(of: selection) { value in if value != nil { creating = nil } }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    session.reloadAccounts()
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                Menu {
                    Button("New User") { selection = nil; creating = AccountRef(name: "", group: false) }
                    Button("New Group") { selection = nil; creating = AccountRef(name: "", group: true) }
                } label: {
                    Label("New Account", systemImage: "plus")
                }
                .disabled(!session.privileges.has(.createAccounts))
                Button {
                    confirmDelete = true
                } label: {
                    Label("Delete Account", systemImage: "minus")
                }
                .disabled(selection == nil || !session.privileges.has(.deleteAccounts))
            }
        }
        .confirmationDialog("Delete \"\(selection?.name ?? "")\"?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if let selection { session.deleteAccount(selection.name, group: selection.group) }
                selection = nil
            }
        } message: {
            Text("People logged in with it stay connected until they log out.")
        }
    }
}

struct AccountEditor: View {
    @ObservedObject var model: SessionModel
    let ref: AccountRef
    let isNew: Bool
    let onSaved: () -> Void

    @State private var spec: AccountSpec?
    @State private var loadError: String?
    @State private var name = ""
    @State private var newPassword = ""
    @State private var clearPassword = false

    private var session: WiredSession { model.session }

    var body: some View {
        Group {
            if let spec {
                form(spec)
            } else if let loadError {
                Text(loadError).foregroundColor(.red).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        if isNew {
            spec = AccountSpec(name: "", isGroup: ref.group)
            return
        }
        session.readAccount(ref.name, group: ref.group) { result in
            switch result {
            case .success(let s): spec = s
            case .failure(let e): loadError = "\(e)"
            }
        }
    }

    private func binding(_ key: Privileges.Key) -> Binding<Bool> {
        Binding(get: { spec?.privileges[key] ?? 0 != 0 },
                set: { spec?.privileges[key] = $0 ? 1 : 0 })
    }

    private func numberBinding(_ key: Privileges.Key) -> Binding<Int> {
        Binding(get: { spec?.privileges[key] ?? 0 },
                set: { spec?.privileges[key] = max(0, $0) })
    }

    private func form(_ current: AccountSpec) -> some View {
        let inGroup = !current.isGroup && !current.group.isEmpty
        return Form {
            Section {
                if isNew {
                    TextField(current.isGroup ? "Group name" : "Login", text: $name)
                } else {
                    LabeledContent(current.isGroup ? "Group" : "Login", value: current.name)
                }
                if !current.isGroup {
                    SecureField("Password", text: $newPassword,
                                prompt: Text(isNew ? "none" : "unchanged"))
                        .disabled(clearPassword)
                    if !isNew {
                        Toggle("Remove password", isOn: $clearPassword)
                    }
                    Picker("Group", selection: Binding(get: { spec?.group ?? "" }, set: { spec?.group = $0 })) {
                        Text("None").tag("")
                        ForEach(session.groupAccounts, id: \.self) { Text($0).tag($0) }
                    }
                }
            }

            Section {
                if inGroup {
                    Text("This user gets the privileges of the \"\(current.group)\" group.")
                        .foregroundColor(.secondary)
                }
                ForEach(Privileges.Key.allCases.filter { !$0.isNumeric }) { key in
                    Toggle(key.label, isOn: binding(key))
                }
                ForEach(Privileges.Key.allCases.filter(\.isNumeric)) { key in
                    TextField(key.label, value: numberBinding(key), format: .number)
                }
            } header: {
                Text("Privileges")
            }
            .disabled(inGroup)

            HStack {
                Spacer()
                Button(isNew ? "Create" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isNew && name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .formStyle(.grouped)
    }

    private func save() {
        guard var spec else { return }
        if isNew { spec.name = name.trimmingCharacters(in: .whitespaces) }
        let password: String?
        if spec.isGroup {
            password = nil
        } else if clearPassword {
            password = ""
        } else if !newPassword.isEmpty || isNew {
            password = newPassword
        } else {
            password = nil
        }
        session.saveAccount(spec, isNew: isNew, newPassword: password)
        newPassword = ""
        clearPassword = false
        self.spec = spec
        onSaved()
    }
}
#endif
