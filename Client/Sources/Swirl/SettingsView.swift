#if canImport(SwiftUI)
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SwirlKit

struct SettingsView: View {
    @AppStorage(Preferences.nickKey) private var nick = ""
    @AppStorage(Preferences.statusKey) private var status = ""
    @AppStorage(Preferences.iconKey) private var icon = Data()
    @AppStorage(Preferences.downloadsKey) private var downloadsPath = ""

    var body: some View {
        Form {
            Section {
                TextField("Nick", text: $nick, prompt: Text(Preferences.defaultNick))
                TextField("Status", text: $status, prompt: Text("optional"))
                LabeledContent("Icon") {
                    HStack(spacing: 10) {
                        UserIcon(data: icon.isEmpty ? nil : icon, size: 32)
                        Button("Choose Image…", action: chooseIcon)
                        if !icon.isEmpty {
                            Button("Remove") { icon = Data() }
                        }
                    }
                }
            } header: {
                Text("Identity")
            } footer: {
                Text("Changes apply to open connections right away.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Transfers") {
                LabeledContent("Download to") {
                    HStack {
                        Text(downloadsPath.isEmpty ? Preferences.defaultDownloads.path : downloadsPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundColor(.secondary)
                        Button("Choose…", action: chooseDownloads)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding(.vertical, 8)
    }

    private func chooseIcon() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Pick a picture. It will be scaled to 32×32."
        if panel.runModal() == .OK, let url = panel.url, let png = IconImage.png(from: url) {
            icon = png
        }
    }

    private func chooseDownloads() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            downloadsPath = url.path
        }
    }
}
#endif
