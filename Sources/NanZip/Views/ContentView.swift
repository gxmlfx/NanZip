import AppKit
import NanZipCore
import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var preferences = AppPreferences.shared

    var body: some View {
        NavigationSplitView(columnVisibility: columnVisibility) {
            WorkspaceSidebar(model: model)
        } detail: {
            VStack(spacing: 0) {
                detailContent
                StatusBarView(model: model)
            }
            .navigationTitle(windowTitle)
            .navigationSubtitle(windowSubtitle)
            .toolbar { toolbarContent }
            .inspector(isPresented: inspectorPresented) {
                ArchivePreviewInspector(model: model)
                    .inspectorColumnWidth(min: 280, ideal: 340, max: 460)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay {
            if model.isDropTargeted {
                DropOverlay(mode: model.mode)
                    .padding(16)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(
            of: [UTType.fileURL.identifier],
            isTargeted: $model.isDropTargeted,
            perform: handleDrop(providers:)
        )
        .onOpenURL { model.handleOpenURL($0) }
        .onExitCommand {
            if preferences.escClosesWindow {
                NSApp.keyWindow?.performClose(nil)
            }
        }
        .alert(
            "操作失败",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.clearError() } }
            )
        ) {
            Button("知道了", role: .cancel) { model.clearError() }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detailContent: some View {
        switch model.mode {
        case .extract:
            Group {
                if model.archiveURL == nil {
                    EmptyDropView(model: model)
                } else {
                    ArchiveWorkspaceView(model: model)
                }
            }
            .searchable(text: $model.searchText, placement: .toolbar, prompt: "搜索归档")
        case .compress:
            CompressionWorkspaceView(model: model)
        case .batch:
            BatchWorkspaceView(model: model)
        }
    }

    private var windowTitle: String {
        switch model.mode {
        case .extract:
            return model.archiveURL?.lastPathComponent ?? "NanZip"
        case .compress:
            return "新建压缩包"
        case .batch:
            return "批量任务"
        }
    }

    private var windowSubtitle: String {
        switch model.mode {
        case .extract:
            guard model.archiveURL != nil else {
                return "原生 macOS 归档工作区"
            }
            let location = model.selectedFolderPath.isEmpty ? "根目录" : model.selectedFolderPath
            return "\(location) · \(model.fileCount) 个文件"
        case .compress:
            return "\(model.compressionInputCount) 个项目 · \(Formatting.bytes(model.compressionTotalBytes))"
        case .batch:
            return "\(model.batchItems.count) 项任务"
        }
    }

    private var columnVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { preferences.showSidebar ? .all : .detailOnly },
            set: { preferences.showSidebar = ($0 != .detailOnly) }
        )
    }

    private var inspectorPresented: Binding<Bool> {
        Binding(
            get: {
                preferences.showPreviewPane
                    && model.mode == .extract
                    && model.archiveURL != nil
            },
            set: { newValue in
                preferences.showPreviewPane = newValue
                if !newValue {
                    model.clearPreview()
                }
            }
        )
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                switch model.mode {
                case .extract:
                    model.presentOpenPanel()
                case .compress:
                    model.presentCompressionInputPanel()
                case .batch:
                    model.presentBatchInputPanel()
                }
            } label: {
                Label(leadingActionTitle, systemImage: leadingActionSymbol)
            }
            .help(leadingActionTitle)
        }

        ToolbarItemGroup(placement: .primaryAction) {
            if model.isBusy {
                Button(role: .destructive) {
                    model.cancelCurrentOperation()
                } label: {
                    Label("取消", systemImage: "stop.circle")
                }
                .help("取消当前操作")
            } else {
                switch model.mode {
                case .extract:
                    if model.archiveURL != nil {
                        Button {
                            model.refreshCurrentArchive()
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                        .help("重新读取归档目录")

                        Menu {
                            ArchiveActionsMenuContent(model: model)
                        } label: {
                            Label("归档操作", systemImage: "ellipsis.circle")
                        }
                        .help("更多归档操作")

                        Button {
                            togglePreviewPane()
                        } label: {
                            Label(
                                preferences.showPreviewPane ? "隐藏预览面板" : "显示预览面板",
                                systemImage: "sidebar.right"
                            )
                        }
                        .help(preferences.showPreviewPane ? "隐藏预览面板" : "显示预览面板")
                    }
                    primaryActionButton
                case .compress, .batch:
                    primaryActionButton
                }
            }
        }
    }

    @ViewBuilder
    private var primaryActionButton: some View {
        switch model.mode {
        case .extract:
            if model.archiveURL != nil {
                Button(extractButtonTitle) {
                    extractAction()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.selectedFileCount > 0 ? !model.canExtractSelected : !model.canExtract)
                .help(extractButtonTitle)
            }
        case .compress:
            Button("开始压缩") {
                model.startCompression()
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canCompress)
            .help("创建压缩包")
        case .batch:
            Button("开始批量处理") {
                model.startBatch()
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canRunBatch)
            .help("运行批量任务队列")
        }
    }

    private var leadingActionTitle: String {
        switch model.mode {
        case .extract: return "打开压缩包"
        case .compress: return "添加文件"
        case .batch: return "添加任务"
        }
    }

    private var leadingActionSymbol: String {
        switch model.mode {
        case .extract: return "archivebox"
        case .compress, .batch: return "plus"
        }
    }

    private var extractButtonTitle: String {
        model.selectedFileCount > 0 ? model.selectionLabel : "解压全部"
    }

    private func extractAction() {
        if model.selectedFileCount > 0 {
            model.extractSelected()
        } else {
            model.extractAll()
        }
    }

    private func togglePreviewPane() {
        preferences.showPreviewPane.toggle()
        if preferences.showPreviewPane {
            model.updatePreviewForSelection()
        } else {
            model.clearPreview()
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { object, _ in
                if let url = object {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            model.handleDroppedURLs(urls)
        }
        return true
    }
}

// MARK: - Sidebar

private enum SidebarSelection: Hashable {
    case mode(WorkspaceMode)
    case folder(String)
}

private struct WorkspaceSidebar: View {
    @ObservedObject var model: AppModel

    private var folderNodes: [ArchiveFolderNode] {
        ArchiveFolderNode.makeTree(from: model.items)
    }

    private var selection: Binding<SidebarSelection?> {
        Binding(
            get: {
                if model.mode == .extract, model.archiveURL != nil {
                    return .folder(model.selectedFolderPath)
                }
                return .mode(model.mode)
            },
            set: { newValue in
                guard let newValue else { return }
                switch newValue {
                case .mode(let mode):
                    model.selectMode(mode)
                case .folder(let path):
                    model.selectedFolderPath = path
                    model.selectedIDs = []
                }
            }
        )
    }

    var body: some View {
        List(selection: selection) {
            Section("工作区") {
                ForEach(WorkspaceMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbol)
                        .tag(SidebarSelection.mode(mode))
                }
            }

            if model.mode == .extract {
                Section("归档") {
                    if model.archiveURL == nil {
                        Text("拖入或打开一个压缩包")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Label(
                            model.archiveURL?.lastPathComponent ?? "归档",
                            systemImage: "archivebox.fill"
                        )
                        .tag(SidebarSelection.folder(""))

                        OutlineGroup(folderNodes, children: \.children) { node in
                            Label(node.name, systemImage: "folder")
                                .tag(SidebarSelection.folder(node.path))
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 300)
    }
}

// MARK: - Archive workspace

private struct ArchiveWorkspaceView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ArchivePathBar(model: model)
            Divider()
            ArchiveTableView(model: model)
            Divider()
            ExtractionOptionsView(model: model)
        }
    }
}

private struct ArchivePathBar: View {
    @ObservedObject var model: AppModel

    private var breadcrumb: String {
        if let nested = model.currentNestedBreadcrumbTitle {
            return "嵌套归档 / \(nested)"
        }
        if model.selectedFolderPath.isEmpty {
            return model.archiveURL?.lastPathComponent ?? "归档"
        }
        return model.selectedFolderPath
    }

    var body: some View {
        HStack(spacing: 8) {
            if model.canNavigateBack || !model.selectedFolderPath.isEmpty {
                Button {
                    model.navigateUp()
                } label: {
                    Image(systemName: "chevron.up")
                }
                .buttonStyle(.borderless)
                .help("返回上一级文件夹")
            }

            Image(systemName: "folder")
                .foregroundStyle(.secondary)

            Text(breadcrumb)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            if !model.searchText.isEmpty {
                Text("\(model.filteredItems.count) 项匹配")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.bar)
    }
}

private struct ArchiveTableView: View {
    @ObservedObject var model: AppModel
    @State private var columnCustomization = TableColumnCustomization<ArchiveItem>()
    @State private var sortOrder: [KeyPathComparator<ArchiveItem>] = []
    @AppStorage("nanzip.archive.columnCustomization.data") private var columnCustomizationData = Data()

    private var displayedItems: [ArchiveItem] {
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            return sortOrder.isEmpty ? model.filteredItems : model.filteredItems.sorted(using: sortOrder)
        }
        var rows: [ArchiveItem] = []
        func appendChildren(of parent: String) {
            var children = model.items.filter { $0.parentPath == parent }
            if !sortOrder.isEmpty {
                children.sort(using: sortOrder)
            }
            for child in children {
                rows.append(child)
                if child.isDirectory, model.expandedFolderPaths.contains(child.path) {
                    appendChildren(of: child.path)
                }
            }
        }
        appendChildren(of: model.selectedFolderPath)
        return rows
    }

    var body: some View {
        Group {
            if model.isLoading {
                ContentUnavailableView {
                    ProgressView().controlSize(.large)
                } description: {
                    Text("正在读取归档目录…")
                }
            } else if displayedItems.isEmpty {
                ContentUnavailableView(
                    model.searchText.isEmpty ? "此文件夹为空" : "没有匹配的文件",
                    systemImage: model.searchText.isEmpty ? "folder" : "magnifyingglass"
                )
            } else {
                archiveTable
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: model.selectedIDs) { _, _ in
            model.updatePreviewForSelection()
        }
        .onAppear(perform: restoreColumnCustomization)
        .onChange(of: columnCustomization) { _, customization in
            if let data = try? JSONEncoder().encode(customization) {
                columnCustomizationData = data
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .nanZipResetColumnCustomization)) { _ in
            columnCustomization = TableColumnCustomization<ArchiveItem>()
        }
    }

    private var archiveTable: some View {
        Table(
            displayedItems,
            selection: $model.selectedIDs,
            sortOrder: $sortOrder,
            columnCustomization: $columnCustomization
        ) {
            tableColumns
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: ArchiveItem.ID.self) { ids in
            if ids.count == 1,
               let item = model.items.first(where: { ids.contains($0.id) }) {
                Button(item.isDirectory ? "进入文件夹" : "打开所选") {
                    if item.isDirectory {
                        model.enterFolder(item)
                    } else {
                        model.openSelectedItem()
                    }
                }
                Divider()
                Button("预览") { model.beginPreview(item) }
                    .disabled(item.isDirectory)
                Button("打开嵌套归档") { model.openNestedArchive() }
                    .disabled(!ArchiveService.supportedExtensions.contains(
                        (item.name as NSString).pathExtension.lowercased()
                    ))
                Divider()
            }
            if !ids.isEmpty {
                Button(ids.count == 1 ? "复制路径" : "复制 \(ids.count) 个路径") {
                    model.copySelectedPaths()
                }
            }
        } primaryAction: { ids in
            guard ids.count == 1,
                  let item = model.items.first(where: { ids.contains($0.id) }) else { return }
            model.openItem(item)
        }
    }

    @TableColumnBuilder<ArchiveItem, KeyPathComparator<ArchiveItem>>
    private var tableColumns: some TableColumnContent<ArchiveItem, KeyPathComparator<ArchiveItem>> {
        TableColumn("名称", value: \.name) { (item: ArchiveItem) in
            HStack(spacing: 4) {
                if item.isDirectory, model.folderHasChildren(item.path) {
                    Button {
                        model.toggleFolderExpansion(item.path)
                    } label: {
                        Image(systemName: model.expandedFolderPaths.contains(item.path)
                            ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 12, height: 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                } else {
                    Color.clear.frame(width: 12, height: 12)
                }
                Label {
                    Text(item.name).lineLimit(1)
                } icon: {
                    Image(systemName: item.isDirectory ? "folder.fill" : fileIcon(for: item))
                        .foregroundStyle(item.isDirectory ? .blue : .secondary)
                }
                .onDrag { dragProvider(for: item) }
            }
            .padding(.leading, CGFloat(indentLevel(for: item)) * 14)
        }
        .width(min: 200, ideal: 230)
        .customizationID("name")

        TableColumn("原始大小", value: \.size) { item in
            Text(item.isDirectory ? "—" : Formatting.bytes(item.size))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .width(min: 65, ideal: 72)
        .customizationID("originalSize")

        TableColumn("压缩后", value: \.compressedSize) { item in
            Text(item.isDirectory ? "—" : Formatting.bytes(item.compressedSize))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .width(min: 65, ideal: 72)
        .customizationID("packedSize")

        TableColumn("压缩率", value: \.sortRatio) { item in
            Text(ratioText(item))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .width(min: 50, ideal: 55)
        .customizationID("ratio")

        TableColumn("修改日期", value: \.modifiedSort) { item in
            Text(Formatting.date(item.modifiedAt))
                .foregroundStyle(.secondary)
        }
        .width(min: 100, ideal: 120)
        .customizationID("modified")

        TableColumn("方法", value: \.method) { item in
            Text(item.isDirectory ? "—" : (item.method.isEmpty ? "—" : item.method))
                .foregroundStyle(.tertiary)
        }
        .width(min: 55, ideal: 65)
        .customizationID("method")
    }

    private func indentLevel(for item: ArchiveItem) -> Int {
        let prefix = model.selectedFolderPath.isEmpty ? "" : model.selectedFolderPath + "/"
        let relative = item.path.hasPrefix(prefix)
            ? String(item.path.dropFirst(prefix.count))
            : item.path
        return max(0, relative.split(separator: "/").count - 1)
    }

    private func dragProvider(for item: ArchiveItem) -> NSItemProvider {
        guard let archiveURL = model.archiveURL else { return NSItemProvider() }
        let provider = NSItemProvider()
        provider.suggestedName = item.name

        let identifier: String
        if item.isDirectory {
            identifier = UTType.folder.identifier
        } else {
            let ext = (item.name as NSString).pathExtension
            identifier = UTType(filenameExtension: ext)?.identifier ?? UTType.data.identifier
        }

        let password = model.password.isEmpty ? nil : model.password
        let encoding = model.compressionFilenameEncoding
        let selectedPaths: Set<String> = item.isDirectory
            ? Set(model.items
                .filter { $0.path == item.path || $0.path.hasPrefix(item.path + "/") }
                .map(\.path))
            : [item.path]
        provider.registerFileRepresentation(
            forTypeIdentifier: identifier,
            fileOptions: [],
            visibility: .all
        ) { completion in
            Task {
                do {
                    let url = try await ArchiveEntryExporter.export(
                        archiveURL: archiveURL,
                        entryPath: item.path,
                        name: item.name,
                        selectedPaths: selectedPaths,
                        password: password,
                        filenameEncoding: encoding
                    )
                    completion(url, false, nil)
                } catch {
                    completion(nil, false, error)
                }
            }
            return nil
        }
        return provider
    }

    private func restoreColumnCustomization() {
        guard !columnCustomizationData.isEmpty,
              let customization = try? JSONDecoder().decode(
                TableColumnCustomization<ArchiveItem>.self,
                from: columnCustomizationData
              ) else { return }
        columnCustomization = customization
    }

    private func ratioText(_ item: ArchiveItem) -> String {
        guard !item.isDirectory, let ratio = item.compressionRatio else { return "—" }
        return String(format: "%.0f%%", ratio * 100)
    }

    private func fileIcon(for item: ArchiveItem) -> String {
        switch (item.name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg", "png", "heic", "gif", "webp": return "photo"
        case "mp4", "mov", "mkv", "avi": return "film"
        case "mp3", "wav", "flac", "aac": return "waveform"
        case "pdf": return "doc.richtext"
        case "txt", "md", "rtf": return "doc.text"
        case "swift", "py", "js", "ts", "c", "h", "cpp":
            return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
        }
    }
}

// MARK: - Archive actions menu

private struct ArchiveActionsMenuContent: View {
    @ObservedObject var model: AppModel

    private var canRepair: Bool {
        model.archiveURL?.pathExtension.lowercased() == "zip" && !model.isBusy
    }

    var body: some View {
        Button("智能解压") { model.extractSmart() }
            .disabled(!model.canExtract)
        Button("解压到当前目录") { model.extractHere() }
            .disabled(!model.canExtract)
        Button("解压到指定文件夹…") { model.extractToChosenFolder() }
            .disabled(!model.canExtract)

        Divider()

        Button("添加文件…") { model.presentAddFilesPanel() }
            .disabled(!model.canAddToArchive)
        Button("替换所选…") { model.presentReplaceFilePanel() }
            .disabled(!model.canReplaceSelected)
        Button("删除所选") { model.deleteSelectedEntries() }
            .disabled(!model.canDeleteSelected)
        Button("测试压缩包") { model.testCurrentArchive() }
            .disabled(!model.canTestArchive)
        Button("修复 ZIP 副本…") { model.presentRepairPanel() }
            .disabled(!canRepair)

        Divider()

        Button("预览所选") {
            if let item = model.selectedItems.first {
                model.beginPreview(item)
            }
        }
        .disabled(!model.canPreviewSelected)
        Button("浏览嵌套归档") { model.openNestedArchive() }
            .disabled(!model.canOpenNestedArchive)
        Button("复制所选路径") { model.copySelectedPaths() }
            .disabled(model.selectedItems.isEmpty)

        if let archiveURL = model.archiveURL {
            Divider()
            Button("在 Finder 中显示归档") {
                NSWorkspace.shared.activateFileViewerSelecting([archiveURL])
            }
        }
    }
}

// MARK: - Extraction footer

private struct ExtractionOptionsView: View {
    @ObservedObject var model: AppModel
    @State private var showsOptions = false

    var body: some View {
        VStack(spacing: 8) {
            if model.isExtracting {
                ProgressStatusView(progress: model.progress, currentPath: model.currentPath)
            }

            HStack(spacing: 10) {
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
                Text(model.destinationURL?.path ?? "未选择解压位置")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(model.destinationURL == nil ? .secondary : .primary)
                Button("更改…") { model.presentDestinationPanel() }
                    .controlSize(.small)
                if model.destinationURL != nil {
                    Button {
                        model.revealDestination()
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .buttonStyle(.borderless)
                    .help("在 Finder 中显示解压位置")
                }

                Spacer()

                Button {
                    showsOptions.toggle()
                } label: {
                    Label("解压选项", systemImage: "slider.horizontal.3")
                }
                .popover(isPresented: $showsOptions, arrowEdge: .bottom) {
                    optionsPopover
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
        .onChange(of: model.extractionPolicy) { _, newPolicy in
            // An automatic rule should take effect even if a destination was
            // chosen earlier in the session.
            if newPolicy != .custom {
                model.destinationIsUserSelected = false
            }
        }
    }

    private var optionsPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("解压选项")
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("解压规则")
                    Picker("解压规则", selection: $model.extractionPolicy) {
                        ForEach(ExtractionDestinationPolicy.allCases, id: \.self) { policy in
                            Text(policy.title).tag(policy)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                GridRow {
                    Text("同名文件")
                    Picker("同名文件", selection: $model.overwritePolicy) {
                        ForEach(ArchiveOverwritePolicy.allCases, id: \.self) { policy in
                            Text(policy.title).tag(policy)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                GridRow {
                    Text("文件名编码")
                    Picker("文件名编码", selection: $model.compressionFilenameEncoding) {
                        ForEach(ArchiveFilenameEncoding.allCases, id: \.self) { encoding in
                            Text(encoding.title).tag(encoding)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
                GridRow {
                    Text("密码")
                    SecureField("可选密码", text: $model.password)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 190)
                        .onSubmit { model.reloadWithPassword() }
                }
                GridRow {
                    Text("")
                    Toggle("记住密码", isOn: $model.rememberPassword)
                        .toggleStyle(.checkbox)
                }
            }
            .onChange(of: model.compressionFilenameEncoding) { _, _ in
                model.reloadWithPassword()
            }

            HStack {
                Spacer()
                Button("完成") { showsOptions = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 370)
    }
}

// MARK: - Preview inspector

private struct ArchivePreviewInspector: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var preferences = AppPreferences.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("快速预览")
                        .font(.headline)
                    Text(model.previewItem?.name ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button {
                    model.revealPreviewFile()
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                }
                .buttonStyle(.borderless)
                .disabled(model.previewURL == nil)
                .help("在 Finder 中显示临时预览文件")
                Button {
                    preferences.showPreviewPane = false
                    model.clearPreview()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("关闭预览面板")
            }
            .padding(12)
            Divider()

            if model.isPreviewing {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.large)
                    Text("仅提取当前条目…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = model.previewError {
                ContentUnavailableView(
                    "无法预览",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else if let item = model.previewItem,
                      ArchiveService.supportedExtensions.contains(
                        (item.name as NSString).pathExtension.lowercased()
                      ) {
                ContentUnavailableView {
                    Label("嵌套归档", systemImage: "archivebox")
                } description: {
                    Text("使用 NanZip 的内置归档浏览器打开，不交给第三方预览扩展。")
                } actions: {
                    Button("直接浏览") { model.openNestedArchive() }
                }
            } else if let previewURL = model.previewURL {
                QuickLookPreviewView(url: previewURL)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "选择一个文件",
                    systemImage: "eye",
                    description: Text("图片、文档、PDF、音视频等将在这里显示。")
                )
            }
        }
    }
}

private struct QuickLookPreviewView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        view.previewItem = url as NSURL
    }
}

// MARK: - Compression

private struct CompressionWorkspaceView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                CompressionInputsView(model: model)
                CompressionOptionsView(model: model)
            }
            .padding(16)
        }
    }
}

private struct CompressionInputsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        GroupBox("添加到压缩包") {
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button("添加…") { model.presentCompressionInputPanel() }
                    Button("清空") {
                        model.compressionInputs.removeAll()
                        model.compressionDestinationURL = nil
                        model.compressionStatusMessage = "选择文件或文件夹后开始压缩"
                    }
                    .disabled(model.compressionInputs.isEmpty)
                }
                .padding(.bottom, 8)

                Divider()

                if model.compressionInputs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "plus.rectangle.on.folder")
                            .font(.system(size: 32))
                            .foregroundStyle(.secondary)
                        Text("拖入文件或文件夹")
                            .font(.headline)
                        Text("文件夹会保留自身名称")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 150)
                } else {
                    List {
                        ForEach(model.compressionInputs, id: \.self) { url in
                            HStack(spacing: 9) {
                                Image(systemName: isDirectory(url) ? "folder.fill" : "doc.fill")
                                    .foregroundStyle(isDirectory(url) ? .blue : .secondary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(url.lastPathComponent).lineLimit(1)
                                    Text(url.deletingLastPathComponent().path)
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button {
                                    model.removeCompressionInput(url)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.borderless)
                                .help("移除")
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .listStyle(.inset)
                    .frame(minHeight: 150)
                }
            }
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        var value: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &value) && value.boolValue
    }
}

private struct CompressionOptionsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        GroupBox("压缩设置") {
            VStack(spacing: 12) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        Text("文件名")
                        HStack {
                            Text(model.compressionDestinationURL?.path ?? "请选择保存位置")
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("浏览…") { model.presentCompressionDestinationPanel() }
                        }
                    }
                    GridRow {
                        Text("压缩格式")
                        Picker("压缩格式", selection: $model.compressionFormat) {
                            ForEach(CompressionFormat.allCases, id: \.self) { format in
                                Text(format.title).tag(format)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 150)
                        .onChange(of: model.compressionFormat) { _, _ in
                            model.refreshCompressionDestinationForFormat()
                        }
                    }
                    GridRow {
                        Text("压缩级别")
                        Picker("压缩级别", selection: $model.compressionLevel) {
                            ForEach(CompressionLevel.allCases, id: \.self) { level in
                                Text(level.title).tag(level)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 150)
                    }
                    GridRow {
                        Text("密码")
                        HStack {
                            SecureField("可选密码", text: $model.compressionPassword)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 220)
                                .disabled(!model.compressionFormatSupportsEncryption)
                            if model.compressionFormatSupportsEncryption {
                                Text("AES")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(.blue.opacity(0.1), in: Capsule())
                            } else {
                                Text("该格式不支持密码")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    GridRow {
                        Text("分卷")
                        HStack {
                            Picker("分卷大小", selection: $model.compressionVolumeChoice) {
                                ForEach(CompressionVolumeChoice.allCases) { choice in
                                    Text(choice.title).tag(choice)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(width: 150)
                            Text("生成 .001、.002… 分卷")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    GridRow {
                        Text("文件名编码")
                        Picker("文件名编码", selection: $model.compressionFilenameEncoding) {
                            ForEach(ArchiveFilenameEncoding.allCases, id: \.self) { encoding in
                                Text(encoding.title).tag(encoding)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 220)
                    }
                }

                Divider()

                HStack {
                    if model.isCompressing {
                        ProgressStatusView(progress: model.compressionProgress, currentPath: model.compressionCurrentPath)
                    } else {
                        Text(model.compressionStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("取消") { model.selectMode(.extract) }
                        .disabled(model.isCompressing)
                }
            }
        }
    }
}

// MARK: - Batch

private struct BatchWorkspaceView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                Picker("批量模式", selection: $model.batchMode) {
                    ForEach(BatchOperationMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
                .onChange(of: model.batchMode) { _, _ in
                    model.clearBatchQueue()
                }

                Spacer()

                Button("选择输出目录…") { model.presentBatchOutputPanel() }
            }

            HStack(spacing: 14) {
                Label(
                    model.batchOutputDirectory?.path ?? "输出到各文件所在目录",
                    systemImage: "folder"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

                if model.batchMode == .extract {
                    Picker("解压规则", selection: $model.extractionPolicy) {
                        ForEach(ExtractionDestinationPolicy.allCases, id: \.self) {
                            Text($0.title).tag($0)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 170)
                } else {
                    Picker("格式", selection: $model.compressionFormat) {
                        ForEach(CompressionFormat.allCases, id: \.self) {
                            Text($0.title).tag($0)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 140)
                    Picker("分卷", selection: $model.compressionVolumeChoice) {
                        ForEach(CompressionVolumeChoice.allCases) {
                            Text($0.title).tag($0)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 130)
                }

                Picker("同名文件", selection: $model.overwritePolicy) {
                    ForEach(ArchiveOverwritePolicy.allCases, id: \.self) {
                        Text($0.title).tag($0)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 170)

                Spacer()
            }

            GroupBox("任务队列") {
                VStack(spacing: 0) {
                    HStack {
                        Text("\(model.batchItems.count) 项")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("清空") { model.clearBatchQueue() }
                            .disabled(model.batchItems.isEmpty || model.isBatchRunning)
                    }
                    .padding(.bottom, 8)

                    Divider()

                    if model.batchItems.isEmpty {
                        ContentUnavailableView(
                            model.batchMode == .extract ? "添加多个压缩包" : "添加多个文件或文件夹",
                            systemImage: "square.stack.3d.up",
                            description: Text("每个任务会生成独立结果，并逐项显示成功或失败原因。")
                        )
                        .frame(maxHeight: .infinity)
                    } else {
                        List {
                            ForEach(model.batchItems) { item in
                                HStack(spacing: 10) {
                                    Image(systemName: item.state.symbol)
                                        .foregroundStyle(color(for: item.state))
                                        .frame(width: 18)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.url.lastPathComponent).lineLimit(1)
                                        Text(item.state.title)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button {
                                        model.batchItems.removeAll { $0.id == item.id }
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .foregroundStyle(.tertiary)
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(model.isBatchRunning)
                                }
                                .padding(.vertical, 3)
                            }
                        }
                        .listStyle(.inset)
                    }
                }
            }
            .frame(maxHeight: .infinity)

            HStack {
                if model.isBatchRunning {
                    ProgressView(value: model.batchProgress)
                        .frame(maxWidth: 300)
                }
                Text(model.batchStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if model.isBatchRunning {
                    Button("取消") { model.cancelCurrentOperation() }
                }
            }
        }
        .padding(16)
    }

    private func color(for state: BatchItemState) -> Color {
        switch state {
        case .waiting: return .secondary
        case .running: return .blue
        case .success: return .green
        case .failed: return .red
        }
    }
}

// MARK: - Shared views

private struct ProgressStatusView: View {
    let progress: Double
    let currentPath: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: progress)
            HStack {
                Text(currentPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct EmptyDropView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ContentUnavailableView {
            Label("NanZip", systemImage: "archivebox")
        } description: {
            VStack(spacing: 6) {
                Text("打开压缩包以浏览和解压，或新建自己的归档。也可以直接把文件拖入窗口。")
                Text("支持 ZIP、7Z、TAR.GZ、TAR.BZ2、TAR.XZ、RAR 等格式")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } actions: {
            Button("打开压缩包…") { model.presentOpenPanel() }
                .buttonStyle(.borderedProminent)
            Button("新建压缩包") { model.selectMode(.compress) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DropOverlay: View {
    let mode: WorkspaceMode

    private var accent: Color { mode == .extract ? .blue : .cyan }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Group {
            if #available(macOS 26.0, *) {
                Color.clear
                    .glassEffect(.regular.tint(accent.opacity(0.18)).interactive(), in: shape)
                    .overlay {
                        shape.strokeBorder(accent, style: StrokeStyle(lineWidth: 2, dash: [10, 7]))
                    }
            } else {
                shape
                    .fill(accent.opacity(0.08))
                    .overlay {
                        shape.strokeBorder(accent, style: StrokeStyle(lineWidth: 2, dash: [10, 7]))
                    }
            }
        }
        .overlay {
            VStack(spacing: 10) {
                Image(systemName: mode == .extract ? "arrow.down.doc.fill" : "arrow.up.doc.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(accent)
                Text(mode == .extract ? "松开以打开压缩包" : "松开以添加项目")
                    .font(.headline)
                    .foregroundStyle(accent)
            }
        }
    }
}

private struct StatusBarView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            if model.isBusy {
                ProgressView().controlSize(.small)
            }

            if model.mode == .extract, model.archiveURL != nil {
                Text("\(model.selectedItems.count) 项已选")
                if !model.selectedItems.isEmpty {
                    Text("原始 \(Formatting.bytes(model.selectedUncompressedTotal))")
                    Text("压缩后 \(Formatting.bytes(model.selectedCompressedTotal))")
                } else {
                    Text("文件 \(model.fileCount)")
                    Text("原始 \(Formatting.bytes(model.totalUncompressedSize))")
                }
                Text("归档 \(Formatting.bytes(model.archiveFileSize))")
                if let ratio = model.archiveCompressionRatio {
                    Text("压缩至 \(Int((ratio * 100).rounded()))%")
                }
                Spacer()
                Text(model.statusMessage)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if model.mode == .compress {
                Text(model.compressionStatusMessage)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text(model.compressionDestinationURL?.path ?? "未选择保存位置")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text(model.statusMessage)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
            }
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

// MARK: - Folder tree

private struct ArchiveFolderNode: Identifiable {
    let id: String
    let path: String
    let name: String
    let children: [ArchiveFolderNode]?

    static func makeTree(from items: [ArchiveItem]) -> [ArchiveFolderNode] {
        var paths = Set<String>()
        for item in items {
            let components = item.path.split(separator: "/").map(String.init)
            guard !components.isEmpty else { continue }
            let directoryComponents = item.isDirectory ? components : Array(components.dropLast())
            for index in 1...max(1, directoryComponents.count) where index <= directoryComponents.count {
                paths.insert(directoryComponents.prefix(index).joined(separator: "/"))
            }
        }

        func parentPath(of path: String) -> String {
            let components = path.split(separator: "/")
            guard components.count > 1 else { return "" }
            return components.dropLast().joined(separator: "/")
        }

        func children(of parent: String) -> [ArchiveFolderNode] {
            paths
                .filter { parentPath(of: $0) == parent }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                .map { path in
                    let nested = children(of: path)
                    return ArchiveFolderNode(
                        id: path,
                        path: path,
                        name: path.split(separator: "/").last.map(String.init) ?? path,
                        children: nested.isEmpty ? nil : nested
                    )
                }
        }
        return children(of: "")
    }
}

private extension ArchiveItem {
    var sortRatio: Double {
        compressionRatio ?? -1
    }

    var modifiedSort: Date {
        modifiedAt ?? .distantPast
    }
}
