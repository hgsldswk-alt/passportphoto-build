import CoreImage
import ImageIO
import XCTest
@testable import PassportPhoto

final class DomainTests: XCTestCase {
    func testAllStandardDimensionsAt300DPI() {
        let expected: [String: [Int]] = [
            "usPaper": [600, 600], "usOriginal": [600, 600], "usVisa": [600, 600],
            "jpPassport": [413, 531], "jpMyna": [413, 531], "jpORR": [413, 531],
            "cnPassport": [390, 567], "cnVisa": [390, 567], "schengen": [413, 531], "jpResume": [354, 472]
        ]
        XCTAssertEqual(Set(Standard.all.map(\.id)), Set(expected.keys))
        for rule in Standard.all {
            XCTAssertEqual([rule.pixels.width, rule.pixels.height], expected[rule.id])
            XCTAssertFalse(rule.sources.isEmpty)
        }
        XCTAssertEqual(Paper.fourBySix.pixels, PixelSize(width: 1800, height: 1200))
        XCTAssertEqual(Paper.l.pixels, PixelSize(width: 1500, height: 1051))
        for paper in Paper.allCases where paper != .l {
            XCTAssertFalse(PrintLayout(paper: paper, width: 35, height: 45).positions.isEmpty, paper.rawValue)
            XCTAssertFalse(PrintLayout(paper: paper, width: 50.8, height: 50.8).positions.isEmpty, paper.rawValue)
        }
        XCTAssertGreaterThanOrEqual(PrintLayout(paper: .a4, width: 35, height: 45).positions.count,
                                    PrintLayout(paper: .fourBySix, width: 35, height: 45).positions.count)
    }

    func testHeadAndEyeFraming() throws {
        let extent = CGRect(x: 0, y: 0, width: 2000, height: 2400)
        let head = HeadGeometry(centerX: 940, top: 1550, chin: 950, eyeY: 1325, width: 450)
        let visa = try XCTUnwrap(Standard.all.first { $0.id == "usVisa" })
        let crop = Framing.initial(extent: extent, standard: visa, head: head)
        let headRange = try XCTUnwrap(visa.head)
        let eyeRange = try XCTUnwrap(visa.eyeFromBottom)
        XCTAssertEqual(Double(head.height / crop.height), headRange.midpoint, accuracy: 0.002)
        XCTAssertEqual(Framing.eyeFraction(head, crop: crop), eyeRange.midpoint, accuracy: 0.002)
        XCTAssertEqual(crop.midX, head.centerX, accuracy: 0.001)
        XCTAssertTrue(extent.contains(crop))
        let jp = try XCTUnwrap(Standard.all.first { $0.id == "jpPassport" })
        let jpCrop = Framing.initial(extent: extent, standard: jp, head: head)
        XCTAssertEqual((jpCrop.maxY - head.top) / jpCrop.height * jp.height, 4, accuracy: 0.001)
        XCTAssertEqual(jpCrop.width / jpCrop.height, 35.0 / 45.0, accuracy: 0.001)
    }

    func testPrintLayoutsKeepOriginalDimensionsAndTrimSpace() throws {
        let layout = PrintLayout(paper: .fourBySix, width: 50.8, height: 50.8)
        XCTAssertEqual(layout.positions.count, 2)
        let sorted = layout.positions.map(\.rect).sorted { $0.minX < $1.minX }
        let left = try XCTUnwrap(sorted.first)
        let right = try XCTUnwrap(sorted.last)
        XCTAssertEqual(left.width, 50.8, accuracy: 0.0001)
        XCTAssertEqual(left.height, 50.8, accuracy: 0.0001)
        XCTAssertEqual(right.minX - left.maxX, 2, accuracy: 0.0001)
        XCTAssertEqual(left.minX, 152.4 - right.maxX, accuracy: 0.0001)
        XCTAssertEqual(left.minY, 101.6 - left.maxY, accuracy: 0.0001)
        for (paper, w, h, count) in [(Paper.l, 35.0, 45.0, 4), (.l, 33, 48, 5),
                                      (.fourBySix, 35, 45, 8), (.fourBySix, 33, 48, 6), (.l, 30, 40, 6)] {
            let result = PrintLayout(paper: paper, width: w, height: h)
            XCTAssertEqual(result.positions.count, count)
            for item in result.positions {
                XCTAssertGreaterThanOrEqual(item.rect.minX, 2.9999)
                XCTAssertGreaterThanOrEqual(item.rect.minY, 2.9999)
                XCTAssertLessThanOrEqual(item.rect.maxX, paper.width - 2.9999)
                XCTAssertLessThanOrEqual(item.rect.maxY, paper.height - 2.9999)
            }
        }
        XCTAssertTrue(PrintLayout(paper: .l, width: 150, height: 150).positions.isEmpty)
        let fill = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 600, height: 600))
        let pdf = try layout.pdf(photo: Imaging.render(fill), ruler: true)
        let provider = try XCTUnwrap(CGDataProvider(data: pdf.data as CFData))
        let document = try XCTUnwrap(CGPDFDocument(provider))
        let page = try XCTUnwrap(document.page(at: 1))
        XCTAssertEqual(page.getBoxRect(.mediaBox).width, 432, accuracy: 0.01)
        XCTAssertEqual(page.getBoxRect(.mediaBox).height, 288, accuracy: 0.01)
    }

    func testFixedPixelCompressionAndDPI() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "SeedPortrait", withExtension: "jpg"))
        let source = try PhotoInput(data: Data(contentsOf: url))
        let pixels = PixelSize(width: 600, height: 600)
        let photo = try JPEG.renderCrop(source.image, crop: source.image.extent, pixels: pixels)
        let budget = 30
        let bytes = try JPEG.fit(photo, limitKB: budget)
        XCTAssertLessThanOrEqual(bytes.count, budget * 1_000)
        let jpeg = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
        let metadata = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(jpeg, 0, nil) as? [CFString: Any])
        XCTAssertEqual(metadata[kCGImagePropertyPixelWidth] as? Int, 600)
        XCTAssertEqual(metadata[kCGImagePropertyPixelHeight] as? Int, 600)
        XCTAssertEqual(metadata[kCGImagePropertyDPIWidth] as? Int, 300)
        XCTAssertEqual(metadata[kCGImagePropertyDPIHeight] as? Int, 300)
        XCTAssertNil(metadata[kCGImagePropertyGPSDictionary])
        XCTAssertThrowsError(try JPEG.fit(photo, limitKB: 0))
        XCTAssertThrowsError(try JPEG.fit(photo, limitKB: 1))
    }

    func testOriginalRenewalDataAndEligibility() throws {
        let standard = try XCTUnwrap(Standard.all.first { $0.id == "usOriginal" })
        let url = try XCTUnwrap(Bundle.main.url(forResource: "SeedPortrait", withExtension: "jpg"))
        let data = try Data(contentsOf: url)
        let input = try PhotoInput(data: data)
        XCTAssertEqual(data, input.data)
        XCTAssertEqual(input.isSuitableOriginal(for: standard), (54_000...10_000_000).contains(data.count))
        XCTAssertEqual(standard.backgrounds, [.original])
    }

    func testCodeRoundTripAndWhitelist() throws {
        let token = "PPHOTO1:50.8,48,65,blue"
        let rule = try PhotoRule(token)
        XCTAssertEqual(rule.width, 50.8)
        XCTAssertEqual(rule.height, 48)
        XCTAssertEqual(rule.head, 65)
        XCTAssertEqual(rule.color, .blue)
        XCTAssertEqual(try PhotoRule(rule.token), rule)
        XCTAssertLessThanOrEqual(rule.token.utf8.count, 64)
        for invalid in ["PPHOTO2:33,48,65,white", "PPHOTO1:3,48,65,gray", "PPHOTO1:33,151,65,gray",
                        "PPHOTO1:33,48,91,gray", "PPHOTO1:33,48,65,lime", "PPHOTO1:33,48,65,gray,more",
                        "PPHOTO1:33,48,65,gray\n", "PPHOTO1:3e1,48,65,gray",
                        "PPHOTO1:33,48,65," + String(repeating: "r", count: 80)] {
            XCTAssertThrowsError(try PhotoRule(invalid), invalid)
        }
    }

    func testExportMilestoneTriggersOnlyOnce() throws {
        var progress = ExportProgress()
        let first = UUID()
        progress.recordSuccess(project: first, version: "1.0")
        for _ in 2...9 { progress.recordSuccess(project: UUID(), version: "1.0") }
        progress.recordSuccess(project: first, version: "1.0")
        XCTAssertEqual(progress.count, 9)
        XCTAssertFalse(progress.pendingMilestone)
        let tenth = UUID()
        progress.recordSuccess(project: tenth, version: "1.0")
        progress.recordSuccess(project: tenth, version: "1.0")
        XCTAssertTrue(progress.pendingMilestone)
        XCTAssertEqual(progress.count, 10)
        let data = try JSONEncoder().encode(progress)
        progress = try JSONDecoder().decode(ExportProgress.self, from: data)
        XCTAssertTrue(progress.pendingMilestone)
        progress.consumeMilestone()
        for _ in 11...21 { progress.recordSuccess(project: UUID(), version: "1.0") }
        XCTAssertFalse(progress.pendingMilestone)
    }

    func testReviewFirstSuccessfulExportAndOncePerVersion() throws {
        var progress = ExportProgress()
        XCTAssertFalse(progress.takeReview(version: "1.0", idle: true))
        progress.recordSuccess(project: UUID(), version: "1.0")
        XCTAssertFalse(progress.takeReview(version: "1.0", idle: false))
        XCTAssertTrue(progress.takeReview(version: "1.0", idle: true))
        let data = try JSONEncoder().encode(progress)
        progress = try JSONDecoder().decode(ExportProgress.self, from: data)
        XCTAssertFalse(progress.takeReview(version: "1.0", idle: true))
        XCTAssertFalse(progress.takeReview(version: "1.1", idle: true))
        progress.recordSuccess(project: UUID(), version: "1.1")
        XCTAssertTrue(progress.takeReview(version: "1.1", idle: true))
    }
}
