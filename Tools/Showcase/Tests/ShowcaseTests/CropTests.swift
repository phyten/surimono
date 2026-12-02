import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import Showcase

/// The second page has an asymmetric mark inside a rotated, offset CropBox.
private func markedPDF(_ url: URL, red: Bool) throws {
    var media = CGRect(x: 0, y: 0, width: 200, height: 120)
    let data = NSMutableData()
    let consumer = try #require(CGDataConsumer(data: data))
    let ctx = try #require(CGContext(consumer: consumer, mediaBox: &media, nil))
    ctx.beginPDFPage(nil)
    ctx.endPDFPage()
    ctx.beginPDFPage(nil)
    ctx.setFillColor(red: red ? 1 : 0, green: 0, blue: red ? 0 : 1, alpha: 1)
    ctx.fill(CGRect(x: 38, y: 45, width: 8, height: 10))
    ctx.endPDFPage()
    ctx.closePDF()
    let doc = try #require(PDFDocument(data: data as Data))
    let page = try #require(doc.page(at: 1))
    page.setBounds(CGRect(x: 20, y: 30, width: 100, height: 70), for: .cropBox)
    page.rotation = 90
    try #require(doc.write(to: url))
}

@Test("回転した2頁目を表示左上から切り出し、前後の色を同じ倍率で左右に並べる")
func cropComparison() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    let before = folder.appendingPathComponent("before.pdf")
    let after = folder.appendingPathComponent("after.pdf")
    try markedPDF(before, red: true)
    try markedPDF(after, red: false)
    // Displayed mark: x=15…25, y=18…26. Clip its top and left edges.
    let args = ["crop", "--before", before.path, "--after", after.path, "--page", "2", "--rect", "20,21,12,10"]
    let png = folder.appendingPathComponent("comparison.png")
    #expect(try CLI.execute(args + ["--scale", "2", "--out", png.path]) == 0)
    let image = try Imaging.load(png)
    var red: [Int] = []
    var blue: [Int] = []
    for i in 0..<(image.width * image.height) where image.bytes[4 * i + 1] < 10 {
        if image.bytes[4 * i] > 240 { red.append(i) }
        if image.bytes[4 * i + 2] > 240 { blue.append(i) }
    }
    #expect(red.count == 100)
    #expect(blue.count == 100)
    let left = try #require(red.first)
    let right = try #require(blue.first)
    #expect(left / image.width == right / image.width)
    #expect(left % image.width < right % image.width)
    #expect(red.map { $0 - left } == blue.map { $0 - right })
    let second = folder.appendingPathComponent("dpi.png")
    #expect(try CLI.execute(args + ["--dpi", "144", "--out", second.path]) == 0)
    #expect(try Imaging.load(second) == image)
}

@Test("不正な頁・矩形・倍率と入力を指す出力先を拒み、原本を保つ")
func cropErrors() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    let pdf = folder.appendingPathComponent("input.pdf")
    try markedPDF(pdf, red: true)
    let original = try Data(contentsOf: pdf)
    let alias = folder.appendingPathComponent("alias.png")
    try fm.createSymbolicLink(at: alias, withDestinationURL: pdf)
    let out = folder.appendingPathComponent("unused.png")
    let base = ["crop", "--before", pdf.path, "--after", pdf.path]
    for (page, rect, scale, output) in [
        ("0", "0,0,10,10", "1", out), ("3", "0,0,10,10", "1", out), ("1", "195,0,10,10", "1", out),
        ("1", "0,0,-1,10", "1", out), ("1", "0,0,10,10", "inf", out), ("1", "0,0,10,10", "1e300", out),
        ("1", "0,0,10,10", "1", pdf), ("1", "0,0,10,10", "1", alias),
    ] {
        #expect(throws: (any Error).self) {
            try CLI.execute(base + ["--page", page, "--rect", rect, "--scale", scale, "--out", output.path])
        }
    }
    #expect(!fm.fileExists(atPath: out.path))
    #expect(try Data(contentsOf: pdf) == original)
}
