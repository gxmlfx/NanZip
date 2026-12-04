import AppKit
import SwiftUI

@MainActor
final class QuickActionProgressController {
    private unowned let model: AppModel
    private var panel: NSPanel?

    init(model: AppModel) {
        self.model = model
    }

    var window: NSPanel? { panel }

    func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.orderFrontRegardless()
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 156),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "NanZip"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true

        let host = NSHostingController(rootView: QuickActionProgressView(model: model))
        host.view.frame = NSRect(x: 0, y: 0, width: 420, height: 160)
        panel.contentViewController = host
        panel.setContentSize(NSSize(width: 420, height: 160))
        panel.center()
        return panel
    }
}

private struct QuickActionProgressView: View {
    @ObservedObject var model: AppModel

    private var fraction: Double {
        min(max(model.progress, 0), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "archivebox.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.archiveURL?.lastPathComponent ?? "NanZip")
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(model.statusMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if model.isExtracting || model.isLoading {
                    Button("取消") {
                        model.cancelCurrentOperation()
                    }
                    .controlSize(.small)
                }
            }

            Group {
                if model.isLoading, !model.isExtracting {
                    ProgressView()
                        .progressViewStyle(.linear)
                } else {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .scaleEffect(x: 1, y: 1.5, anchor: .center)
                }
            }
            .tint(.accentColor)

            HStack(spacing: 8) {
                Text("\(Int(fraction * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(model.currentPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
