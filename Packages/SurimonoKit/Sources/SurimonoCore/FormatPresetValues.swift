/// A format preset stores only its deviations from the underlying application defaults.
public struct FormatPresetValues: Codable, Equatable, Sendable {
    public var opening: [String: String] = [:]
    public var reading = FormatReadingChoices()
    public var org: OrgReadingDefaults?
    public var sourceNumbers: CodeBlockOptions.LineNumbers?
    public var htmlCleanup: String?

    public init() {}
}

/// A document keeps the chosen values even when the preset is renamed or removed from the library.
public struct AppliedFormatPreset: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let values: FormatPresetValues

    public init(id: String, name: String, values: FormatPresetValues) {
        self.id = id
        self.name = name
        self.values = values
    }
}
