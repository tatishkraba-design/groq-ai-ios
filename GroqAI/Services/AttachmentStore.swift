import Foundation
import ImageIO
import UIKit

/// Локальные файлы вложений (изображения). Хранятся в Application Support, исключены из резервных копий.
enum AttachmentStore {
    static var directory: URL {
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        var dir = base.appendingPathComponent("Attachments", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
        }
        return dir
    }

    static func url(for fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    static func delete(fileNames: [String]) {
        for name in fileNames where !name.isEmpty {
            try? FileManager.default.removeItem(at: url(for: name))
        }
    }

    static func deleteAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    static func allFileNames() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    }
}

struct ProcessedImage {
    let fileName: String
    let bytes: Int
}

enum ImageProcessingError: LocalizedError {
    case unreadable
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .unreadable: return L("Не удалось прочитать изображение.", "Couldn't read the image.")
        case .tooLarge: return L("Изображение слишком большое даже после сжатия.", "The image is too large even after compression.")
        }
    }
}

/// Уменьшение и сжатие изображений перед отправкой (Groq ограничивает размер base64-изображения).
enum ImageAttachmentProcessor {
    static let maxDimension: CGFloat = 1280
    static let maxBytes = 2_800_000

    static func process(data: Data) throws -> ProcessedImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw ImageProcessingError.unreadable }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageProcessingError.unreadable
        }
        let image = UIImage(cgImage: cgImage)
        var quality: CGFloat = 0.8
        var jpeg = image.jpegData(compressionQuality: quality)
        while let current = jpeg, current.count > maxBytes, quality > 0.3 {
            quality -= 0.15
            jpeg = image.jpegData(compressionQuality: quality)
        }
        guard let output = jpeg else { throw ImageProcessingError.unreadable }
        guard output.count <= maxBytes else { throw ImageProcessingError.tooLarge }
        let name = UUID().uuidString + ".jpg"
        try output.write(to: AttachmentStore.url(for: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return ProcessedImage(fileName: name, bytes: output.count)
    }

    /// Миниатюра без декодирования полного изображения в память.
    static func thumbnail(at url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
