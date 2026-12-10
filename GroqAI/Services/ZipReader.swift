import Compression
import Foundation

/// Минимальный ZIP-читатель (методы Stored и Deflate) на системном фреймворке Compression.
/// Используется только для DOCX.
enum ZipReader {
    private static let endOfCentralDirectorySignature: UInt32 = 0x0605_4B50
    private static let centralDirectorySignature: UInt32 = 0x0201_4B50
    private static let localHeaderSignature: UInt32 = 0x0403_4B50
    private static let maxUncompressedSize = 100 * 1024 * 1024

    static func extractFile(named target: String, from data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count > 22 else { return nil }

        // Поиск записи End Of Central Directory с конца файла.
        var eocd = -1
        var index = bytes.count - 22
        let lowerBound = max(0, bytes.count - 22 - 65_535)
        while index >= lowerBound {
            if readUInt32(bytes, index) == endOfCentralDirectorySignature {
                eocd = index
                break
            }
            index -= 1
        }
        guard eocd >= 0 else { return nil }

        let entryCount = Int(readUInt16(bytes, eocd + 10))
        var offset = Int(readUInt32(bytes, eocd + 16))

        for _ in 0..<entryCount {
            guard offset + 46 <= bytes.count, readUInt32(bytes, offset) == centralDirectorySignature else { return nil }
            let method = readUInt16(bytes, offset + 10)
            let compressedSize = Int(readUInt32(bytes, offset + 20))
            let uncompressedSize = Int(readUInt32(bytes, offset + 24))
            let nameLength = Int(readUInt16(bytes, offset + 28))
            let extraLength = Int(readUInt16(bytes, offset + 30))
            let commentLength = Int(readUInt16(bytes, offset + 32))
            let localOffset = Int(readUInt32(bytes, offset + 42))
            guard offset + 46 + nameLength <= bytes.count else { return nil }
            let name = String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)

            if name == target {
                guard localOffset + 30 <= bytes.count, readUInt32(bytes, localOffset) == localHeaderSignature else { return nil }
                let localNameLength = Int(readUInt16(bytes, localOffset + 26))
                let localExtraLength = Int(readUInt16(bytes, localOffset + 28))
                let start = localOffset + 30 + localNameLength + localExtraLength
                guard compressedSize >= 0, start + compressedSize <= bytes.count else { return nil }
                let compressed = Array(bytes[start..<(start + compressedSize)])
                switch method {
                case 0: return Data(compressed)
                case 8: return inflate(compressed, expectedSize: uncompressedSize)
                default: return nil
                }
            }
            offset += 46 + nameLength + extraLength + commentLength
        }
        return nil
    }

    private static func inflate(_ input: [UInt8], expectedSize: Int) -> Data? {
        guard expectedSize > 0, expectedSize <= maxUncompressedSize, !input.isEmpty else { return nil }
        var output = [UInt8](repeating: 0, count: expectedSize)
        // COMPRESSION_ZLIB в Apple — это «сырой» DEFLATE, как в ZIP.
        let written = output.withUnsafeMutableBufferPointer { outBuffer -> Int in
            input.withUnsafeBufferPointer { inBuffer -> Int in
                guard let outBase = outBuffer.baseAddress, let inBase = inBuffer.baseAddress else { return 0 }
                return compression_decode_buffer(outBase, expectedSize, inBase, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Data(output.prefix(written))
    }

    private static func readUInt16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        guard offset + 2 <= bytes.count else { return 0 }
        return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    private static func readUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset + 4 <= bytes.count else { return 0 }
        return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
    }
}
