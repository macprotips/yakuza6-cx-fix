import Foundation

enum GameArtwork {
    static func iconData(in folder: URL) -> Data? {
        let executable = folder.appendingPathComponent("Yakuza6.exe")
        guard let data = try? Data(contentsOf: executable, options: .mappedIfSafe) else { return nil }
        return PEIcon(data: data)?.png
    }
}

private struct PEIcon {
    let data: Data
    private let sectionTable: Int
    private let sectionCount: Int
    private let resourceRange: Range<Int>

    init?(data: Data) {
        guard data.readInteger(at: 0, bytes: 2) == 0x5a4d,
              let header = data.readInteger(at: 60, bytes: 4),
              data.readInteger(at: header, bytes: 4) == 0x00004550,
              let sectionCount = data.readInteger(at: header + 6, bytes: 2),
              let optionalSize = data.readInteger(at: header + 20, bytes: 2) else { return nil }
        let optional = header + 24
        let sectionTable = optional + optionalSize
        guard optionalSize >= 136, data.readInteger(at: optional, bytes: 2) == 0x20b,
              (1...96).contains(sectionCount), sectionTable + sectionCount * 40 <= data.count,
              let resourceRVA = data.readInteger(at: optional + 128, bytes: 4),
              let resourceSize = data.readInteger(at: optional + 132, bytes: 4),
              resourceSize >= 16,
              let resourceRange = Self.fileRange(data, sectionTable, sectionCount, resourceRVA, resourceSize)
        else { return nil }
        self.data = data
        self.sectionTable = sectionTable
        self.sectionCount = sectionCount
        self.resourceRange = resourceRange
    }

    var png: Data? {
        // Windows RT_ICON resources can contain PNGs. Yakuza 6 stores its 256 px icon this way.
        guard let iconTable = entries(at: resourceRange.lowerBound).first(where: { $0.id == 3 })?.table else { return nil }
        let signature = Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
        for icon in entries(at: iconTable) {
            guard let languages = icon.table else { continue }
            for entry in entries(at: languages) {
                guard entry.table == nil, resourceRange.upperBound - entry.offset >= 16,
                      let rva = data.readInteger(at: entry.offset, bytes: 4),
                      let length = data.readInteger(at: entry.offset + 4, bytes: 4),
                      (24...1_048_576).contains(length),
                      let bytes = Self.fileRange(data, sectionTable, sectionCount, rva, length),
                      data[bytes.lowerBound..<(bytes.lowerBound + 8)].elementsEqual(signature) else { continue }
                return data.subdata(in: bytes)
            }
        }
        return nil
    }

    private struct Entry {
        let id: Int
        let offset: Int
        let isTable: Bool
        var table: Int? { isTable ? offset : nil }
    }

    private func entries(at start: Int) -> [Entry] {
        guard resourceRange.contains(start), resourceRange.upperBound - start >= 16,
              let names = data.readInteger(at: start + 12, bytes: 2),
              let ids = data.readInteger(at: start + 14, bytes: 2),
              names + ids <= min(256, (resourceRange.upperBound - start - 16) / 8)
        else { return [] }
        return (0..<(names + ids)).compactMap { index in
            let entry = start + 16 + index * 8
            guard let id = data.readInteger(at: entry, bytes: 4),
                  let target = data.readInteger(at: entry + 4, bytes: 4) else { return nil }
            let offset = resourceRange.lowerBound + (target & 0x7fff_ffff)
            guard resourceRange.contains(offset) else { return nil }
            return Entry(id: id, offset: offset, isTable: target & 0x8000_0000 != 0)
        }
    }

    private static func fileRange(_ data: Data, _ table: Int, _ count: Int, _ rva: Int, _ length: Int) -> Range<Int>? {
        for index in 0..<count {
            let section = table + index * 40
            guard let address = data.readInteger(at: section + 12, bytes: 4),
                  let size = data.readInteger(at: section + 16, bytes: 4),
                  let raw = data.readInteger(at: section + 20, bytes: 4),
                  rva >= address else { continue }
            let offset = rva - address
            let start = raw + offset
            guard offset <= size, length <= size - offset, start <= data.count,
                  length <= data.count - start else { continue }
            return start..<(start + length)
        }
        return nil
    }
}

private extension Data {
    func readInteger(at offset: Int, bytes: Int) -> Int? {
        guard offset >= 0, bytes <= count, offset <= count - bytes else { return nil }
        return (0..<bytes).reduce(0) { $0 | (Int(self[offset + $1]) << ($1 * 8)) }
    }
}
