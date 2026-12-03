import CoreGraphics
import Foundation

public enum BlockBreakChoice: String, Codable, Sendable { case split, keep }

/// A graphic and the area it occupies on one logical paper page.
public struct RenderedDiagram: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case diagram, image, illustration, table, code }
    public var blockID: String?
    /// A hit region may identify a printed table even when that region contains only part of its ink.
    public var canExportGraphic = true
    public var canSetBlockBreak = false
    public var canSetTableHeader = false
    public var inheritedTableHeader = true
    public var tableHeaderOverride: Bool?
    public var blockRule: BlockBreakChoice?
    public let kind: Kind
    public var number: Int
    public var pageIndex: Int
    public var rect: CGRect
    public let formulaSource: String?
    public let svg: String
    /// A tall diagram can have several page rectangles, but every one exports the whole diagram.
    public let pointSize: CGSize

    public init(
        number: Int, pageIndex: Int, rect: CGRect, svg: String, pointSize: CGSize? = nil, formulaSource: String? = nil
    ) {
        self.kind = .diagram
        self.formulaSource = formulaSource
        self.number = number
        self.pageIndex = pageIndex
        self.rect = rect
        self.svg = svg
        self.pointSize = pointSize ?? rect.size
    }

    /// Images, author-supplied SVGs and tables export from the already rendered paper.
    public init(
        number: Int, pageIndex: Int, rect: CGRect, kind: Kind, blockID: String? = nil,
        blockRule: BlockBreakChoice? = nil, canSetBlockBreak: Bool? = nil, canSetTableHeader: Bool = false,
        inheritedTableHeader: Bool = true, tableHeaderOverride: Bool? = nil
    ) {
        self.canSetBlockBreak = canSetBlockBreak ?? (blockID != nil)
        self.canSetTableHeader = canSetTableHeader
        self.inheritedTableHeader = inheritedTableHeader
        self.tableHeaderOverride = tableHeaderOverride
        self.blockID = blockID
        self.blockRule = blockRule
        self.kind = kind
        self.number = number
        self.pageIndex = pageIndex
        self.rect = rect
        self.pointSize = rect.size
        self.svg = ""
        self.formulaSource = nil
    }

    public static func hitTest(_ point: CGPoint, pageIndex: Int, in diagrams: [Self]) -> Self? {
        diagrams.lazy.filter { $0.pageIndex == pageIndex && $0.rect.contains(point) }
            .min { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
    }

    public func suggestedName(documentName: String) -> String {
        let filename = (documentName as NSString).lastPathComponent
        let stem = (filename as NSString).deletingPathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(stem.isEmpty ? "Surimono" : stem)-\(formulaSource == nil ? kind.rawValue : "formula")-\(number)"
    }
}
