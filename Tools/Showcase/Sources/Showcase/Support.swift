import CryptoKit
import Foundation

struct ShowcaseError: Error, CustomStringConvertible {
    let description: String
    let code: Int32
    init(_ description: String, code: Int32 = 2) {
        self.description = description
        self.code = code
    }
}

var fm: FileManager { .default }

func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func encoded<T: Encodable>(_ value: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(value) + Data([10])
}

func read<T: Decodable>(_ type: T.Type, _ file: URL) throws -> T {
    try JSONDecoder().decode(type, from: Data(contentsOf: file))
}

func write(_ data: Data, _ url: URL) throws {
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
}

/// Runs a tool and returns its trimmed standard output; a non-zero exit is an error.
@discardableResult
func shell(_ executable: String, _ args: [String], in directory: URL? = nil) throws -> String {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = args
    process.currentDirectoryURL = directory
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw ShowcaseError("\(executable) \(args.first ?? "") failed (\(process.terminationStatus))")
    }
    return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

/// A folder or file name made only of ASCII letters, digits, `.`, `_` and `-`.
func safeName(_ value: String) -> String {
    let mapped = value.unicodeScalars.map { scalar -> Character in
        let ok =
            (48...57).contains(scalar.value) || (65...90).contains(scalar.value) || (97...122).contains(scalar.value)
            || scalar == "." || scalar == "_" || scalar == "-"
        return ok ? Character(scalar) : "_"
    }
    let name = String(mapped)
    return name.isEmpty || name.allSatisfy({ $0 == "." }) ? "_" + name : name
}

func timestamp(_ date: Date = Date()) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.string(from: date)
}

func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }
