import CoreGraphics
import Foundation
import XCTest
@testable import PassportPhoto

final class PrintPDFTests: XCTestCase {
    func testAirPrintSingleAndSheetRetainOriginalPhysicalScale() throws {
        let bitmap = try self.makeBitmap(width: 600, height: 600)
        bitmap.setFillColor(CGColor(gray: 0.4, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
        let photo = try XCTUnwrap(bitmap.makeImage())
        let paper = Paper.fourBySix
        for single in [true, false] {
            let layout = PrintLayout(paper: paper, width: 50.8, height: 50.8, single: single)
            XCTAssertEqual(layout.positions.count, single ? 1 : 2)
            for tile in layout.positions {
                XCTAssertEqual(tile.rect.width * 72 / 25.4, 144, accuracy: 0.001)
                XCTAssertEqual(tile.rect.height * 72 / 25.4, 144, accuracy: 0.001)
            }
            if single {
                let tile = try XCTUnwrap(layout.positions.first)
                XCTAssertEqual(tile.rect.midX, paper.width / 2, accuracy: 0.001)
                XCTAssertEqual(tile.rect.midY, paper.height / 2, accuracy: 0.001)
            }
            let page = try PrintPage(layout.pdf(photo: photo, ruler: true))
            let printerPaper = CGRect(x: 3, y: 5, width: 720, height: 540)
            let placement = page.placement(on: printerPaper)
            XCTAssertEqual(placement.width, 432, accuracy: 0.001)
            XCTAssertEqual(placement.height, 288, accuracy: 0.001)
            XCTAssertEqual(placement.midX, printerPaper.midX, accuracy: 0.001)
            XCTAssertEqual(placement.midY, printerPaper.midY, accuracy: 0.001)
        }
    }

    func testA4USPassportPDFRendersEveryPhotoUpright() throws {
        let standard = try XCTUnwrap(Standard.all.first { $0.id == "usPaper" })
        let layout = PrintLayout(paper: .a4, width: standard.width, height: standard.height)
        let columns = 5
        let rows = 3
        XCTAssertEqual(layout.positions.count, columns * rows)

        let source = try self.makeBitmap(width: standard.pixels.width, height: standard.pixels.height)
        let half = CGFloat(source.width) / 2
        let patches: [(CGRect, [UInt8])] = [
            (CGRect(x: 0, y: 0, width: half, height: half), [255, 0, 0]),
            (CGRect(x: half, y: 0, width: half, height: half), [0, 255, 0]),
            (CGRect(x: 0, y: half, width: half, height: half), [0, 0, 255]),
            (CGRect(x: half, y: half, width: half, height: half), [255, 255, 0]),
            (CGRect(x: half * 0.8, y: half * 0.8, width: half * 0.4, height: half * 0.4), [255, 0, 255])
        ]
        for (rect, rgb) in patches {
            let color = try XCTUnwrap(CGColor(colorSpace: Imaging.sRGB,
                                              components: rgb.map { CGFloat($0) / 255 } + [1]))
            source.setFillColor(color)
            source.fill(rect)
        }
        let photo = try XCTUnwrap(source.makeImage())
        let pdf = try layout.pdf(photo: photo, ruler: true)
        let provider = try XCTUnwrap(CGDataProvider(data: pdf.data as CFData))
        let document = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertEqual(document.numberOfPages, 1)
        let page = try XCTUnwrap(document.page(at: 1))
        let media = page.getBoxRect(.mediaBox)
        let pointsPerMM = 72.0 / 25.4
        XCTAssertEqual(media.width, 297 * pointsPerMM, accuracy: 0.01)
        XCTAssertEqual(media.height, 210 * pointsPerMM, accuracy: 0.01)

        let scale: CGFloat = 2
        let bitmap = try self.makeBitmap(width: Int(ceil(media.width * scale)), height: Int(ceil(media.height * scale)))
        bitmap.scaleBy(x: scale, y: scale)
        bitmap.drawPDFPage(page)
        let data = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        let rects = layout.positions.map { $0.rect.applying(CGAffineTransform(scaleX: pointsPerMM, y: pointsPerMM)) }
        let side: CGFloat = 144
        let pitch = side + 2 * pointsPerMM
        let startX = (media.width - (CGFloat(columns - 1) * pitch + side)) / 2
        let startY = (media.height - (CGFloat(rows - 1) * pitch + side)) / 2

        func checkPixel(_ point: CGPoint, rgb: [UInt8], cell: String) {
            let column = Int(point.x * scale)
            let row = bitmap.height - 1 - Int(point.y * scale)
            guard (0..<bitmap.width).contains(column), (0..<bitmap.height).contains(row) else {
                XCTFail("\(cell) sample at \(point) is outside the bitmap")
                return
            }
            let offset = row * bitmap.bytesPerRow + column * 4
            for (channel, expected) in rgb.enumerated() {
                XCTAssertEqual(Double(data[offset + channel]), Double(expected), accuracy: 12,
                               "\(cell) at \(point), channel \(channel)")
            }
        }

        for (index, rect) in rects.enumerated() {
            let cell = "photo \(index + 1)"
            XCTAssertFalse(layout.positions[index].rotated, cell)
            XCTAssertEqual(rect.width, side, accuracy: 0.01, cell)
            XCTAssertEqual(rect.height, side, accuracy: 0.01, cell)
            XCTAssertEqual(rect.minX, startX + CGFloat(index % columns) * pitch, accuracy: 0.01, cell)
            XCTAssertEqual(rect.minY, startY + CGFloat(index / columns) * pitch, accuracy: 0.01, cell)
            guard media.contains(rect) else {
                XCTFail("\(cell) extends outside the PDF page")
                continue
            }
            for other in rects.dropFirst(index + 1) {
                XCTAssertFalse(rect.intersects(other), "\(cell) overlaps \(other)")
            }
            let inset: CGFloat = 2
            let samples = [CGPoint(x: rect.minX + inset, y: rect.minY + inset),
                           CGPoint(x: rect.maxX - inset, y: rect.minY + inset),
                           CGPoint(x: rect.minX + inset, y: rect.maxY - inset),
                           CGPoint(x: rect.maxX - inset, y: rect.maxY - inset),
                           CGPoint(x: rect.midX, y: rect.midY)]
            for (point, patch) in zip(samples, patches) {
                checkPixel(point, rgb: patch.1, cell: cell)
            }
            if index % columns < columns - 1 {
                checkPixel(CGPoint(x: rect.maxX + pointsPerMM, y: rect.midY), rgb: [255, 255, 255], cell: cell)
            }
            if index / columns < rows - 1 {
                checkPixel(CGPoint(x: rect.midX, y: rect.maxY + pointsPerMM), rgb: [255, 255, 255], cell: cell)
            }
        }
    }

    private func makeBitmap(width: Int, height: Int) throws -> CGContext {
        try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                               bytesPerRow: 0, space: Imaging.sRGB,
                               bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
    }
}
