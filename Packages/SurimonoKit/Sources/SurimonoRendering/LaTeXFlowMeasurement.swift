import Foundation
import SurimonoFormats

// Input from Resources/latex-flow.js. Keys and optional fields are the Swift/JS contract.
// Dimensions and positions use the capture view's top-down CSS pixels.
extension LaTeXFlowLayout {
    struct Item: Decodable {
        var slice: Slice?
        var gap: CGFloat = 0
        var notes: [String] = []
        var fil: CGFloat?
        var filOrder: Int?
        var columnTopAdjustment: CGFloat?
        var repeatHead: Slice?
        var repeatFoot: Slice?
        var tableBreakDepth: CGFloat?
        var tablePreShrink: CGFloat?
        /// The natural space after the last row, discarded at a column break.
        var tablePostSkip: CGFloat?
        var placement: String?
        var floatKind: String?
        var wide: Bool = false
        var forced: String?
        /// The number of the page after this break, when the document sets it there: 1 where numbering starts again
        /// (\frontmatter, \mainmatter, \pagenumbering), or the value of \setcounter{page}.
        var folio: Int?
        /// The page this break inserts to reach a recto is empty, whatever the page style: CTeX's and book.cls's
        /// `\@endpart` with openright. Other inserted pages come from `\cleardoublepage`.
        var emptyBlank: Bool?
        var paragraph: Int?
        var heading: Bool?
        var opensChapter: Bool?
        var keepBefore: Bool?
        var brokenAfter: Bool?
        var discardable: Bool?
        var leadingBeforeHere: CGFloat?
        var leadingAfterHere: CGFloat?
        var leadingAfterHeading: CGFloat?
        var bottomDepth: CGFloat?
        var stretchBefore: CGFloat?
        var shrinkBefore: CGFloat?
        var topInset: CGFloat?
        var topSkip: CGFloat?
        var extraAfter: CGFloat?
        var corrections: [Correction]?
        var followingHeight: CGFloat?
        var followingNotes: [String]?
    }

    struct Correction: Decodable {
        var position: CGFloat
        var extra: CGFloat
        var shrink: CGFloat = 0
        var stretch: CGFloat = 0
    }

    struct Segment: Decodable {
        var columns: Int
        var gap: CGFloat
        var rule: CGFloat
        var balance: Bool
        var pageNotes: Bool
        var titleNoteWidth: CGFloat?
        var items: [Item]
    }

    struct PageFolio: Decodable {
        let strip: Int
        let position: CGFloat
        let value: Int
    }

    struct Probe: Decodable {
        let index: Int
        let strip: Int
        let position: CGFloat
    }

    struct FloatFractions: Decodable {
        var top, bottom, text, page: CGFloat
    }

    struct GlueComponents: Decodable {
        var note: CGFloat = 0
        var textFloat: CGFloat = 0
        var float: CGFloat = 0
        var inText: CGFloat = 0
        var valid: Bool { [note, textFloat, float, inText].allSatisfy { $0.isFinite && $0 >= 0 } }
    }

    struct Measurement: Decodable {
        var mathProof: Bool?
        var allowsSingleLineFragments: Bool?
        var comparesColumnBreakBadness: Bool?
        var glueShrink: GlueComponents?
        var glueStretch: GlueComponents?
        var columnNotice: Slice?
        var singleColumnNotice: Bool?
        var columnNoticeLast: Bool?
        var reviewBanner: String?
        var reviewCorner: String?
        var floatFractions: FloatFractions?
        var firstNotice: Slice?
        var firstPageExtension: CGFloat?
        var review: LaTeXResolvedStyle.Review?
        var reviewLines: [[CGFloat]]?
        var probes: [Probe]?
        /// Each \setcounter{page} in the text, where it stands: the page holding it shows `value`.
        var pageFolios: [PageFolio]?
        var segments: [Segment]
        var notes: [String: Slice]
        var noteSkip: CGFloat
        var noteStrutDepth: CGFloat?
        var noteRuleWidth: CGFloat?
        var noteRuleThickness: CGFloat?
        var textFloatSep: CGFloat
        var floatSep: CGFloat
        var inTextSep: CGFloat
    }
}
