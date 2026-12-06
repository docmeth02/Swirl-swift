#if canImport(SwiftUI)
import SwiftUI
import SwirlKit

struct ConnectView: View {
    @ObservedObject var model: SessionModel
    @AppStorage("lastAddress") private var address = ""
    @AppStorage("lastLogin") private var login = ""
    @State private var password = ""
    @State private var connecting = false

    var body: some View {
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
                if connecting {
                    ProgressView().controlSize(.small)
                    Button("Cancel") {
                        model.session.disconnect()
                        connecting = false
                    }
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
        .frame(minWidth: 520, minHeight: 380)
        .navigationTitle("Swirl")
    }

    private func connect() {
        connecting = true
        model.connect(address: address, login: login, password: password) { _ in
            connecting = false
        }
    }
}
#endif
