import Combine
import Foundation
import NanZipCore

final class AppPreferences: ObservableObject {
    static let shared = AppPreferences()

    private enum Key {
        static let prefix = "nanzip.preferences."

        static let quitWhenLastWindowClosed = prefix + "quitWhenLastWindowClosed"
        static let escClosesWindow = prefix + "escClosesWindow"
        static let confirmBeforeDelete = prefix + "confirmBeforeDelete"
        static let autoPreviewSelection = prefix + "autoPreviewSelection"

        static let defaultExtractionPolicy = prefix + "defaultExtractionPolicy"
        static let defaultOverwritePolicy = prefix + "defaultOverwritePolicy"
        static let defaultFilenameEncoding = prefix + "defaultFilenameEncoding"
        static let rememberExtractedPasswords = prefix + "rememberExtractedPasswords"
        static let revealAfterExtraction = prefix + "revealAfterExtraction"

        static let defaultCompressionFormat = prefix + "defaultCompressionFormat"
        static let defaultCompressionLevel = prefix + "defaultCompressionLevel"
        static let defaultVolume = prefix + "defaultVolume"
        static let autoTestAfterCompression = prefix + "autoTestAfterCompression"
        static let trashSourcesAfterCompression = prefix + "trashSourcesAfterCompression"

        static let showSidebar = prefix + "showSidebar"
        static let showPreviewPane = prefix + "showPreviewPane"
    }

    private let defaults: UserDefaults

    @Published var quitWhenLastWindowClosed: Bool {
        didSet { defaults.set(quitWhenLastWindowClosed, forKey: Key.quitWhenLastWindowClosed) }
    }
    @Published var escClosesWindow: Bool {
        didSet { defaults.set(escClosesWindow, forKey: Key.escClosesWindow) }
    }
    @Published var confirmBeforeDelete: Bool {
        didSet { defaults.set(confirmBeforeDelete, forKey: Key.confirmBeforeDelete) }
    }
    @Published var autoPreviewSelection: Bool {
        didSet { defaults.set(autoPreviewSelection, forKey: Key.autoPreviewSelection) }
    }

    @Published var defaultExtractionPolicy: ExtractionDestinationPolicy {
        didSet { defaults.set(defaultExtractionPolicy.rawValue, forKey: Key.defaultExtractionPolicy) }
    }
    @Published var defaultOverwritePolicy: ArchiveOverwritePolicy {
        didSet { defaults.set(defaultOverwritePolicy.rawValue, forKey: Key.defaultOverwritePolicy) }
    }
    @Published var defaultFilenameEncoding: ArchiveFilenameEncoding {
        didSet { defaults.set(defaultFilenameEncoding.rawValue, forKey: Key.defaultFilenameEncoding) }
    }
    @Published var rememberExtractedPasswords: Bool {
        didSet { defaults.set(rememberExtractedPasswords, forKey: Key.rememberExtractedPasswords) }
    }
    @Published var revealAfterExtraction: Bool {
        didSet { defaults.set(revealAfterExtraction, forKey: Key.revealAfterExtraction) }
    }

    @Published var defaultCompressionFormat: CompressionFormat {
        didSet { defaults.set(defaultCompressionFormat.rawValue, forKey: Key.defaultCompressionFormat) }
    }
    @Published var defaultCompressionLevel: CompressionLevel {
        didSet { defaults.set(defaultCompressionLevel.rawValue, forKey: Key.defaultCompressionLevel) }
    }
    @Published var defaultVolume: CompressionVolumeChoice {
        didSet { defaults.set(Int(defaultVolume.rawValue), forKey: Key.defaultVolume) }
    }
    @Published var autoTestAfterCompression: Bool {
        didSet { defaults.set(autoTestAfterCompression, forKey: Key.autoTestAfterCompression) }
    }
    @Published var trashSourcesAfterCompression: Bool {
        didSet { defaults.set(trashSourcesAfterCompression, forKey: Key.trashSourcesAfterCompression) }
    }

    @Published var showSidebar: Bool {
        didSet { defaults.set(showSidebar, forKey: Key.showSidebar) }
    }
    @Published var showPreviewPane: Bool {
        didSet { defaults.set(showPreviewPane, forKey: Key.showPreviewPane) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        quitWhenLastWindowClosed = defaults.object(forKey: Key.quitWhenLastWindowClosed) as? Bool ?? false
        escClosesWindow = defaults.object(forKey: Key.escClosesWindow) as? Bool ?? true
        confirmBeforeDelete = defaults.object(forKey: Key.confirmBeforeDelete) as? Bool ?? true
        autoPreviewSelection = defaults.object(forKey: Key.autoPreviewSelection) as? Bool ?? true

        defaultExtractionPolicy = defaults.string(forKey: Key.defaultExtractionPolicy)
            .flatMap(ExtractionDestinationPolicy.init(rawValue:)) ?? .smart
        defaultOverwritePolicy = defaults.string(forKey: Key.defaultOverwritePolicy)
            .flatMap(ArchiveOverwritePolicy.init(rawValue:)) ?? .keepBoth
        defaultFilenameEncoding = defaults.string(forKey: Key.defaultFilenameEncoding)
            .flatMap(ArchiveFilenameEncoding.init(rawValue:)) ?? .automatic
        rememberExtractedPasswords = defaults.object(forKey: Key.rememberExtractedPasswords) as? Bool ?? false
        revealAfterExtraction = defaults.object(forKey: Key.revealAfterExtraction) as? Bool ?? false

        defaultCompressionFormat = defaults.string(forKey: Key.defaultCompressionFormat)
            .flatMap(CompressionFormat.init(rawValue:)) ?? .zip
        defaultCompressionLevel = CompressionLevel(
            rawValue: defaults.object(forKey: Key.defaultCompressionLevel) as? Int ?? CompressionLevel.balanced.rawValue
        ) ?? .balanced
        defaultVolume = CompressionVolumeChoice(
            rawValue: Int64(defaults.object(forKey: Key.defaultVolume) as? Int ?? 0)
        ) ?? .none
        autoTestAfterCompression = defaults.object(forKey: Key.autoTestAfterCompression) as? Bool ?? true
        trashSourcesAfterCompression = defaults.object(forKey: Key.trashSourcesAfterCompression) as? Bool ?? false

        showSidebar = defaults.object(forKey: Key.showSidebar) as? Bool ?? true
        showPreviewPane = defaults.object(forKey: Key.showPreviewPane) as? Bool ?? true
    }

    func resetAll() {
        quitWhenLastWindowClosed = false
        escClosesWindow = true
        confirmBeforeDelete = true
        autoPreviewSelection = true

        defaultExtractionPolicy = .smart
        defaultOverwritePolicy = .keepBoth
        defaultFilenameEncoding = .automatic
        rememberExtractedPasswords = false
        revealAfterExtraction = false

        defaultCompressionFormat = .zip
        defaultCompressionLevel = .balanced
        defaultVolume = .none
        autoTestAfterCompression = true
        trashSourcesAfterCompression = false

        showSidebar = true
        showPreviewPane = true
    }
}
