import AppKit
import NanZipCore
import SwiftUI
import UniformTypeIdentifiers

enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case association
    case finder
    case extraction
    case compression
    case view
    case advanced
    case passwords
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "通用"
        case .association: return "文件关联"
        case .finder: return "Finder 菜单"
        case .extraction: return "解压"
        case .compression: return "压缩"
        case .view: return "查看与编辑"
        case .advanced: return "高级"
        case .passwords: return "密码管理器"
        case .about: return "关于"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .association: return "square.on.square"
        case .finder: return "folder.badge.gearshape"
        case .extraction: return "arrow.down.doc"
        case .compression: return "archivebox"
        case .view: return "eye"
        case .advanced: return "wrench.and.screwdriver"
        case .passwords: return "key.fill"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var preferences = AppPreferences.shared

    @State private var section: SettingsSection? = .general
    @State private var accounts: [String] = []
    @State private var keychainMessage = ""
    @State private var currentZIPHandler = "正在检查…"
    @State private var stagingMessage = ""
    @State private var showResetConfirmation = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detail
        }
        .frame(width: 780, height: 540)
        .onAppear(perform: reloadAll)
        .onChange(of: preferences.defaultFilenameEncoding) { _, _ in
            model.reloadWithPassword()
        }
        .onChange(of: preferences.showPreviewPane) { _, newValue in
            if !newValue { model.clearPreview() }
        }
        .alert("恢复默认设置？", isPresented: $showResetConfirmation) {
            Button("恢复默认", role: .destructive) {
                preferences.resetAll()
                model.applyPreferences()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("所有偏好设置将恢复为初始值。已保存的钥匙串密码和列布局不受影响。")
        }
    }

    private var sidebar: some View {
        List(SettingsSection.allCases, selection: $section) { item in
            Label(item.title, systemImage: item.symbol)
                .tag(item)
        }
        .listStyle(.sidebar)
        .frame(width: 196)
        .background(.regularMaterial)
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text((section ?? .general).title)
                        .font(.title2.weight(.semibold))
                    Text(subtitle(for: section ?? .general))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 2)

                switch section ?? .general {
                case .general: generalSettings
                case .association: associationSettings
                case .finder: finderSettings
                case .extraction: extractionSettings
                case .compression: compressionSettings
                case .view: viewSettings
                case .advanced: advancedSettings
                case .passwords: passwordSettings
                case .about: aboutSettings
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func subtitle(for section: SettingsSection) -> String {
        switch section {
        case .general: return "窗口行为、确认提示与浏览偏好"
        case .association: return "让 NanZip 处理双击打开的压缩包"
        case .finder: return "右键菜单与系统服务入口"
        case .extraction: return "新归档的默认解压规则与后处理"
        case .compression: return "新建压缩包的默认格式与验证"
        case .view: return "侧边栏、预览面板与表格列布局"
        case .advanced: return "共享暂存区、归档引擎与重置选项"
        case .passwords: return "登录钥匙串中保存的归档密码"
        case .about: return "版本、引擎与项目信息"
        }
    }

    // MARK: - General

    private var generalSettings: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "窗口行为") {
                SettingsToggleRow(
                    title: "关闭最后一个窗口后退出 NanZip",
                    subtitle: "关闭后不再驻留 Dock；从 Finder 再次打开即可恢复。",
                    isOn: $preferences.quitWhenLastWindowClosed
                )
                Divider()
                SettingsToggleRow(
                    title: "按下 Esc 关闭窗口",
                    subtitle: "在归档工作区按 Esc 关闭当前窗口，符合 Bandizip 的操作习惯。",
                    isOn: $preferences.escClosesWindow
                )
                Divider()
                SettingsToggleRow(
                    title: "删除归档条目前先确认",
                    subtitle: "删除的是归档内部条目，不会影响磁盘上的原始文件。",
                    isOn: $preferences.confirmBeforeDelete
                )
            }

            SettingsCard(title: "浏览体验") {
                SettingsToggleRow(
                    title: "选择文件时自动预览",
                    subtitle: "选中单个条目时自动在右侧面板中提取并预览。",
                    isOn: $preferences.autoPreviewSelection
                )
                Divider()
                SettingsToggleRow(
                    title: "显示侧边栏",
                    subtitle: "显示归档文件夹树。",
                    isOn: $preferences.showSidebar
                )
                Divider()
                SettingsToggleRow(
                    title: "显示预览面板",
                    subtitle: "在文件表格右侧显示快速预览。",
                    isOn: $preferences.showPreviewPane
                )
            }

            HStack {
                Button("恢复默认设置…") { showResetConfirmation = true }
                Spacer()
                Text("偏好设置会自动保存")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - Association

    private var associationSettings: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "默认压缩包应用") {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("当前 ZIP 默认应用")
                        Text(currentZIPHandler)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("刷新") { refreshZIPHandler() }
                }
                Divider()
                Text("macOS 会保留系统确认流程，不会静默修改文件关联。设置后双击 ZIP 将由 NanZip 打开。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("将 NanZip 设为默认 ZIP 应用") {
                    model.setNanZipAsDefaultArchiveApplication()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        refreshZIPHandler()
                    }
                }
                .buttonStyle(.borderedProminent)
            }

            SettingsCard(title: "支持的扩展名", subtitle: "由内置 7-Zip 26.06 引擎读取") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(ArchiveService.supportedExtensions.sorted(), id: \.self) { ext in
                        Text(ext.uppercased())
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity)
                            .background(.secondary.opacity(0.09), in: Capsule())
                    }
                }
            }
        }
    }

    // MARK: - Finder

    private var finderSettings: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "Finder 右键菜单") {
                Label("NanZip 子菜单：智能解压、解压到当前位置、解压到指定文件夹、压缩为 ZIP", systemImage: "cursorarrow.click.2")
                    .fixedSize(horizontal: false, vertical: true)
                Text("菜单由 Finder Sync 扩展提供。扩展启用后，Finder 侧边栏会出现 NanZip 条目，右键菜单中会多出 NanZip 操作。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                Text("如果菜单没有出现，请先在系统设置的“登录项与扩展”中启用 NanZip 扩展，然后重新启动 Finder。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("打开系统扩展设置…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }

            SettingsCard(title: "系统服务") {
                Label("快速操作：压缩为 ZIP、解压到当前位置、用 NanZip 解压…", systemImage: "bolt.badge.clock")
                    .fixedSize(horizontal: false, vertical: true)
                Text("服务入口位于“访达 › 服务”菜单与右键“快速操作”中，可自行在系统设置里启用或排序。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Extraction

    private var extractionSettings: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "默认解压规则") {
                SettingsPickerRow(title: "目标位置", subtitle: "智能解压会根据归档根目录自动选择结果文件夹。") {
                    Picker("目标位置", selection: extractionPolicyBinding) {
                        ForEach(ExtractionDestinationPolicy.allCases, id: \.self) { policy in
                            Text(policy.title).tag(policy)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                Divider()
                SettingsPickerRow(title: "同名文件", subtitle: "解压目标中已存在同名文件时的处理方式。") {
                    Picker("同名文件", selection: overwritePolicyBinding) {
                        ForEach(ArchiveOverwritePolicy.allCases, id: \.self) { policy in
                            Text(policy.title).tag(policy)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                Divider()
                SettingsPickerRow(title: "文件名编码", subtitle: "用于读取旧 ZIP 中的非 UTF-8 文件名。") {
                    Picker("文件名编码", selection: filenameEncodingBinding) {
                        ForEach(ArchiveFilenameEncoding.allCases, id: \.self) { encoding in
                            Text(encoding.title).tag(encoding)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
            }

            SettingsCard(title: "解压后处理") {
                SettingsToggleRow(
                    title: "成功后自动在 Finder 中显示",
                    subtitle: "解压完成后选中输出文件夹。",
                    isOn: $preferences.revealAfterExtraction
                )
                Divider()
                SettingsToggleRow(
                    title: "记住成功解压的密码",
                    subtitle: "仅在勾选“记住密码”并成功解压后写入登录钥匙串。",
                    isOn: $preferences.rememberExtractedPasswords
                )
            }
        }
    }

    // MARK: - Compression

    private var compressionSettings: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "默认压缩设置") {
                SettingsPickerRow(title: "格式", subtitle: "新建压缩包时预选的格式。") {
                    Picker("格式", selection: compressionFormatBinding) {
                        ForEach(CompressionFormat.allCases, id: \.self) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                Divider()
                SettingsPickerRow(title: "压缩级别", subtitle: "快速、平衡或最小体积。") {
                    Picker("压缩级别", selection: compressionLevelBinding) {
                        ForEach(CompressionLevel.allCases, id: \.self) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                Divider()
                SettingsPickerRow(title: "分卷大小", subtitle: "默认不生成分卷。") {
                    Picker("分卷大小", selection: compressionVolumeBinding) {
                        ForEach(CompressionVolumeChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
            }

            SettingsCard(title: "压缩后处理") {
                SettingsToggleRow(
                    title: "创建后自动测试压缩包",
                    subtitle: "使用 7-Zip 校验新压缩包，失败时在状态栏提示。",
                    isOn: $preferences.autoTestAfterCompression
                )
                Divider()
                SettingsToggleRow(
                    title: "成功后把源文件移到废纸篓",
                    subtitle: "归档创建成功后清理输入文件；可从废纸篓恢复。",
                    isOn: $preferences.trashSourcesAfterCompression
                )
            }
        }
    }

    // MARK: - View / Edit

    private var viewSettings: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "工作区面板") {
                SettingsToggleRow(
                    title: "显示侧边栏",
                    subtitle: "归档文件夹树。",
                    isOn: $preferences.showSidebar
                )
                Divider()
                SettingsToggleRow(
                    title: "显示预览面板",
                    subtitle: "选中文件后显示快速预览。",
                    isOn: $preferences.showPreviewPane
                )
                Divider()
                SettingsToggleRow(
                    title: "选择文件时自动预览",
                    subtitle: "关闭后需在右键菜单里手动选择“预览”。",
                    isOn: $preferences.autoPreviewSelection
                )
            }

            SettingsCard(title: "文件表格") {
                Text("拖动列标题可调整顺序与宽度；在列标题右键菜单中可隐藏或显示列。设置会按会话持久保存。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("恢复默认列布局") {
                        UserDefaults.standard.removeObject(
                            forKey: "nanzip.archive.columnCustomization.data"
                        )
                        NotificationCenter.default.post(
                            name: .nanZipResetColumnCustomization,
                            object: nil
                        )
                    }
                    Spacer()
                }
            }
        }
    }

    // MARK: - Advanced

    private var advancedSettings: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "归档引擎") {
                Label(
                    ArchiveOperationBridge.hasEmbeddedXPCService
                        ? "使用独立沙盒 XPC 服务与内置 7-Zip 26.06"
                        : "当前上下文使用本机 7-Zip 引擎",
                    systemImage: "checkmark.shield.fill"
                )
                Label("主应用启用 App Sandbox", systemImage: "checkmark.shield.fill")
                Label("XPC 仅接受共享暂存区中的路径", systemImage: "checkmark.shield.fill")
            }

            SettingsCard(title: "共享暂存区") {
                Text(XPCSharedStorage.stagingRoot.path)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
                Text("用户选择的文件会先复制到这里，再交给沙盒 XPC 服务处理。过期目录会自动清理。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("立即清理过期缓存") {
                        XPCSharedStorage.removeStaleDirectories(olderThan: 0)
                        stagingMessage = "已清理共享暂存区中的缓存文件"
                    }
                    if !stagingMessage.isEmpty {
                        Text(stagingMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

            SettingsCard(title: "重置") {
                Text("恢复所有界面与操作偏好；不会删除列布局、密码或已创建的压缩包。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("恢复默认设置…") { showResetConfirmation = true }
            }
        }
    }

    // MARK: - Passwords

    private var passwordSettings: some View {
        VStack(spacing: 14) {
            SettingsCard(
                title: "Keychain 密码管理器",
                subtitle: "密码只保存在登录钥匙串；归档成功解压或测试后可选择记住。"
            ) {
                HStack {
                    Text(accounts.isEmpty ? "尚未保存归档密码" : "已保存 \(accounts.count) 个归档密码")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("刷新") { reloadAccounts() }
                }

                if !accounts.isEmpty {
                    Divider()
                    ForEach(Array(accounts.enumerated()), id: \.element) { index, account in
                        if index > 0 { Divider() }
                        HStack(spacing: 9) {
                            Image(systemName: "archivebox")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text((account as NSString).lastPathComponent)
                                    .lineLimit(1)
                                Text(account)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                try? PasswordStore.deleteAccount(account)
                                reloadAccounts()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("从钥匙串删除此密码")
                        }
                        .padding(.vertical, 2)
                    }
                }

                if !keychainMessage.isEmpty {
                    Text(keychainMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - About

    private var aboutSettings: some View {
        VStack(spacing: 14) {
            SettingsCard(title: "NanZip") {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("NanZip").font(.title2.weight(.bold))
                        Text(versionText)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Text("原生 macOS 归档工作区")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Text("ZIP、7Z、TAR.GZ、TAR.BZ2、TAR.XZ 创建与浏览；分卷、AES 加密、智能解压、归档内预览、嵌套浏览、批量处理与 ZIP 修复。")
                    .fixedSize(horizontal: false, vertical: true)
            }

            SettingsCard(title: "引擎与安全") {
                Label("内置开源 7-Zip 26.06 归档引擎", systemImage: "shippingbox.fill")
                Label("归档操作在独立沙盒 XPC 服务中运行", systemImage: "lock.shield.fill")
                Label("macOS 26/27 Liquid Glass，macOS 14–25 使用原生材质回退", systemImage: "sparkles")
            }

            Text("界面参考 Bandizip 公开截图的信息层级设计，不包含任何第三方素材。")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 2)
        }
    }

    // MARK: - Bindings

    private var extractionPolicyBinding: Binding<ExtractionDestinationPolicy> {
        preferenceBinding(\.defaultExtractionPolicy)
    }

    private var overwritePolicyBinding: Binding<ArchiveOverwritePolicy> {
        preferenceBinding(\.defaultOverwritePolicy)
    }

    private var filenameEncodingBinding: Binding<ArchiveFilenameEncoding> {
        preferenceBinding(\.defaultFilenameEncoding)
    }

    private var compressionFormatBinding: Binding<CompressionFormat> {
        preferenceBinding(\.defaultCompressionFormat)
    }

    private var compressionLevelBinding: Binding<CompressionLevel> {
        preferenceBinding(\.defaultCompressionLevel)
    }

    private var compressionVolumeBinding: Binding<CompressionVolumeChoice> {
        preferenceBinding(\.defaultVolume)
    }

    private func preferenceBinding<Value>(
        _ keyPath: ReferenceWritableKeyPath<AppPreferences, Value>
    ) -> Binding<Value> {
        Binding(
            get: { preferences[keyPath: keyPath] },
            set: { newValue in
                preferences[keyPath: keyPath] = newValue
                model.applyPreferences()
            }
        )
    }

    // MARK: - Helpers

    private var versionText: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "0.5"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            ?? "5"
        return "版本 \(short)（构建 \(build)）"
    }

    private func reloadAll() {
        reloadAccounts()
        refreshZIPHandler()
    }

    private func reloadAccounts() {
        accounts = PasswordStore.allArchiveAccounts()
        keychainMessage = accounts.isEmpty ? "" : "钥匙串中共有 \(accounts.count) 个归档密码"
    }

    private func refreshZIPHandler() {
        guard let zipType = UTType(filenameExtension: "zip"),
              let applicationURL = NSWorkspace.shared.urlForApplication(toOpen: zipType) else {
            currentZIPHandler = "无法读取系统关联"
            return
        }
        let name = applicationURL.deletingPathExtension().lastPathComponent
        currentZIPHandler = name == "NanZip" ? "NanZip" : name
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    var subtitle: String?
    let content: Content

    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider()

            VStack(alignment: .leading, spacing: 12) {
                content
            }
            .padding(16)
        }
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.separator.opacity(0.45), lineWidth: 1)
        }
    }
}

private struct SettingsToggleRow: View {
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(.switch)
    }
}

private struct SettingsPickerRow<Control: View>: View {
    let title: String
    var subtitle: String?
    let control: Control

    init(title: String, subtitle: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.subtitle = subtitle
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            control
        }
    }
}
