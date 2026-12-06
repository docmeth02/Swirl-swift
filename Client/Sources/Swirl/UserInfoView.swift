#if canImport(SwiftUI)
import SwiftUI
import SwirlKit

struct UserInfoView: View {
    @ObservedObject var model: SessionModel
    let info: UserInfo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                UserIcon(data: info.image, size: 40)
                VStack(alignment: .leading) {
                    Text(info.nick).font(.title3.bold()).foregroundColor(info.admin ? .red : .primary)
                    if !info.status.isEmpty { Text(info.status).foregroundColor(.secondary) }
                }
            }

            Form {
                LabeledContent("Login", value: info.login)
                LabeledContent("Address", value: info.ip == info.host || info.host.isEmpty ? info.ip : "\(info.host) (\(info.ip))")
                LabeledContent("Client", value: info.clientVersion.isEmpty ? "Unknown" : info.clientVersion)
                LabeledContent("Encryption", value: info.cipherName.isEmpty ? "—"
                               : info.cipherBits > 0 ? "\(info.cipherName), \(info.cipherBits) bits" : info.cipherName)
                LabeledContent("Logged in", value: "\(Format.date(info.loginTime)) (\(Format.duration(since: info.loginTime)) ago)")
                LabeledContent("Idle", value: info.idle ? "Yes, for \(Format.duration(since: info.idleTime))" : "No")
                if info.admin { LabeledContent("Role", value: "Administrator") }
            }

            if !info.downloads.isEmpty || !info.uploads.isEmpty {
                Text("Transfers").font(.headline)
                ForEach(Array((info.downloads.map { ("arrow.down", $0) } + info.uploads.map { ("arrow.up", $0) }).enumerated()), id: \.offset) { _, entry in
                    HStack {
                        Image(systemName: entry.0)
                        Text(WiredPath.name(entry.1.path)).lineLimit(1)
                        Spacer()
                        Text("\(Format.bytes(entry.1.transferred)) of \(Format.bytes(entry.1.size)), \(Format.bytes(Int64(entry.1.speed)))/s")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            HStack {
                Button("Send Message") {
                    model.openConversation(with: info.id)
                    dismiss()
                }
                .disabled(info.id == model.session.myID)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
#endif
