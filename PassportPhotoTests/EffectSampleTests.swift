import CoreImage
import UIKit
import Vision
import XCTest
@testable import PassportPhoto

final class EffectSampleTests: XCTestCase {
    func testM1() throws { try self.check("M1", ext: "jpg") }
    func testM2() throws { try self.check("M2", ext: "jpg") }
    func testM3() throws { try self.check("M3", ext: "jpg") }
    func testM4() throws { try self.check("M4", ext: "jpg") }
    func testM5() throws { try self.check("M5", ext: "jpg") }
    func testM6() throws { try self.check("M6", ext: "jpg") }
    func testP1() throws { try self.check("P1", ext: "png") }
    func testP2() throws { try self.check("P2", ext: "png") }
    func testP3() throws { try self.check("P3", ext: "png") }
    func testP4() throws { try self.check("P4", ext: "png") }
    func testP5() throws { try self.check("P5", ext: "png") }
    func testP6() throws { try self.check("P6", ext: "png") }

    func testMatteAndDecontaminationAgainstCReference() throws {
        let size = CGRect(x: 0, y: 0, width: 1, height: 1)
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        func solid(_ r: Float, _ g: Float, _ b: Float) -> CIImage {
            let rgba: [Float] = [r, g, b, 1]
            let bytes = rgba.withUnsafeBufferPointer { Data(buffer: $0) }
            return CIImage(bitmapData: bytes, bytesPerRow: 16, size: size.size, format: .RGBAf, colorSpace: nil)
        }
        let original: Float = 0.45
        let background: Float = 0.7
        let fill: Float = 0.15
        for mask: Float in [0, 0.29999, 0.3, 0.300001, 0.322, 0.33, 0.41, 0.575, 0.78, 0.84, 0.85, 1] {
            let output = try BackgroundRemoval.apply(image: solid(original, original, original),
                                                      background: solid(background, background, background),
                                                      mask: solid(mask, mask, mask), fill: solid(fill, fill, fill))
            var rgba = [Float](repeating: 0, count: 4)
            rgba.withUnsafeMutableBytes { raw in
                guard let address = raw.baseAddress else { return }
                context.render(output, toBitmap: address, rowBytes: 16, bounds: size, format: .RGBAf, colorSpace: nil)
            }
            let alpha = min(1, max(0, (mask - 0.3) / 0.55))
            let foreground = alpha > 0.05 && alpha < 0.98
                ? min(1, max(0, (original - (1 - alpha) * background) / alpha)) : original
            for channel in rgba.prefix(3) {
                XCTAssertTrue(channel.isFinite)
                XCTAssertEqual(channel, fill * (1 - alpha) + foreground * alpha, accuracy: 0.0006)
            }
            XCTAssertEqual(rgba[3], 1, accuracy: 0.0001)
        }
    }

    private func check(_ name: String, ext: String) throws {
        try autoreleasepool {
            let bundle = Bundle(for: Self.self)
            let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: ext, subdirectory: "EffectSamples"))
            let input = try PhotoInput(data: Data(contentsOf: url))
            let mask = try BackgroundRemoval.personMask(for: input.image)
            XCTAssertEqual(mask.extent, input.image.extent)
            let edge = try self.hairCrop(input.image, mask: mask)
            let original = try Imaging.thumbnail(input.image, longest: 720)
            let originalDetail = try Imaging.render(input.image, rect: edge)
            for color in [Backdrop.white, .blue, .red] {
                let output = try BackgroundRemoval.replace(image: input.image, mask: mask, with: color)
                XCTAssertEqual(output.extent, input.image.extent)
                let result = try Imaging.thumbnail(output, longest: 720)
                let resultDetail = try Imaging.render(output, rect: edge)
                let png = self.board(original: original, result: result, originalDetail: originalDetail,
                                         resultDetail: resultDetail, title: name + " · " + color.rawValue)
                let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
                attachment.name = "effect-" + name + "-" + color.rawValue
                attachment.lifetime = .keepAlways
                self.add(attachment)
            }
        }
    }

    private func hairCrop(_ image: CIImage, mask: CIImage) throws -> CGRect {
        let bounds = image.extent
        let faces = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(ciImage: image).perform([faces])
        let face = faces.results?.max {
            $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
        }.map { candidate in
            VNImageRectForNormalizedRect(candidate.boundingBox, Int(bounds.width), Int(bounds.height))
        }
        let sample = try SampleRaster(mask)
        let side = min(256, bounds.width, bounds.height)
        let top = face.flatMap { sample.headTop(in: $0, extent: bounds) }
            ?? face.map { $0.maxY + $0.height * 0.22 } ?? bounds.height * 0.79
        let x = face.map { $0.midX - $0.width * 0.32 } ?? bounds.width * 0.42
        return Framing.rect(extent: bounds, center: CGPoint(x: x, y: top - side * 0.15),
                            height: side, ratio: 1).integral
    }

    private func board(original: CGImage, result: CGImage, originalDetail: CGImage, resultDetail: CGImage,
                       title: String) -> Data {
        let width = CGFloat(original.width)
        let height = CGFloat(original.height)
        let detail = CGSize(width: originalDetail.width, height: originalDetail.height)
        let column = max(width, detail.width)
        let padding: CGFloat = 16
        let titleHeight: CGFloat = 52
        let footerHeight: CGFloat = 38
        let board = CGSize(width: 2 * column + 3 * padding, height: titleHeight + height + footerHeight + detail.height + padding)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: board, format: format).pngData { context in
            context.cgContext.setFillColor(UIColor.white.cgColor)
            context.cgContext.fill(CGRect(origin: .zero, size: board))
            let labels: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 16),
                                                          .foregroundColor: UIColor.darkGray]
            let second = column + 2 * padding
            ((title + "   ·   Original | Result") as NSString).draw(at: CGPoint(x: padding, y: 18), withAttributes: labels)
            UIImage(cgImage: original).draw(in: CGRect(x: padding, y: titleHeight, width: width, height: height))
            UIImage(cgImage: result).draw(in: CGRect(x: second, y: titleHeight, width: width, height: height))
            ("Hair edge · 100% · Original" as NSString).draw(
                at: CGPoint(x: padding, y: titleHeight + height + 10), withAttributes: labels)
            ("Hair edge · 100% · Result" as NSString).draw(
                at: CGPoint(x: second, y: titleHeight + height + 10), withAttributes: labels)
            UIImage(cgImage: originalDetail).draw(in: CGRect(origin: CGPoint(x: padding, y: titleHeight + height + footerHeight),
                                                             size: detail))
            UIImage(cgImage: resultDetail).draw(in: CGRect(origin: CGPoint(x: second, y: titleHeight + height + footerHeight),
                                                           size: detail))
        }
    }
}
