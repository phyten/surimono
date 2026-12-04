import Foundation

/// Resolves a source selection to an unambiguous path such as $.a.b[2].c. No pretty-printing or reordering is involved.
public enum JSONSourcePaths {
    public enum Mode {
        case document
        /// JSON Lines and logs with complete JSON records. Skip other lines, rather than guessing at JSON substrings.
        case records
        /// Logs can contain literal numbers or words such as "null" unrelated to structured records.
        case structuredRecords
    }

    public static func path(in source: String, selection: NSRange, mode: Mode = .document) -> String? {
        let text = source as NSString
        guard selection.length > 0, selection.location >= 0,
            selection.location <= text.length - selection.length
        else { return nil }
        let origin: Int
        let value: String
        switch mode {
        case .document:
            guard text.length <= 1_000_000 else { return nil }
            origin = 0
            value = source
        case .records, .structuredRecords:
            // A record is separated by LF, optionally preceded by CR. Unicode line separators can be
            // legitimate characters inside a JSON string and must not create new records.
            let bound = 1_000_000
            let startLimit = max(0, selection.location - bound)
            let preceding = text.range(
                of: "\n", options: [.literal, .backwards],
                range: NSRange(location: startLimit, length: selection.location - startLimit))
            guard preceding.location != NSNotFound || startLimit == 0 else { return nil }
            let start = preceding.location == NSNotFound ? 0 : preceding.location + 1
            let endLimit = start + min(text.length - start, bound + 2)
            guard selection.location < endLimit else { return nil }
            let following = text.range(
                of: "\n", options: [.literal],
                range: NSRange(location: selection.location, length: endLimit - selection.location))
            guard following.location != NSNotFound || endLimit == text.length else { return nil }
            var end = following.location == NSNotFound ? text.length : following.location
            if end > start, text.character(at: end - 1) == 13 { end -= 1 }
            guard selection.location + selection.length <= end, end - start <= bound else { return nil }
            origin = start
            value = text.substring(with: NSRange(location: start, length: end - start))
        }

        if case .structuredRecords = mode {
            guard let first = value.utf16.first(where: { $0 != 32 && $0 != 9 && $0 != 13 }),
                first == 123 || first == 91
            else { return nil }
        }
        let start = selection.location - origin
        var reader = Reader(units: Array(value.utf16), wanted: start..<(start + selection.length))
        // The cursor sees exact source positions. Foundation validates the full grammar, including number
        // spelling and escapes, before a path is returned. The cursor also rejects duplicate object keys.
        guard reader.read(),
            (try? JSONSerialization.jsonObject(with: Data(value.utf8), options: .fragmentsAllowed)) != nil
        else { return nil }
        return reader.match
    }

    private struct Reader {
        let units: [UInt16]
        let wanted: Range<Int>
        var offset = 0
        var match: String?
        var parents: [Component] = []
        enum Component {
            case key(String)
            case index(Int)
        }

        mutating func read() -> Bool {
            guard value(depth: 0) else { return false }
            skipSpace()
            return offset == units.count && match != nil
        }

        var peek: UInt16? { units.indices.contains(offset) ? units[offset] : nil }

        mutating func consume(_ unit: UInt16) -> Bool {
            guard peek == unit else { return false }
            offset += 1
            return true
        }

        mutating func skipSpace() {
            while let unit = peek, unit == 32 || unit == 9 || unit == 10 || unit == 13 { offset += 1 }
        }

        mutating func mark(_ range: Range<Int>) {
            guard wanted.lowerBound >= range.lowerBound, wanted.upperBound <= range.upperBound else { return }
            // Construct the printable path for the one match, not for every value in the record.
            var path = "$"
            for component in parents {
                switch component {
                case .key(let name):
                    guard let suffix = Self.keyPath(name) else { return }
                    path += suffix
                case .index(let index):
                    path += "[" + String(index) + "]"
                }
            }
            match = path
        }

        mutating func quoted() -> Range<Int>? {
            let start = offset
            guard consume(34) else { return nil }
            while let unit = peek {
                offset += 1
                if unit == 34 { return start..<offset }
                if unit == 92 {
                    guard peek != nil else { return nil }
                    offset += 1
                }
            }
            return nil
        }

        mutating func value(depth: Int) -> Bool {
            guard depth < 64 else { return false }
            skipSpace()
            guard let initial = peek else { return false }
            switch initial {
            case 123: return object(depth: depth + 1)
            case 91: return array(depth: depth + 1)
            case 34:
                guard let range = quoted() else { return false }
                mark(range)
                return true
            case 45, 48...57, 102, 110, 116:
                // Only a minus, digit, true, false or null can start a non-string primitive.
                let start = offset
                while let unit = peek, ![9, 10, 13, 32, 44, 93, 125].contains(unit) { offset += 1 }
                guard offset > start else { return false }
                mark(start..<offset)
                return true
            default: return false
            }
        }

        mutating func object(depth: Int) -> Bool {
            offset += 1
            skipSpace()
            if consume(125) { return true }
            var keys = Set<[UInt16]>()
            while let range = quoted() {
                let spelling = String(decoding: units[range], as: UTF16.self)
                guard let key = try? JSONDecoder().decode(String.self, from: Data(spelling.utf8)),
                    keys.insert(Array(key.utf16)).inserted
                else { return false }
                parents.append(.key(key))
                mark(range)
                skipSpace()
                guard consume(58), value(depth: depth) else { return false }
                parents.removeLast()
                skipSpace()
                if consume(125) { return true }
                guard consume(44) else { return false }
                skipSpace()
            }
            return false
        }

        mutating func array(depth: Int) -> Bool {
            offset += 1
            skipSpace()
            if consume(93) { return true }
            var index = 0
            repeat {
                parents.append(.index(index))
                guard value(depth: depth) else { return false }
                parents.removeLast()
                skipSpace()
                if consume(93) { return true }
                index += 1
            } while consume(44)
            return false
        }

        static func keyPath(_ key: String) -> String? {
            let scalars = key.utf8
            func letter(_ b: UInt8) -> Bool { (65...90).contains(b) || (97...122).contains(b) || b == 95 }
            if let first = scalars.first, letter(first),
                scalars.dropFirst().allSatisfy({ letter($0) || (48...57).contains($0) })
            {
                return "." + key
            }
            guard
                let encoded = try? JSONSerialization.data(
                    withJSONObject: key, options: [.fragmentsAllowed, .withoutEscapingSlashes])
            else { return nil }
            return "[" + String(decoding: encoded, as: UTF8.self) + "]"
        }
    }
}
