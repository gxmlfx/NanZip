import Foundation
import NanZipCore

enum ArchiveEntryExporter {
    static func export(
        archiveURL: URL,
        entryPath: String,
        name: String,
        selectedPaths: Set<String>,
        password: String?,
        filenameEncoding: ArchiveFilenameEncoding
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let work = FileManager.default.temporaryDirectory
                .appendingPathComponent("nanzip-drag-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

            let request = ArchiveXPCRequest(
                operation: .extract,
                archivePath: archiveURL.path,
                destinationPath: work.path,
                selectedPaths: selectedPaths,
                password: password,
                overwritePolicy: .overwrite,
                filenameEncoding: filenameEncoding
            )
            _ = try ArchiveOperationBridge.extract(request)

            let source = work.appendingPathComponent(entryPath)
            guard FileManager.default.fileExists(atPath: source.path) else {
                throw ArchiveError.fileSystem("无法从归档中导出拖拽项目。")
            }
            let exportDirectory = work.appendingPathComponent("Export", isDirectory: true)
            try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
            let destination = exportDirectory.appendingPathComponent(name)
            try FileManager.default.moveItem(at: source, to: destination)

            DispatchQueue.global().asyncAfter(deadline: .now() + 600) {
                try? FileManager.default.removeItem(at: work)
            }
            return destination
        }.value
    }
}
