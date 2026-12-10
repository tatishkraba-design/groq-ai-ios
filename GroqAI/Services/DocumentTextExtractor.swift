import Foundation
import PDFKit
import UniformTypeIdentifiers

struct ExtractedDocument {
    let fileName: String
    let text: String
    let truncated: Bool
}

enum DocumentError: LocalizedError {
    case unreadable
    case unsupported(String)
    case empty
    case tooLarge
    case locked
    case scannedPDF

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return L("Не удалось прочитать файл.", "Couldn't read the file.")
        case .unsupported(let ext):
            return L("Формат .\(ext) не поддерживается. Поддерживаются TXT, MD, CSV, JSON, код, RTF, PDF и DOCX.",
                     "The .\(ext) format isn't supported. Supported: TXT, MD, CSV, JSON, code, RTF, PDF and DOCX.")
        case .empty:
            return L("В файле не найден текст.", "No text found in the file.")
        case .tooLarge:
            return L("Файл слишком большой (максимум 30 МБ).", "The file is too large (max 30 MB).")
        case .locked:
            return L("PDF защищён паролем.", "The PDF is password-protected.")
        case .scannedPDF:
            return L("PDF не содержит текстового слоя (скан). Распознавание текста на изображениях не поддерживается.",
                     "The PDF has no text layer (scanned). Text recognition from images isn't supported.")
        }
    }
}

/// Локальное извлечение текста из документов. Содержимое отправляется в Groq только вместе с сообщением.
enum DocumentTextExtractor {
    static let maxCharacters = 100_000
    static let maxFileBytes = 30 * 1024 * 1024

    static var allowedTypes: [UTType] {
        var types: [UTType] = [.plainText, .text, .pdf, .commaSeparatedText, .json, .xml, .sourceCode, .rtf, .html, .yaml]
        if let docx = UTType("org.openxmlformats.wordprocessingml.document") { types.append(docx) }
        if let markdown = UTType(filenameExtension: "md") { types.append(markdown) }
        return types
    }

    static func extract(from url: URL) throws -> ExtractedDocument {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxFileBytes {
            throw DocumentError.tooLarge
        }
        let ext = url.pathExtension.lowercased()
        var text: String
        switch ext {
        case "pdf":
            text = try extractPDF(url)
        case "docx":
            text = try DocxReader.text(from: url)
        case "rtf":
            text = try extractRTF(url)
        case "doc", "pages", "odt", "xls", "xlsx", "ppt", "pptx", "zip":
            throw DocumentError.unsupported(ext)
        default:
            text = try extractPlainText(url)
        }
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard !text.trimmed.isEmpty else { throw DocumentError.empty }
        var truncated = false
        if text.count > maxCharacters {
            text = String(text.prefix(maxCharacters))
            truncated = true
        }
        return ExtractedDocument(fileName: url.lastPathComponent, text: text, truncated: truncated)
    }

    private static func extractPlainText(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        let hasUTF16BOM = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        if !hasUTF16BOM && data.prefix(4096).contains(0) {
            throw DocumentError.unsupported(url.pathExtension.isEmpty ? "bin" : url.pathExtension.lowercased())
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        if hasUTF16BOM, let text = String(data: data, encoding: .utf16) { return text }
        if let text = String(data: data, encoding: .windowsCP1251) { return text }
        if let text = String(data: data, encoding: .isoLatin1) { return text }
        throw DocumentError.unreadable
    }

    private static func extractRTF(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        let attributed = try NSAttributedString(data: data,
                                                options: [.documentType: NSAttributedString.DocumentType.rtf],
                                                documentAttributes: nil)
        return attributed.string
    }

    private static func extractPDF(_ url: URL) throws -> String {
        guard let document = PDFDocument(url: url) else { throw DocumentError.unreadable }
        if document.isLocked { throw DocumentError.locked }
        var output = ""
        var length = 0
        for index in 0..<document.pageCount {
            autoreleasepool {
                if let page = document.page(at: index), let pageText = page.string {
                    output += pageText + "\n\n"
                    length += pageText.utf16.count
                }
            }
            if length > maxCharacters { break }
        }
        if output.trimmed.isEmpty { throw DocumentError.scannedPDF }
        return output
    }
}

// MARK: - DOCX

/// Минимальный читатель DOCX: извлекает word/document.xml из ZIP-архива и собирает текст абзацев.
enum DocxReader {
    static func text(from url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        guard let xml = ZipReader.extractFile(named: "word/document.xml", from: data) else {
            throw DocumentError.unreadable
        }
        let handler = DocxXMLHandler()
        let parser = XMLParser(data: xml)
        parser.delegate = handler
        guard parser.parse() || !handler.output.isEmpty else { throw DocumentError.unreadable }
        return handler.output
    }
}

private final class DocxXMLHandler: NSObject, XMLParserDelegate {
    var output = ""
    private var insideText = false

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "w:t": insideText = true
        case "w:tab": output += "\t"
        case "w:br", "w:cr": output += "\n"
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "w:t": insideText = false
        case "w:p": output += "\n"
        case "w:tc": output += "\t"
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideText { output += string }
    }
}
