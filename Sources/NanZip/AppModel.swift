import AppKit
import Combine
import Foundation
import NanZipCore
import UniformTypeIdentifiers

enum WorkspaceMode: String, CaseIterable, Identifiable {
    case extract
    case compress
    case batch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .extract: return "解压"
        case .compress: return "压缩"
        case .batch: return "批量"
        }
    }

    var symbol: String {
        switch self {
        case .extract: return "arrow.down.doc"
        case .compress: return "arrow.up.doc"
        case .batch: return "square.stack.3d.up"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    let preferences = AppPreferences.shared

    @Published var mode: WorkspaceMode = .extract

    @Published var archiveURL: URL?
    @Published var items: [ArchiveItem] = []
    @Published var selectedIDs: Set<ArchiveItem.ID> = []
    @Published var selectedFolderPath = ""
    @Published var expandedFolderPaths: Set<String> = []
    @Published var searchText = ""
    @Published var destinationURL: URL?
    @Published var destinationIsUserSelected = false
    @Published var password = ""
    @Published var overwritePolicy: ArchiveOverwritePolicy = .ask
    @Published var isLoading = false
    @Published var isExtracting = false
    @Published var isEditingArchive = false
    @Published var progress: Double = 0
    @Published var currentPath = ""
    @Published var statusMessage = "拖入压缩包或点击“打开压缩包”"
    @Published var errorMessage: String?
    @Published var isDropTargeted = false

    @Published var compressionInputs: [URL] = []
    @Published var compressionFormat: CompressionFormat = .zip
    @Published var compressionLevel: CompressionLevel = .balanced
    @Published var compressionPassword = ""
    @Published var compressionVolumeChoice: CompressionVolumeChoice = .none
    @Published var compressionFilenameEncoding: ArchiveFilenameEncoding = .automatic
    @Published var compressionDestinationURL: URL?
    @Published var compressionDestinationIsUserSelected = false
    @Published var isCompressing = false
    @Published var compressionProgress: Double = 0
    @Published var compressionCurrentPath = ""
    @Published var compressionStatusMessage = "选择文件或文件夹后开始压缩"

    @Published var extractionPolicy: ExtractionDestinationPolicy = .smart
    @Published var rememberPassword = false
    @Published var previewURL: URL?
    @Published var previewItem: ArchiveItem?
    @Published var isPreviewing = false
    @Published var previewError: String?
    @Published var archiveBreadcrumbs: [ArchiveBreadcrumb] = []

    @Published var batchMode: BatchOperationMode = .extract
    @Published var batchItems: [BatchQueueItem] = []
    @Published var batchOutputDirectory: URL?
    @Published var isBatchRunning = false
    @Published var batchProgress: Double = 0
    @Published var batchStatusMessage = "添加压缩包或文件后开始批量处理"

    private var loadTask: Task<Void, Never>?
    private var extractionTask: Task<Void, Never>?
    private var compressionTask: Task<Void, Never>?
    private var cancellationToken: CancellationToken?
    private var activeXPCOperationID: String?
    private var previewWorkingDirectory: URL?
    private var quickActionObserver: NSObjectProtocol?
    private var pendingQuickExtractionPolicy: ExtractionDestinationPolicy?
    private var pendingQuickTest = false
    private var retainedSecurityScopes: [URL] = []
    private var quickActionProgressController: QuickActionProgressController?
    private var isBackgroundQuickAction = false
    private var backgroundActionLaunchedHidden = false
    private var backgroundHideTask: Task<Void, Never>?
    private var backgroundWindowObserver: NSObjectProtocol?
    private let launchTimestamp = Date()
    private var impliedDirectoryIDs: [String: UUID] = [:]
    private let securityScopedFolderKey = "nanzip.securityScopedFolderBookmarks"

    init() {
        XPCSharedStorage.removeStaleDirectories()
        restoreSecurityScopedFolders()
        applyPreferences()
        quickActionObserver = NotificationCenter.default.addObserver(
            forName: .nanZipQuickAction,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let payload = notification.object as? NanZipQuickActionPayload else { return }
            Task { @MainActor in
                self?.handleQuickAction(payload)
            }
        }
    }

    deinit {
        if let quickActionObserver {
            NotificationCenter.default.removeObserver(quickActionObserver)
        }
        for url in retainedSecurityScopes {
            url.stopAccessingSecurityScopedResource()
        }
    }

    var filteredItems: [ArchiveItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            return items.filter { $0.path.localizedLowercase.contains(query.localizedLowercase) }
        }
        return items.filter { $0.parentPath == selectedFolderPath }
    }

    var selectedItems: [ArchiveItem] {
        items.filter { selectedIDs.contains($0.id) }
    }

    var selectedEntryPaths: Set<String> {
        Set(selectedItems.map(\.path))
    }

    var totalUncompressedSize: Int64 {
        items.reduce(0) { $0 + ($1.isDirectory ? 0 : $1.size) }
    }

    var totalCompressedSize: Int64 {
        items.reduce(0) { $0 + ($1.isDirectory ? 0 : $1.compressedSize) }
    }

    var archiveFileSize: Int64 {
        guard let archiveURL,
              let values = try? archiveURL.resourceValues(forKeys: [.fileSizeKey]) else {
            return 0
        }
        return Int64(values.fileSize ?? 0)
    }

    var fileCount: Int {
        items.reduce(0) { $0 + ($1.isDirectory ? 0 : 1) }
    }

    var selectedPaths: Set<String>? {
        let selectedItems = items.filter {
            selectedIDs.contains($0.id) && !$0.isDirectory && !$0.isSymlink
        }
        guard !selectedItems.isEmpty else { return nil }
        return Set(selectedItems.map(\.path))
    }

    var selectedFileCount: Int {
        items.filter {
            selectedIDs.contains($0.id) && !$0.isDirectory && !$0.isSymlink
        }.count
    }

    var selectedUncompressedSize: Int64 {
        guard let selectedPaths else { return 0 }
        return items
            .filter { selectedPaths.contains($0.path) }
            .reduce(0) { $0 + $1.size }
    }

    var canExtract: Bool {
        archiveURL != nil && !items.isEmpty && !isBusy
    }

    var selectedUncompressedTotal: Int64 {
        selectedItems.reduce(0) { $0 + ($1.isDirectory ? 0 : $1.size) }
    }

    var selectedCompressedTotal: Int64 {
        selectedItems.reduce(0) { $0 + ($1.isDirectory ? 0 : $1.compressedSize) }
    }

    var canAddToArchive: Bool {
        archiveURL != nil && !isBusy
    }

    var canReplaceSelected: Bool {
        archiveURL != nil && selectedItems.count == 1 && !isBusy &&
            selectedItems[0].isDirectory == false
    }

    var canDeleteSelected: Bool {
        archiveURL != nil && !selectedItems.isEmpty && !isBusy
    }

    var canTestArchive: Bool {
        archiveURL != nil && !isBusy
    }

    var canExtractSelected: Bool {
        canExtract && selectedFileCount > 0
    }

    var canPreviewSelected: Bool {
        selectedItems.count == 1 && selectedItems[0].isDirectory == false && !isBusy
    }

    var canOpenNestedArchive: Bool {
        guard selectedItems.count == 1, let item = selectedItems.first, !item.isDirectory else {
            return false
        }
        let ext = (item.name as NSString).pathExtension.lowercased()
        return ArchiveService.supportedExtensions.contains(ext)
    }

    var canNavigateBack: Bool {
        archiveBreadcrumbs.count > 1 && !isBusy
    }

    var currentNestedBreadcrumbTitle: String? {
        archiveBreadcrumbs.last?.nestedEntryPath
    }

    var selectionLabel: String {
        selectedFileCount > 0 ? "解压所选（\(selectedFileCount)）" : "解压所选"
    }

    var isBusy: Bool {
        isLoading || isExtracting || isCompressing || isEditingArchive || isBatchRunning
    }

    var canCompress: Bool {
        !compressionInputs.isEmpty && !isBusy
    }

    var canRunBatch: Bool {
        !batchItems.isEmpty && !isBusy && !isBatchRunning
    }

    var compressionInputCount: Int {
        compressionInputs.reduce(0) { partial, url in
            partial + (directoryEntryCount(url) ?? 1)
        }
    }

    var compressionTotalBytes: Int64 {
        compressionInputs.reduce(0) { $0 + sizeOfItem($1) }
    }

    var compressionFormatSupportsEncryption: Bool {
        compressionFormat.supportsEncryption
    }

    var archiveCompressionRatio: Double? {
        let original = totalUncompressedSize
        guard original > 0 else { return nil }
        return Double(totalCompressedSize) / Double(original)
    }

    func applyPreferences() {
        extractionPolicy = preferences.defaultExtractionPolicy
        overwritePolicy = preferences.defaultOverwritePolicy
        compressionFilenameEncoding = preferences.defaultFilenameEncoding
        compressionFormat = preferences.defaultCompressionFormat
        compressionLevel = preferences.defaultCompressionLevel
        compressionVolumeChoice = preferences.defaultVolume
        rememberPassword = preferences.rememberExtractedPasswords
    }

    func refreshCurrentArchive() {
        guard let archiveURL, !isBusy else { return }
        let folder = selectedFolderPath
        let destination = destinationURL
        let destinationWasUserSelected = destinationIsUserSelected
        loadArchive(archiveURL)
        selectedFolderPath = folder
        if destinationWasUserSelected {
            destinationURL = destination
            destinationIsUserSelected = true
        }
    }

    func navigateUp() {
        guard !selectedFolderPath.isEmpty else {
            if canNavigateBack { navigateBackFromNestedArchive() }
            return
        }
        let components = selectedFolderPath.split(separator: "/")
        selectedFolderPath = components.dropLast().joined(separator: "/")
        selectedIDs = []
    }

    func enterFolder(_ item: ArchiveItem) {
        guard item.isDirectory else { return }
        selectedFolderPath = item.path
        selectedIDs = []
        searchText = ""
    }

    func toggleFolderExpansion(_ path: String) {
        if expandedFolderPaths.contains(path) {
            expandedFolderPaths.remove(path)
        } else {
            expandedFolderPaths.insert(path)
        }
    }

    func folderHasChildren(_ path: String) -> Bool {
        items.contains { $0.parentPath == path }
    }

    func openSelectedItem() {
        guard let item = selectedItems.first else { return }
        openItem(item)
    }

    func openItem(_ item: ArchiveItem) {
        if item.isDirectory {
            enterFolder(item)
        } else if ArchiveService.supportedExtensions.contains(
            (item.name as NSString).pathExtension.lowercased()
        ) {
            selectedIDs = [item.id]
            openNestedArchive()
        } else {
            beginPreview(item)
        }
    }

    func copySelectedPaths() {
        let paths = selectedItems.map(\.path)
        guard !paths.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
        statusMessage = "已复制 \(paths.count) 个归档内部路径"
    }

    func selectMode(_ newMode: WorkspaceMode) {
        mode = newMode
        if newMode == .compress {
            statusMessage = compressionStatusMessage
        } else if newMode == .batch {
            statusMessage = batchStatusMessage
        } else if archiveURL == nil {
            statusMessage = "拖入压缩包或点击“打开压缩包”"
        } else if !items.isEmpty {
            statusMessage = "已读取 \(fileCount) 个文件 · \(ArchiveOperationBridge.hasEmbeddedXPCService ? "XPC" : "本机引擎")"
        }
    }

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "选择压缩包"
        panel.prompt = "打开"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ArchiveService.supportedExtensions.compactMap {
            UTType(filenameExtension: $0)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openArchive(url)
    }

    func presentDestinationPanel(message: String? = nil) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "选择解压位置"
        panel.prompt = "选择"
        if let message {
            panel.message = message
        }
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if let destinationURL {
            let existing = existingAncestor(of: destinationURL)
            panel.directoryURL = existing.deletingLastPathComponent()
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        retainSecurityScope(for: url)
        rememberSecurityScopedFolder(url)
        destinationURL = url
        destinationIsUserSelected = true
    }

    private func existingAncestor(of url: URL) -> URL {
        var candidate = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: candidate.path) {
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path { break }
            candidate = parent
        }
        return candidate
    }

    func presentCompressionInputPanel() {
        let panel = NSOpenPanel()
        panel.title = "选择要压缩的文件和文件夹"
        panel.prompt = "添加"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        guard panel.runModal() == .OK else { return }
        addCompressionInputs(panel.urls)
    }

    func presentCompressionDestinationPanel() {
        let panel = NSSavePanel()
        panel.title = "保存压缩包"
        panel.prompt = "保存"
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = compressionDestinationURL?.lastPathComponent
            ?? suggestedArchiveName()
        if let type = UTType(filenameExtension: compressionFormat.fileExtension) {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        retainSecurityScope(for: url)
        compressionDestinationURL = url
        compressionDestinationIsUserSelected = true
    }

    func addCompressionInputs(_ urls: [URL]) {
        mode = .compress
        let existing = Set(compressionInputs.map { $0.standardizedFileURL.path })
        var updated = compressionInputs
        for url in urls where !existing.contains(url.standardizedFileURL.path) {
            let standardized = url.standardizedFileURL
            retainSecurityScope(for: standardized)
            updated.append(standardized)
        }
        compressionInputs = updated
        if compressionDestinationURL == nil {
            compressionDestinationURL = suggestedArchiveDestination()
            compressionDestinationIsUserSelected = false
        }
        compressionStatusMessage = "已添加 \(compressionInputs.count) 个项目"
    }

    func removeCompressionInput(_ url: URL) {
        compressionInputs.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        if compressionInputs.isEmpty {
            compressionDestinationURL = nil
            compressionDestinationIsUserSelected = false
            compressionStatusMessage = "选择文件或文件夹后开始压缩"
        } else {
            compressionDestinationURL = suggestedArchiveDestination()
        }
    }

    func refreshCompressionDestinationForFormat() {
        guard !compressionInputs.isEmpty else { return }
        compressionDestinationURL = suggestedArchiveDestination()
        compressionDestinationIsUserSelected = false
    }

    func openArchive(_ url: URL) {
        retainSecurityScope(for: url)
        cleanupBreadcrumbTemporaryDirectories(after: 0)
        archiveBreadcrumbs = [
            ArchiveBreadcrumb(
                archiveURL: url,
                nestedEntryPath: nil,
                temporaryDirectory: nil
            )
        ]
        loadArchive(url)
    }

    private func loadArchive(_ url: URL) {
        loadTask?.cancel()
        clearPreview()
        mode = .extract
        archiveURL = url
        items = []
        selectedIDs = []
        selectedFolderPath = ""
        expandedFolderPaths.removeAll()
        searchText = ""
        progress = 0
        currentPath = ""
        destinationURL = suggestedExtractionDestination(for: url)
        destinationIsUserSelected = false
        isLoading = true
        statusMessage = "正在读取归档目录…"

        if password.isEmpty, let savedPassword = PasswordStore.password(for: url) {
            password = savedPassword
            rememberPassword = true
        }
        let passphrase = password.isEmpty ? nil : password
        let operationID = UUID().uuidString
        activeXPCOperationID = operationID
        let request = ArchiveXPCRequest(
            operationID: operationID,
            operation: .list,
            archivePath: url.path,
            password: passphrase,
            filenameEncoding: compressionFilenameEncoding
        )
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let loadedItems = try await Task.detached(priority: .userInitiated) {
                    try ArchiveOperationBridge.list(request)
                }.value

                if Task.isCancelled { return }
                items = addingImpliedDirectories(to: loadedItems)
                isLoading = false
                activeXPCOperationID = nil
                statusMessage = loadedItems.isEmpty
                    ? "压缩包中没有可显示的文件"
                    : "已读取 \(fileCount) 个文件 · \(ArchiveOperationBridge.hasEmbeddedXPCService ? "XPC" : "本机引擎")"
                if let quickPolicy = pendingQuickExtractionPolicy {
                    pendingQuickExtractionPolicy = nil
                    extractionPolicy = quickPolicy
                    DispatchQueue.main.async { [weak self] in
                        self?.startExtraction(
                            selectedPaths: nil,
                            totalBytes: self?.totalUncompressedSize ?? 0,
                            label: "全部文件"
                        )
                    }
                }
                if pendingQuickTest {
                    pendingQuickTest = false
                    DispatchQueue.main.async { [weak self] in
                        self?.testCurrentArchive()
                    }
                }
            } catch {
                if Task.isCancelled { return }
                isLoading = false
                activeXPCOperationID = nil
                pendingQuickExtractionPolicy = nil
                pendingQuickTest = false
                items = []
                presentBackgroundError(error)
                handle(error)
                finishBackgroundQuickAction()
            }
        }
    }

    func reloadWithPassword() {
        guard let archiveURL else { return }
        loadArchive(archiveURL)
    }

    func openNestedArchive() {
        guard let archiveURL,
              selectedItems.count == 1,
              let item = selectedItems.first,
              !item.isDirectory else { return }
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("nanzip-nested-\(UUID().uuidString)", isDirectory: true)
        let operationID = UUID().uuidString
        activeXPCOperationID = operationID
        let request = ArchiveXPCRequest(
            operationID: operationID,
            operation: .preview,
            archivePath: archiveURL.path,
            destinationPath: work.path,
            entryPath: item.path,
            password: password.isEmpty ? nil : password,
            filenameEncoding: compressionFilenameEncoding
        )
        isEditingArchive = true
        statusMessage = "正在打开嵌套归档…"
        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try ArchiveOperationBridge.preview(request, cancellationToken: CancellationToken())
                }.value
                isEditingArchive = false
                activeXPCOperationID = nil
                archiveBreadcrumbs.append(
                    ArchiveBreadcrumb(
                        archiveURL: result.extractedURL,
                        nestedEntryPath: item.path,
                        temporaryDirectory: result.workingDirectoryURL
                    )
                )
                loadArchive(result.extractedURL)
            } catch {
                isEditingArchive = false
                activeXPCOperationID = nil
                try? FileManager.default.removeItem(at: work)
                handle(error)
            }
        }
    }

    func navigateBackFromNestedArchive() {
        guard archiveBreadcrumbs.count > 1 else { return }
        let removed = archiveBreadcrumbs.removeLast()
        if let directory = removed.temporaryDirectory {
            try? FileManager.default.removeItem(at: directory)
        }
        guard let parent = archiveBreadcrumbs.last else { return }
        loadArchive(parent.archiveURL)
    }

    private func cleanupBreadcrumbTemporaryDirectories(after index: Int) {
        guard archiveBreadcrumbs.count > index else { return }
        for breadcrumb in archiveBreadcrumbs.dropFirst(index + 1) {
            if let directory = breadcrumb.temporaryDirectory {
                try? FileManager.default.removeItem(at: directory)
            }
        }
    }

    func extractAll() {
        startExtraction(
            selectedPaths: nil,
            totalBytes: totalUncompressedSize,
            label: "全部文件"
        )
    }

    func extractSelected() {
        guard let selectedPaths else { return }
        startExtraction(
            selectedPaths: selectedPaths,
            totalBytes: selectedUncompressedSize,
            label: "\(selectedPaths.count) 个文件"
        )
    }

    func extractSmart() {
        extractionPolicy = .smart
        destinationIsUserSelected = false
        extractAll()
    }

    func extractHere() {
        extractionPolicy = .here
        destinationIsUserSelected = false
        extractAll()
    }

    func extractToChosenFolder() {
        presentDestinationPanel()
        guard destinationURL != nil else { return }
        extractionPolicy = .custom
        if selectedFileCount > 0 {
            extractSelected()
        } else {
            extractAll()
        }
    }

    func updatePreviewForSelection() {
        guard preferences.autoPreviewSelection, preferences.showPreviewPane else {
            clearPreview()
            return
        }
        guard selectedItems.count == 1,
              let item = selectedItems.first,
              !item.isDirectory else {
            clearPreview()
            return
        }
        beginPreview(item)
    }

    func beginPreview(_ item: ArchiveItem) {
        guard let archiveURL else { return }
        clearPreview()
        previewItem = item
        isPreviewing = true
        previewError = nil
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("nanzip-preview-ui-\(UUID().uuidString)", isDirectory: true)
        let request = ArchiveXPCRequest(
            operation: .preview,
            archivePath: archiveURL.path,
            destinationPath: work.path,
            entryPath: item.path,
            password: password.isEmpty ? nil : password,
            filenameEncoding: compressionFilenameEncoding
        )
        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try ArchiveOperationBridge.preview(request, cancellationToken: CancellationToken())
                }.value
                guard self.previewItem?.id == item.id else {
                    try? FileManager.default.removeItem(at: result.workingDirectoryURL)
                    return
                }
                previewWorkingDirectory = result.workingDirectoryURL
                previewURL = result.extractedURL
                isPreviewing = false
            } catch {
                isPreviewing = false
                previewError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    func clearPreview() {
        previewURL = nil
        previewItem = nil
        isPreviewing = false
        previewError = nil
        if let previewWorkingDirectory {
            try? FileManager.default.removeItem(at: previewWorkingDirectory)
        }
        previewWorkingDirectory = nil
    }

    func revealPreviewFile() {
        guard let previewURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([previewURL])
    }

    func presentAddFilesPanel() {
        guard let archiveURL else { return }
        let panel = NSOpenPanel()
        panel.title = "添加到 \(archiveURL.lastPathComponent)"
        panel.prompt = "添加"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let files = panel.urls
        for file in files {
            retainSecurityScope(for: file)
        }
        let operationID = UUID().uuidString
        let request = ArchiveXPCRequest(
            operationID: operationID,
            operation: .add,
            archivePath: archiveURL.path,
            inputPaths: files.map(\.path),
            password: password.isEmpty ? nil : password
        )
        beginArchiveEdit(
            operationName: "正在添加文件…",
            operationID: operationID
        ) { token in
            let changed = try ArchiveOperationBridge.edit(request, cancellationToken: token)
            return ArchiveEditSummary(
                changedEntries: changed,
                archiveURL: archiveURL
            )
        }
    }

    func presentReplaceFilePanel() {
        guard let archiveURL,
              selectedItems.count == 1,
              let item = selectedItems.first,
              !item.isDirectory else { return }

        let panel = NSOpenPanel()
        panel.title = "替换 \(item.path)"
        panel.prompt = "替换"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let sourceURL = panel.url else { return }
        retainSecurityScope(for: sourceURL)

        let operationID = UUID().uuidString
        let request = ArchiveXPCRequest(
            operationID: operationID,
            operation: .replace,
            archivePath: archiveURL.path,
            password: password.isEmpty ? nil : password,
            replacements: [
                ArchiveXPCReplacement(archivePath: item.path, sourcePath: sourceURL.path)
            ]
        )
        beginArchiveEdit(
            operationName: "正在替换归档内容…",
            operationID: operationID
        ) { token in
            let changed = try ArchiveOperationBridge.edit(request, cancellationToken: token)
            return ArchiveEditSummary(
                changedEntries: changed,
                archiveURL: archiveURL
            )
        }
    }

    func deleteSelectedEntries() {
        guard let archiveURL, !selectedEntryPaths.isEmpty else { return }
        if preferences.confirmBeforeDelete {
            let alert = NSAlert()
            alert.messageText = "删除归档中的所选内容？"
            alert.informativeText = "将从 \(archiveURL.lastPathComponent) 中删除 \(selectedEntryPaths.count) 个条目。原始磁盘文件不会受影响。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "删除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        let paths = selectedEntryPaths
        let operationID = UUID().uuidString
        let request = ArchiveXPCRequest(
            operationID: operationID,
            operation: .delete,
            archivePath: archiveURL.path,
            selectedPaths: paths,
            password: password.isEmpty ? nil : password
        )
        beginArchiveEdit(
            operationName: "正在删除归档内容…",
            operationID: operationID
        ) { token in
            let changed = try ArchiveOperationBridge.edit(request, cancellationToken: token)
            return ArchiveEditSummary(
                changedEntries: changed,
                archiveURL: archiveURL
            )
        }
    }

    func testCurrentArchive() {
        guard let archiveURL else { return }
        let operationID = UUID().uuidString
        let request = ArchiveXPCRequest(
            operationID: operationID,
            operation: .test,
            archivePath: archiveURL.path,
            password: password.isEmpty ? nil : password
        )
        beginArchiveEdit(
            operationName: "正在测试压缩包完整性…",
            operationID: operationID,
            savePasswordOnSuccess: true
        ) { _ in
            try ArchiveOperationBridge.test(request)
            return ArchiveEditSummary(changedEntries: 0, archiveURL: archiveURL)
        }
    }

    func presentRepairPanel() {
        guard let archiveURL, archiveURL.pathExtension.lowercased() == "zip" else { return }
        let panel = NSSavePanel()
        panel.title = "修复损坏的 ZIP"
        panel.prompt = "创建修复副本"
        panel.canCreateDirectories = true
        let base = archiveURL.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(base)-repaired.zip"
        panel.directoryURL = archiveURL.deletingLastPathComponent()
        if let zipType = UTType(filenameExtension: "zip") {
            panel.allowedContentTypes = [zipType]
        }
        guard panel.runModal() == .OK, let output = panel.url else { return }
        retainSecurityScope(for: output)
        repairCurrentZIP(to: output)
    }

    private func repairCurrentZIP(to outputURL: URL) {
        guard let archiveURL else { return }
        let operationID = UUID().uuidString
        let options = CompressionOptions(
            format: .zip,
            level: .balanced,
            password: password.isEmpty ? nil : password,
            filenameEncoding: compressionFilenameEncoding
        )
        let request = ArchiveXPCRequest(
            operationID: operationID,
            operation: .repair,
            archivePath: archiveURL.path,
            destinationPath: outputURL.path,
            password: password.isEmpty ? nil : password,
            compressionOptions: options
        )
        let token = CancellationToken()
        cancellationToken = token
        activeXPCOperationID = operationID
        isEditingArchive = true
        progress = 0.05
        currentPath = "正在扫描可恢复的 ZIP 条目…"
        statusMessage = "正在创建修复副本…"
        Task { [weak self] in
            guard let self else { return }
            do {
                let summary = try await Task.detached(priority: .userInitiated) {
                    try ArchiveOperationBridge.repair(
                        request,
                        cancellationToken: token,
                        progress: { _, _ in }
                    )
                }.value
                isEditingArchive = false
                activeXPCOperationID = nil
                progress = 1
                statusMessage = "已恢复 \(summary.recoveredFiles) 个文件到 \(summary.outputURL.lastPathComponent)"

                let alert = NSAlert()
                alert.messageText = "ZIP 修复副本已创建"
                alert.informativeText = "恢复 \(summary.recoveredFiles) 个文件，跳过 \(summary.skippedEntries) 个无法安全恢复的条目。原压缩包未被修改。"
                alert.addButton(withTitle: "在 Finder 中显示")
                alert.addButton(withTitle: "好")
                if alert.runModal() == .alertFirstButtonReturn {
                    NSWorkspace.shared.activateFileViewerSelecting([summary.outputURL])
                }
            } catch {
                isEditingArchive = false
                activeXPCOperationID = nil
                handle(error)
            }
        }
    }

    func startCompression() {
        guard !compressionInputs.isEmpty else { return }
        if compressionDestinationURL == nil || !compressionDestinationIsUserSelected {
            presentCompressionDestinationPanel()
            guard compressionDestinationURL != nil else { return }
        }
        guard let compressionDestinationURL else { return }

        let options = CompressionOptions(
            format: compressionFormat,
            level: compressionLevel,
            password: compressionFormatSupportsEncryption ? compressionPassword : nil,
            volumeSizeBytes: compressionVolumeChoice.bytes,
            filenameEncoding: compressionFilenameEncoding
        )
        let token = CancellationToken()
        cancellationToken = token
        let operationID = UUID().uuidString
        activeXPCOperationID = operationID
        isCompressing = true
        compressionProgress = 0
        compressionCurrentPath = ""
        compressionStatusMessage = "正在创建 \(options.format.title) 压缩包…"

        let inputs = compressionInputs
        let request = ArchiveXPCRequest(
            operationID: operationID,
            operation: .compress,
            destinationPath: compressionDestinationURL.path,
            inputPaths: inputs.map(\.path),
            password: options.password,
            compressionOptions: options
        )
        compressionTask = Task { [weak self] in
            guard let self else { return }
            do {
                let summary = try await Task.detached(priority: .userInitiated) {
                    try ArchiveOperationBridge.compress(
                        request,
                        cancellationToken: token,
                        progress: { update in
                            DispatchQueue.main.async {
                                self.compressionProgress = update.fraction
                                self.compressionCurrentPath = update.currentPath
                            }
                        }
                    )
                }.value

                isCompressing = false
                activeXPCOperationID = nil
                compressionProgress = 1
                var message = "已创建 \(summary.outputURL.lastPathComponent)"
                var verificationPassed = true
                if preferences.autoTestAfterCompression {
                    compressionStatusMessage = "正在验证 \(summary.outputURL.lastPathComponent)…"
                    let testRequest = ArchiveXPCRequest(
                        operationID: UUID().uuidString,
                        operation: .test,
                        archivePath: summary.outputURL.path,
                        password: options.password
                    )
                    do {
                        try await Task.detached(priority: .userInitiated) {
                            try ArchiveOperationBridge.test(testRequest)
                        }.value
                        message += " · 完整性验证通过"
                    } catch {
                        verificationPassed = false
                        message += " · 完整性验证未通过"
                    }
                }
                compressionStatusMessage = message
                statusMessage = message
                if preferences.trashSourcesAfterCompression, verificationPassed {
                    for input in inputs {
                        try? FileManager.default.trashItem(at: input, resultingItemURL: nil)
                    }
                    compressionInputs.removeAll()
                    self.compressionDestinationURL = nil
                    compressionDestinationIsUserSelected = false
                    compressionStatusMessage = message + " · 源文件已移到废纸篓"
                    statusMessage = compressionStatusMessage
                }
            } catch {
                isCompressing = false
                activeXPCOperationID = nil
                if case ArchiveError.cancelled = error {
                    compressionStatusMessage = "已取消压缩"
                    statusMessage = compressionStatusMessage
                    return
                }
                handle(error)
            }
        }
    }

    func cancelCurrentOperation() {
        cancellationToken?.cancel()
        if let activeXPCOperationID {
            ArchiveXPCClient.shared.cancel(activeXPCOperationID)
        }
        statusMessage = "正在取消…"
        compressionStatusMessage = "正在取消…"
    }

    func presentBatchInputPanel() {
        let panel = NSOpenPanel()
        panel.title = batchMode == .extract ? "选择要批量解压的压缩包" : "选择要批量压缩的文件和文件夹"
        panel.prompt = "添加"
        panel.canChooseFiles = true
        panel.canChooseDirectories = batchMode == .compress
        panel.allowsMultipleSelection = true
        if batchMode == .extract {
            panel.allowedContentTypes = ArchiveService.supportedExtensions.compactMap {
                UTType(filenameExtension: $0)
            }
        }
        guard panel.runModal() == .OK else { return }
        let existing = Set(batchItems.map { $0.url.standardizedFileURL.path })
        for url in panel.urls where !existing.contains(url.standardizedFileURL.path) {
            let standardized = url.standardizedFileURL
            retainSecurityScope(for: standardized)
            batchItems.append(BatchQueueItem(url: standardized))
        }
        batchStatusMessage = "已添加 \(batchItems.count) 个项目"
    }

    func presentBatchOutputPanel() {
        let panel = NSOpenPanel()
        panel.title = "选择批量输出文件夹"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = batchOutputDirectory
        guard panel.runModal() == .OK else { return }
        if let url = panel.url {
            retainSecurityScope(for: url)
            batchOutputDirectory = url
        }
    }

    func clearBatchQueue() {
        guard !isBatchRunning else { return }
        batchItems = []
        isBatchRunning = false
        batchProgress = 0
        batchStatusMessage = "添加压缩包或文件后开始批量处理"
    }

    func startBatch() {
        guard !batchItems.isEmpty, !isBatchRunning else { return }
        if batchOutputDirectory == nil {
            presentBatchOutputPanel()
            guard batchOutputDirectory != nil else { return }
        }
        isBatchRunning = true
        batchProgress = 0
        batchStatusMessage = "准备批量处理…"
        let mode = batchMode
        let inputs = batchItems
        let outputDirectory = batchOutputDirectory
        let compressionOptions = CompressionOptions(
            format: compressionFormat,
            level: compressionLevel,
            password: compressionFormatSupportsEncryption ? compressionPassword : nil,
            volumeSizeBytes: compressionVolumeChoice.bytes,
            filenameEncoding: compressionFilenameEncoding
        )
        let defaultOverwrite = overwritePolicy == .ask ? .keepBoth : overwritePolicy
        let policy = extractionPolicy
        let passphrase = password.isEmpty ? nil : password

        Task { [weak self] in
            guard let self else { return }
            var succeeded = 0
            var failed = 0
            for input in inputs {
                if cancellationToken?.isCancelled == true { break }
                guard let index = batchItems.firstIndex(where: { $0.id == input.id }) else { continue }
                batchItems[index].state = .running
                batchStatusMessage = "正在处理 \(input.url.lastPathComponent)…"
                let token = CancellationToken()
                cancellationToken = token
                do {
                    if mode == .compress {
                        let outputParent = outputDirectory ?? input.url.deletingLastPathComponent()
                        try FileManager.default.createDirectory(at: outputParent, withIntermediateDirectories: true)
                        let output = outputParent.appendingPathComponent(
                            "\(input.url.lastPathComponent).\(compressionFormat.fileExtension)"
                        )
                        let operationID = UUID().uuidString
                        activeXPCOperationID = operationID
                        let request = ArchiveXPCRequest(
                            operationID: operationID,
                            operation: .compress,
                            destinationPath: output.path,
                            inputPaths: [input.url.path],
                            password: compressionOptions.password,
                            compressionOptions: compressionOptions
                        )
                        let summary = try await Task.detached(priority: .userInitiated) {
                            try ArchiveOperationBridge.compress(
                                request,
                                cancellationToken: token,
                                progress: { _ in }
                            )
                        }.value
                        batchItems[index].state = .success(
                            "已创建 \(summary.outputURL.lastPathComponent)"
                        )
                    } else {
                        let operationID = UUID().uuidString
                        activeXPCOperationID = operationID
                        let listRequest = ArchiveXPCRequest(
                            operationID: operationID,
                            operation: .list,
                            archivePath: input.url.path,
                            password: passphrase,
                            filenameEncoding: compressionFilenameEncoding
                        )
                        let listed = try await Task.detached(priority: .userInitiated) {
                            try ArchiveOperationBridge.list(listRequest)
                        }.value
                        let baseDestination = outputDirectory ?? input.url.deletingLastPathComponent()
                        let destination = ExtractionDestinationResolver.resolve(
                            archiveURL: input.url,
                            items: listed,
                            policy: policy,
                            customDestination: baseDestination
                        )
                        let extractID = UUID().uuidString
                        activeXPCOperationID = extractID
                        let extractRequest = ArchiveXPCRequest(
                            operationID: extractID,
                            operation: .extract,
                            archivePath: input.url.path,
                            destinationPath: destination.path,
                            password: passphrase,
                            overwritePolicy: defaultOverwrite,
                            filenameEncoding: compressionFilenameEncoding
                        )
                        let summary = try await Task.detached(priority: .userInitiated) {
                            try ArchiveOperationBridge.extract(extractRequest)
                        }.value
                        batchItems[index].state = .success("解压 \(summary.extractedFiles) 个文件")
                    }
                    succeeded += 1
                } catch {
                    batchItems[index].state = .failed(
                        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    )
                    failed += 1
                }
                activeXPCOperationID = nil
                batchProgress = Double(succeeded + failed) / Double(max(inputs.count, 1))
            }
            isBatchRunning = false
            cancellationToken = nil
            batchProgress = succeeded + failed == inputs.count ? 1 : batchProgress
            batchStatusMessage = "批量完成：成功 \(succeeded)，失败 \(failed)"
            statusMessage = batchStatusMessage
        }
    }

    func revealDestination() {
        guard let destinationURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
    }

    func revealCompressionOutput() {
        guard let url = compressionDestinationURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func setNanZipAsDefaultArchiveApplication() {
        NSWorkspace.shared.setDefaultApplication(
            at: Bundle.main.bundleURL,
            toOpen: .zip
        ) { [weak self] error in
            DispatchQueue.main.async {
                if let error {
                    self?.errorMessage = "无法设置默认归档应用：\(error.localizedDescription)"
                } else {
                    self?.statusMessage = "已将 NanZip 设为 ZIP 默认应用；macOS 可能显示确认提示"
                }
            }
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if mode == .compress {
            addCompressionInputs(urls)
            return
        }
        if urls.count == 1, let url = urls.first {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
               !isDirectory.boolValue {
                openArchive(url)
            } else if isDirectory.boolValue {
                addCompressionInputs(urls)
            }
        } else {
            addCompressionInputs(urls)
        }
    }

    private func handleQuickAction(_ payload: NanZipQuickActionPayload) {
        guard !payload.urls.isEmpty else { return }
        beginBackgroundQuickActionIfNeeded(for: payload.action)
        if payload.urls.allSatisfy(hasFileAccess) {
            performQuickAction(payload)
        } else {
            requestFolderAccess(for: payload.urls) { [weak self] in
                self?.performQuickAction(payload)
            }
        }
    }

    private func beginBackgroundQuickActionIfNeeded(for action: NanZipQuickAction) {
        switch action {
        case .extractSmart, .extractHere, .extractChoose:
            break
        case .compress, .extract, .test:
            return
        }
        guard !isBackgroundQuickAction else { return }
        isBackgroundQuickAction = true

        let controller = quickActionProgress
        let justLaunched = Date().timeIntervalSince(launchTimestamp) < 3
        let mainWindowVisible = NSApp.windows.contains {
            $0.isVisible && $0 !== controller.window
        }
        backgroundActionLaunchedHidden = justLaunched || !mainWindowVisible

        if backgroundActionLaunchedHidden {
            NSApp.setActivationPolicy(.accessory)
            hideNonProgressWindows()
            backgroundHideTask?.cancel()
            backgroundHideTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    guard let self, self.isBackgroundQuickAction else { return }
                    self.hideNonProgressWindows()
                    do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                }
            }
            backgroundWindowObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isBackgroundQuickAction else { return }
                    self.hideNonProgressWindows()
                }
            }
        }
        controller.show()
    }

    private var quickActionProgress: QuickActionProgressController {
        if let quickActionProgressController { return quickActionProgressController }
        let controller = QuickActionProgressController(model: self)
        quickActionProgressController = controller
        return controller
    }

    private func hideNonProgressWindows() {
        let keep = quickActionProgressController?.window
        for window in NSApp.windows where window !== keep {
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderOut(nil)
        }
    }

    private func finishBackgroundQuickAction() {
        guard isBackgroundQuickAction else { return }
        isBackgroundQuickAction = false
        backgroundHideTask?.cancel()
        backgroundHideTask = nil
        if let backgroundWindowObserver {
            NotificationCenter.default.removeObserver(backgroundWindowObserver)
            self.backgroundWindowObserver = nil
        }
        quickActionProgressController?.close()
        if backgroundActionLaunchedHidden {
            backgroundActionLaunchedHidden = false
            hideNonProgressWindows()
            exit(0)
        }
    }

    private func presentBackgroundError(_ error: Error) {
        guard isBackgroundQuickAction else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "解压失败"
        alert.informativeText = (error as? LocalizedError)?.errorDescription
            ?? error.localizedDescription
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func performQuickAction(_ payload: NanZipQuickActionPayload) {
        guard let first = payload.urls.first else { return }
        switch payload.action {
        case .compress:
            addCompressionInputs(payload.urls)
        case .extract:
            pendingQuickExtractionPolicy = nil
            openArchive(first)
        case .extractSmart:
            pendingQuickExtractionPolicy = .smart
            openArchive(first)
        case .extractHere:
            pendingQuickExtractionPolicy = .here
            openArchive(first)
        case .extractChoose:
            pendingQuickExtractionPolicy = nil
            destinationURL = nil
            openArchive(first)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.presentDestinationPanel()
            }
        case .test:
            pendingQuickTest = true
            openArchive(first)
        }
    }

    func handleOpenURL(_ url: URL) {
        guard url.scheme?.lowercased() == "nanzip" else {
            handleFileOpen(url)
            return
        }

        let pathPayload = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "paths" })?
            .value
        let paths = decodePaths(pathPayload)
        guard !paths.isEmpty else { return }
        let urls = paths.map { URL(fileURLWithPath: $0) }

        switch url.host?.lowercased() {
        case "extract":
            handleQuickAction(NanZipQuickActionPayload(action: .extract, urls: urls))
        case "smart-extract":
            handleQuickAction(NanZipQuickActionPayload(action: .extractSmart, urls: urls))
        case "extract-here":
            handleQuickAction(NanZipQuickActionPayload(action: .extractHere, urls: urls))
        case "extract-choose":
            handleQuickAction(NanZipQuickActionPayload(action: .extractChoose, urls: urls))
        case "compress":
            handleQuickAction(NanZipQuickActionPayload(action: .compress, urls: urls))
        case "test":
            handleQuickAction(NanZipQuickActionPayload(action: .test, urls: urls))
        default:
            handleDroppedURLs(urls)
        }
    }

    private func handleFileOpen(_ url: URL) {
        if hasFileAccess(url) {
            handleDroppedURLs([url])
            return
        }
        requestFolderAccess(for: [url]) { [weak self] in
            self?.handleDroppedURLs([url])
        }
    }

    private func hasFileAccess(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return false
        }
        if isDirectory.boolValue {
            return (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil
        }
        // isReadableFile can return true even when the sandbox denies the open,
        // so probe an actual read instead.
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 1)) != nil
    }

    private func requestFolderAccess(for urls: [URL], then action: @escaping () -> Void) {
        guard let first = urls.first else { return }
        let folder = first.deletingLastPathComponent()
        NSApp.activate(ignoringOtherApps: true)

        let panel = NSOpenPanel()
        panel.title = "授权访问"
        panel.message = "macOS 尚未允许 NanZip 访问所选项目。请选择包含这些项目的文件夹（\(folder.lastPathComponent)），NanZip 会记住该授权。"
        panel.prompt = "授权"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.directoryURL = folder.deletingLastPathComponent()

        guard panel.runModal() == .OK, let chosen = panel.url else {
            statusMessage = "已取消访问授权"
            finishBackgroundQuickAction()
            return
        }
        let chosenPath = chosen.standardizedFileURL.path
        let covered = urls.allSatisfy { url in
            let path = url.standardizedFileURL.path
            return path == chosenPath || path.hasPrefix(chosenPath + "/")
        }
        guard covered else {
            errorMessage = "所选文件夹不包含需要访问的项目：\(chosen.path)"
            finishBackgroundQuickAction()
            return
        }

        rememberSecurityScopedFolder(chosen)
        action()
    }

    private func rememberSecurityScopedFolder(_ folder: URL) {
        retainSecurityScope(for: folder)
        guard let data = try? folder.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else { return }
        var stored = UserDefaults.standard.array(forKey: securityScopedFolderKey) as? [Data] ?? []
        stored.append(data)
        if stored.count > 50 { stored.removeFirst(stored.count - 50) }
        UserDefaults.standard.set(stored, forKey: securityScopedFolderKey)
    }

    private func restoreSecurityScopedFolders() {
        guard let stored = UserDefaults.standard.array(forKey: securityScopedFolderKey) as? [Data] else {
            return
        }
        for data in stored {
            var stale = false
            guard let url = try? URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) else { continue }
            retainSecurityScope(for: url)
        }
    }

    func clearError() {
        errorMessage = nil
    }

    private func beginArchiveEdit(
        operationName: String,
        operationID: String? = nil,
        savePasswordOnSuccess: Bool = false,
        operation: @escaping @Sendable (CancellationToken) throws -> ArchiveEditSummary
    ) {
        guard let archiveURL else { return }
        let token = CancellationToken()
        cancellationToken = token
        activeXPCOperationID = operationID
        isEditingArchive = true
        progress = 0
        currentPath = ""
        statusMessage = operationName

        Task { [weak self] in
            guard let self else { return }
            do {
                let summary = try await Task.detached(priority: .userInitiated) {
                    try operation(token)
                }.value
                isEditingArchive = false
                activeXPCOperationID = nil
                if savePasswordOnSuccess, rememberPassword, !password.isEmpty {
                    try? PasswordStore.save(password: password, for: archiveURL)
                }
                selectedIDs = []
                statusMessage = summary.changedEntries > 0
                    ? "归档内容已更新（\(summary.changedEntries) 项）"
                    : "压缩包完整性测试通过"
                let preservedDestination = destinationURL
                openArchive(archiveURL)
                destinationURL = preservedDestination
            } catch {
                isEditingArchive = false
                activeXPCOperationID = nil
                if case ArchiveError.cancelled = error {
                    statusMessage = "操作已取消"
                } else if let sevenZipError = error as? SevenZipError,
                          case .cancelled = sevenZipError {
                    statusMessage = "操作已取消"
                } else {
                    handle(error)
                }
            }
        }
    }

    private func startExtraction(
        selectedPaths: Set<String>?,
        totalBytes: Int64,
        label: String
    ) {
        guard let archiveURL else {
            finishBackgroundQuickAction()
            return
        }

        if extractionPolicy == .custom, destinationURL == nil, !destinationIsUserSelected {
            presentDestinationPanel()
            guard destinationIsUserSelected, destinationURL != nil else {
                finishBackgroundQuickAction()
                return
            }
        }

        guard let resolvedDestination = resolveExtractionDestination(for: archiveURL) else {
            finishBackgroundQuickAction()
            return
        }
        destinationURL = resolvedDestination

        let effectivePolicy = resolveAskPolicyIfNeeded(
            destination: resolvedDestination,
            selectedPaths: selectedPaths
        )
        guard let effectivePolicy else {
            finishBackgroundQuickAction()
            return
        }

        let token = CancellationToken()
        cancellationToken = token
        let operationID = UUID().uuidString
        activeXPCOperationID = operationID
        isExtracting = true
        progress = 0.05
        currentPath = "正在提交到独立 XPC 归档服务…"
        statusMessage = "正在解压 \(label)…"

        let passphrase = password.isEmpty ? nil : password
        let request = ArchiveXPCRequest(
            operationID: operationID,
            operation: .extract,
            archivePath: archiveURL.path,
            destinationPath: resolvedDestination.path,
            selectedPaths: selectedPaths,
            password: passphrase,
            overwritePolicy: effectivePolicy,
            filenameEncoding: compressionFilenameEncoding
        )

        extractionTask = Task { [weak self] in
            guard let self else { return }
            do {
                let summary = try await Task.detached(priority: .userInitiated) {
                    try ArchiveOperationBridge.extract(request) { update in
                        DispatchQueue.main.async {
                            self.progress = update.fraction
                            self.currentPath = update.currentPath
                        }
                    }
                }.value

                isExtracting = false
                activeXPCOperationID = nil
                progress = 1
                statusMessage = "已解压 \(summary.extractedFiles) 个文件到 \(resolvedDestination.lastPathComponent)"
                if rememberPassword, let passphrase, !passphrase.isEmpty {
                    try? PasswordStore.save(password: passphrase, for: archiveURL)
                }
                if preferences.revealAfterExtraction, !isBackgroundQuickAction {
                    NSWorkspace.shared.activateFileViewerSelecting([resolvedDestination])
                }
                finishBackgroundQuickAction()
            } catch {
                isExtracting = false
                activeXPCOperationID = nil
                if case ArchiveError.cancelled = error {
                    statusMessage = "已取消解压"
                    finishBackgroundQuickAction()
                    return
                }
                if let xpcError = error as? ArchiveXPCClientError,
                   case .remote(let message) = xpcError,
                   message.contains("取消") {
                    statusMessage = "已取消解压"
                    finishBackgroundQuickAction()
                    return
                }
                presentBackgroundError(error)
                handle(error)
                finishBackgroundQuickAction()
            }
        }
    }

    private func resolveExtractionDestination(for archiveURL: URL) -> URL? {
        // A folder the user explicitly chose always wins. The extraction policy
        // only decides automatic placement when no folder has been chosen.
        if destinationIsUserSelected, let selected = destinationURL {
            if ensureWritableDirectory(selected) {
                return selected
            }
            return requestWritableDestination(reason: "无法写入所选的解压位置。")
        }

        let requested = destinationURL ?? suggestedExtractionDestination(for: archiveURL)
        let automatic = ExtractionDestinationResolver.resolve(
            archiveURL: archiveURL,
            items: items,
            policy: extractionPolicy,
            customDestination: requested
        )
        if ensureWritableDirectory(automatic) {
            return automatic
        }
        return requestWritableDestination(reason: "NanZip 没有自动解压位置的写入权限。")
    }

    private func ensureWritableDirectory(_ url: URL) -> Bool {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            let probe = url.appendingPathComponent(".nanzip-write-test-\(UUID().uuidString)")
            defer { try? fileManager.removeItem(at: probe) }
            try Data().write(to: probe, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func requestWritableDestination(reason: String) -> URL? {
        presentDestinationPanel(message: "\(reason)请选择一个可写入的文件夹。")
        guard destinationIsUserSelected, let chosen = destinationURL else { return nil }
        guard ensureWritableDirectory(chosen) else {
            errorMessage = "仍无法写入所选位置：\(chosen.path)"
            return nil
        }
        return chosen
    }

    private func retainSecurityScope(for url: URL) {
        guard !retainedSecurityScopes.contains(where: { $0.path == url.path }) else { return }
        if url.startAccessingSecurityScopedResource() {
            retainedSecurityScopes.append(url)
        }
    }

    private func addingImpliedDirectories(to items: [ArchiveItem]) -> [ArchiveItem] {
        let existingDirectories = Set(items.filter(\.isDirectory).map(\.path))
        var implied: [ArchiveItem] = []
        var seen = Set<String>()

        for item in items {
            let components = item.path.split(separator: "/").map(String.init)
            let directoryComponents = Array(components.dropLast())
            guard !directoryComponents.isEmpty else { continue }

            var path = ""
            for component in directoryComponents {
                path = path.isEmpty ? component : path + "/" + component
                guard !existingDirectories.contains(path), !seen.contains(path) else { continue }
                seen.insert(path)
                implied.append(
                    ArchiveItem(
                        id: impliedDirectoryID(for: path),
                        path: path,
                        size: 0,
                        compressedSize: 0,
                        modifiedAt: nil,
                        isDirectory: true,
                        isSymlink: false,
                        isEncrypted: false,
                        method: ""
                    )
                )
            }
        }

        guard !implied.isEmpty else { return items }
        return (items + implied).sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }

    private func impliedDirectoryID(for path: String) -> UUID {
        if let existing = impliedDirectoryIDs[path] {
            return existing
        }
        let id = UUID()
        impliedDirectoryIDs[path] = id
        return id
    }

    private func resolveAskPolicyIfNeeded(
        destination: URL,
        selectedPaths: Set<String>?
    ) -> ArchiveOverwritePolicy? {
        guard overwritePolicy == .ask else { return overwritePolicy }
        let candidates: [ArchiveItem]
        if let selectedPaths {
            candidates = items.filter { selectedPaths.contains($0.path) && !$0.isDirectory }
        } else {
            candidates = items.filter { !$0.isDirectory }
        }
        let hasConflict = candidates.contains { item in
            FileManager.default.fileExists(
                atPath: destination.appendingPathComponent(item.path).path
            )
        }
        guard hasConflict else { return .overwrite }

        let alert = NSAlert()
        alert.messageText = "目标位置已有同名文件"
        alert.informativeText = "请选择本次解压的覆盖规则。"
        alert.addButton(withTitle: "覆盖")
        alert.addButton(withTitle: "跳过")
        alert.addButton(withTitle: "保留两者")
        alert.addButton(withTitle: "取消")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .overwrite
        case .alertSecondButtonReturn: return .skip
        case .alertThirdButtonReturn: return .keepBoth
        default: return nil
        }
    }

    private func suggestedExtractionDestination(for archiveURL: URL) -> URL {
        archiveURL.deletingLastPathComponent().appendingPathComponent(
            ExtractionDestinationResolver.archiveBaseName(for: archiveURL),
            isDirectory: true
        )
    }

    private func suggestedArchiveName() -> String {
        let base: String
        if compressionInputs.count == 1 {
            base = compressionInputs[0].lastPathComponent
        } else {
            base = "Archive"
        }
        return "\(base).\(compressionFormat.fileExtension)"
    }

    private func suggestedArchiveDestination() -> URL? {
        guard let parent = compressionInputs.first?.deletingLastPathComponent() else {
            return nil
        }
        return parent.appendingPathComponent(suggestedArchiveName())
    }

    private func directoryEntryCount(_ url: URL) -> Int? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return nil }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: nil
        ) else { return 1 }
        var count = 0
        while enumerator.nextObject() != nil { count += 1 }
        return count
    }

    private func sizeOfItem(_ url: URL) -> Int64 {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return 0
        }
        if !isDirectory.boolValue {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            return Int64(values?.fileSize ?? 0)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let child as URL in enumerator {
            let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }

    private func decodePaths(_ encoded: String?) -> [String] {
        guard var encoded, !encoded.isEmpty else { return [] }
        encoded = encoded
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while encoded.count % 4 != 0 { encoded.append("=") }
        guard let data = Data(base64Encoded: encoded),
              let string = String(data: data, encoding: .utf8) else {
            return []
        }
        return string
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
    }

    private func handle(_ error: Error) {
        if case ArchiveError.cancelled = error {
            statusMessage = "操作已取消"
            return
        }

        let message: String
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription {
            message = description
        } else {
            message = error.localizedDescription
        }
        NSLog("NanZip operation failed: \(message)")
        errorMessage = message
        statusMessage = "操作失败"
        if mode == .compress {
            compressionStatusMessage = "压缩任务失败"
        }
    }
}
