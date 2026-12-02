import CoreText
import Foundation

func compareCrop(_ opts: [String: String]) throws {
    let usage = "crop --before A.pdf --after B.pdf --page N --rect x,y,w,h (--scale S | --dpi D) --out new.png"
    guard Set(opts.keys).isSubset(of: ["before", "after", "page", "rect", "scale", "dpi", "out"]),
        let before = opts["before"], !before.isEmpty, let after = opts["after"], !after.isEmpty,
        let out = opts["out"], !out.isEmpty
    else { throw ShowcaseError(usage) }
    guard let page = Int(opts["page"] ?? ""), page > 0 else { throw ShowcaseError("Pass a 1-based --page") }
    let parts = (opts["rect"] ?? "").split(separator: ",", omittingEmptySubsequences: false)
    let numbers = parts.compactMap { Double($0) }
    guard parts.count == 4, numbers.count == 4, numbers.allSatisfy(\.isFinite),
        numbers[0] >= 0, numbers[1] >= 0, numbers[2] > 0, numbers[3] > 0
    else { throw ShowcaseError("Pass --rect x,y,width,height in points from the displayed top left") }
    let rect = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    guard (opts["scale"] == nil) != (opts["dpi"] == nil),
        let resolution = Double(opts["scale"] ?? opts["dpi"] ?? ""), resolution.isFinite, resolution > 0
    else { throw ShowcaseError("Pass one positive --scale or --dpi (72 dpi = 1×)") }
    let scale = opts["scale"] == nil ? resolution / 72 : resolution
    guard scale > 0, (scale * 72).isFinite else { throw ShowcaseError("Unsupported resolution") }
    let output = URL(fileURLWithPath: out)
    guard output.pathExtension.lowercased() == "png", !fm.fileExists(atPath: output.path) else {
        throw ShowcaseError("--out must be a new .png file")
    }
    let pages = try [before, after].map { path in
        let input = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard try input.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ShowcaseError("Expected a local PDF file at \(path)")
        }
        let drawing = try ReadingPDF(input).drawingPage(page - 1)
        guard drawing.bounds.contains(rect) else {
            throw ShowcaseError("--rect is outside page \(page) of \(URL(fileURLWithPath: path).lastPathComponent)")
        }
        return drawing
    }
    let pixels = CGSize(width: ceil(rect.width * scale), height: ceil(rect.height * scale))
    let labels = ["修正前", "修正後"].map { caption($0, size: 18) }
    let summary = caption(
        String(
            format: "Page \(page)   ·   %g×  (%g dpi)   ·   (%g, %g)  %g × %g pt",
            scale, scale * 72, rect.minX, rect.minY, rect.width, rect.height), size: 14)
    let margin = 16.0
    let column = max(pixels.width, ceil(CTLineGetTypographicBounds(summary, nil, nil, nil) / 2), 64)
    let width = 2 * column + 3 * margin
    let height = pixels.height + 80
    guard pixels.width >= 1, pixels.height >= 1, width * height <= 40_000_000 else {
        throw ShowcaseError("Unsupported bitmap size; choose a smaller crop or resolution")
    }
    let image = try Imaging.draw(Int(width), Int(height)) { ctx in
        ctx.setFillColor(gray: 0.95, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (i, drawing) in pages.enumerated() {
            let x = margin + Double(i) * (column + margin)
            ctx.textPosition = CGPoint(x: x, y: height - 28)
            CTLineDraw(labels[i], ctx)
            ctx.saveGState()
            ctx.translateBy(x: x, y: 36 + pixels.height)
            ctx.scaleBy(x: scale, y: scale)
            let clip = CGRect(x: 0, y: -rect.height, width: rect.width, height: rect.height)
            ctx.clip(to: clip)
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(clip)
            ctx.translateBy(x: -rect.minX, y: rect.minY - drawing.bounds.height)
            drawing.draw(in: ctx)
            ctx.restoreGState()
        }
        ctx.textPosition = CGPoint(x: margin, y: 12)
        CTLineDraw(summary, ctx)
    }
    try Imaging.save(image, output, options: .withoutOverwriting)
}

private func caption(_ text: String, size: CGFloat) -> CTLine {
    let font = CTFontCreateWithName("HiraginoSans-W5" as CFString, size, nil)
    return CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
}
