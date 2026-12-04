import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        AppPreferences.shared.quitWhenLastWindowClosed
    }

    @objc func compressFiles(
        _ pasteboard: NSPasteboard,
        userData: String,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        post(.compress, urls: fileURLs(from: pasteboard))
    }

    @objc func extractHere(
        _ pasteboard: NSPasteboard,
        userData: String,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        post(.extractHere, urls: fileURLs(from: pasteboard))
    }

    @objc func extractWithNanZip(
        _ pasteboard: NSPasteboard,
        userData: String,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        post(.extractChoose, urls: fileURLs(from: pasteboard))
    }

    private func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        return (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
    }

    private func post(_ action: NanZipQuickAction, urls: [URL]) {
        guard !urls.isEmpty else { return }
        if action == .compress {
            NSApp.activate(ignoringOtherApps: true)
        }
        NotificationCenter.default.post(
            name: .nanZipQuickAction,
            object: NanZipQuickActionPayload(action: action, urls: urls)
        )
    }
}
