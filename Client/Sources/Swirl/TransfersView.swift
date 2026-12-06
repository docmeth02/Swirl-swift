#if canImport(SwiftUI)
import AppKit
import SwiftUI
import SwirlKit

struct TransfersView: View {
    @ObservedObject var model: SessionModel
    private var session: WiredSession { model.session }

    var body: some View {
        List {
            ForEach(session.transfers.reversed()) { transfer in
                TransferRow(transfer: transfer,
                            cancel: { session.cancel(transfer.id) },
                            remove: { session.removeTransfer(transfer.id) })
            }
        }
        .overlay {
            if session.transfers.isEmpty {
                VStack(spacing: 6) {
                    Text("No transfers").foregroundColor(.secondary)
                    Text("Downloads go to \(session.downloadsFolder.path).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    NSWorkspace.shared.open(session.downloadsFolder)
                } label: {
                    Label("Open Downloads Folder", systemImage: "folder")
                }
                Button {
                    session.clearFinishedTransfers()
                } label: {
                    Label("Clear Finished", systemImage: "xmark.bin")
                }
                .disabled(!session.transfers.contains { !$0.state.isActive })
            }
        }
    }
}

struct TransferRow: View {
    let transfer: TransferItem
    let cancel: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: transfer.kind == .download ? "arrow.down.circle" : "arrow.up.circle")
                .font(.title2)
                .foregroundColor(color)
            VStack(alignment: .leading, spacing: 4) {
                Text(transfer.name).lineLimit(1)
                ProgressView(value: transfer.progress)
                    .opacity(transfer.state.isActive ? 1 : 0.5)
                Text(statusText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            if transfer.state.isActive {
                Button(action: cancel) {
                    Image(systemName: "stop.circle")
                }
                .buttonStyle(.borderless)
                .help("Stop")
            } else {
                if transfer.state == .finished && transfer.kind == .download {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([transfer.localURL])
                    } label: {
                        Image(systemName: "magnifyingglass.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Show in Finder")
                }
                Button(action: remove) {
                    Image(systemName: "xmark.circle")
                }
                .buttonStyle(.borderless)
                .help("Remove from list")
            }
        }
        .padding(.vertical, 4)
    }

    private var color: Color {
        switch transfer.state {
        case .failed: return .red
        case .finished: return .green
        case .cancelled: return .secondary
        default: return .accentColor
        }
    }

    private var statusText: String {
        let sizes = "\(Format.bytes(transfer.transferred)) of \(Format.bytes(transfer.size))"
        switch transfer.state {
        case .preparing: return "Waiting for the server…"
        case .queued(let position): return "Queued — position \(position)"
        case .connecting: return "Connecting…"
        case .running:
            guard transfer.speed > 0 else { return sizes }
            let remaining = Double(transfer.size - transfer.transferred) / transfer.speed
            return "\(sizes) — \(Format.bytes(Int64(transfer.speed)))/s — \(timeText(remaining)) left"
        case .finished: return "Done — \(Format.bytes(transfer.size))"
        case .failed(let reason): return "Failed: \(reason)"
        case .cancelled: return "Stopped at \(sizes)"
        }
    }

    private func timeText(_ seconds: Double) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .abbreviated
        f.maximumUnitCount = 2
        return f.string(from: max(1, seconds)) ?? "—"
    }
}
#endif
