import Foundation

extension LaTeXFlowLayout {
    /// This wire shape is consumed by latex-flow-html.js. Stretch bookkeeping stays in Swift.
    struct Piece: Encodable {
        var slice: Slice
        var x: CGFloat
        var y: CGFloat
        var scale: CGFloat
        var end: CGFloat { y + slice.height * scale }
        var plusBefore: CGFloat = 0
        var fill = Fill()
        private enum CodingKeys: String, CodingKey { case slice, x, y, scale }
    }
}
