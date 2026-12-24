import Foundation

/// Read-only lookup table for large, rarely-changing string dictionaries such as the OUI vendor
/// registry. Data is kept as a memory-mapped binary blob (see `Scripts/make_oui_db.py`) and
/// searched with a binary search, so tens of thousands of entries cost no heap objects and only
/// the touched pages become resident. Malformed or truncated files are rejected by `init?(data:)`.
struct CompactStringMap: Sendable {
    private struct Layout {
        let count: Int
        let keyBlobOffset: Int
        let keyBlobLength: Int
        let valueBlobOffset: Int
    }

    private let data: Data
    let count: Int
    private let keyBlobOffset: Int
    private let keyBlobLength: Int
    private let valueBlobOffset: Int

    private static let magic: UInt32 = 0x314D5352 // "RSM1" stored little-endian
    private static let headerSize = 12
    private static let recordSize = 8

    init?(data: Data) {
        guard let layout = Self.validate(data) else { return nil }
        self.data = data
        self.count = layout.count
        self.keyBlobOffset = layout.keyBlobOffset
        self.keyBlobLength = layout.keyBlobLength
        self.valueBlobOffset = layout.valueBlobOffset
    }

    private static func validate(_ data: Data) -> Layout? {
        guard data.count >= headerSize else { return nil }
        return data.withUnsafeBytes { raw -> Layout? in
            guard raw.count == data.count, readUInt32(raw, at: 0) == magic else { return nil }
            let count = Int(readUInt32(raw, at: 4))
            guard count > 0, count <= (raw.count - headerSize) / recordSize else { return nil }
            let recordsEnd = 8 + count * recordSize
            guard recordsEnd + 4 <= raw.count else { return nil }
            let keyBlobLength = Int(readUInt32(raw, at: recordsEnd))
            let keyBlobOffset = recordsEnd + 4
            guard keyBlobLength > 0, keyBlobLength <= raw.count - keyBlobOffset else { return nil }
            let valueBlobOffset = keyBlobOffset + keyBlobLength
            guard valueBlobOffset < raw.count else { return nil }
            // Both blobs use NUL-terminated strings, so their final byte must be a terminator.
            guard raw[keyBlobOffset + keyBlobLength - 1] == 0, raw[raw.count - 1] == 0 else { return nil }
            for index in 0..<count {
                let record = 8 + index * recordSize
                let keyOffset = Int(readUInt32(raw, at: record))
                let valueOffset = Int(readUInt32(raw, at: record + 4))
                guard keyOffset < keyBlobLength,
                      valueOffset < raw.count - valueBlobOffset else { return nil }
            }
            return Layout(
                count: count,
                keyBlobOffset: keyBlobOffset,
                keyBlobLength: keyBlobLength,
                valueBlobOffset: valueBlobOffset
            )
        }
    }

    /// Looks up an exact, case-sensitive UTF-8 key. Returns `nil` when absent.
    func value(forKey key: String) -> String? {
        guard !key.isEmpty else { return nil }
        let needle = Array(key.utf8)
        let count = self.count
        let keyBlobOffset = self.keyBlobOffset
        let keyBlobLength = self.keyBlobLength
        let valueBlobOffset = self.valueBlobOffset
        return data.withUnsafeBytes { raw -> String? in
            var low = 0
            var high = count - 1
            while low <= high {
                let mid = low + (high - low) / 2
                let record = 8 + mid * Self.recordSize
                let keyStart = keyBlobOffset + Int(Self.readUInt32(raw, at: record))
                let valueStart = valueBlobOffset + Int(Self.readUInt32(raw, at: record + 4))
                guard keyStart >= keyBlobOffset, keyStart < keyBlobOffset + keyBlobLength,
                      valueStart >= valueBlobOffset, valueStart < raw.count else { return nil }

                let comparison = Self.compare(
                    raw,
                    keyStart: keyStart,
                    limit: keyBlobOffset + keyBlobLength,
                    needle: needle
                )
                if comparison == 0 {
                    var end = valueStart
                    while end < raw.count, raw[end] != 0 { end += 1 }
                    return String(decoding: raw[valueStart..<end], as: UTF8.self)
                } else if comparison < 0 {
                    low = mid + 1
                } else {
                    high = mid - 1
                }
            }
            return nil
        }
    }

    /// Compares the NUL-terminated key at `keyStart` with `needle`: -1 (key < needle), 0, or 1.
    private static func compare(
        _ raw: UnsafeRawBufferPointer,
        keyStart: Int,
        limit: Int,
        needle: [UInt8]
    ) -> Int {
        var index = 0
        while true {
            let position = keyStart + index
            guard position < limit else { return -1 }
            let byte = raw[position]
            if byte == 0 {
                return index == needle.count ? 0 : -1
            }
            guard index < needle.count else { return 1 }
            if byte != needle[index] {
                return byte < needle[index] ? -1 : 1
            }
            index += 1
        }
    }

    private static func readUInt32(_ raw: UnsafeRawBufferPointer, at offset: Int) -> UInt32 {
        let value = raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        return UInt32(littleEndian: value)
    }
}
