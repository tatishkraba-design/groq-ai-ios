import Foundation

struct StorageStats {
    let database: Int64
    let attachments: Int64
    let cache: Int64
    let chats: Int
    let messages: Int
}

/// Управление локальным хранилищем: размеры, очистка временных файлов, «осиротевшие» вложения.
enum StorageService {
    static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey],
                                             options: [], errorHandler: nil) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
        }
        return total
    }

    static var cachesDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
    }

    static func temporaryFilesSize() -> Int64 {
        directorySize(FileManager.default.temporaryDirectory) + directorySize(cachesDirectory)
    }

    /// Удаляет временные файлы (экспорт, кэш системы и список моделей). История не затрагивается.
    static func clearTemporaryFiles() {
        let fm = FileManager.default
        for dir in [fm.temporaryDirectory, cachesDirectory] {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
    }

    /// Удаляет файлы изображений, на которые больше не ссылается ни одно сообщение.
    @discardableResult
    static func removeOrphanAttachments(referenced: Set<String>) -> Int {
        let orphans = AttachmentStore.allFileNames().filter { !referenced.contains($0) }
        AttachmentStore.delete(fileNames: orphans)
        return orphans.count
    }

    static func stats(repository: ChatRepository) -> StorageStats {
        let counts = (try? repository.counts()) ?? (chats: 0, messages: 0)
        return StorageStats(database: repository.databaseSize,
                            attachments: directorySize(AttachmentStore.directory),
                            cache: temporaryFilesSize(),
                            chats: counts.chats,
                            messages: counts.messages)
    }
}
