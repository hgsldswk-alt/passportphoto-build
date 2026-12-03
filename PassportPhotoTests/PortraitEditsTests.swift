import CoreImage
import Foundation
import UIKit
import XCTest
@testable import PassportPhoto

final class PortraitEditsTests: XCTestCase {
    func testRotationSwapsQuarterTurnDimensionsAndKeepsCropInsideSource() {
        let input = CGRect(x: 0, y: 0, width: 1200, height: 1600)
        for angle in [-180, -105, -15, 0, 11, 90, 105, 180] {
            let rotation = PhotoRotation(extent: input, angle: angle)
            let safe = rotation.safeArea
            let inverse = rotation.transform.inverted()
            for x in [safe.minX, safe.maxX] {
                for y in [safe.minY, safe.maxY] {
                    let original = CGPoint(x: x, y: y).applying(inverse)
                    XCTAssertTrue(input.insetBy(dx: -0.001, dy: -0.001).contains(original), "Angle \(angle): \(original)")
                }
            }
        }
        let quarter = PhotoRotation(extent: input, angle: 90)
        XCTAssertEqual(quarter.safeArea.size, CGSize(width: 1600, height: 1200))
        XCTAssertEqual(CGPoint(x: 0, y: 0).applying(quarter.transform), CGPoint(x: 0, y: 1200))
        XCTAssertEqual(PortraitEdits.normalizedAngle(450), 90)
    }

    func testBeautyChangesCheekPixelsAndPreservesOutsideFace() throws {
        let extent = CGRect(x: 0, y: 0, width: 260, height: 260)
        let face = CGRect(x: 50, y: 50, width: 160, height: 160)
        let source = try XCTUnwrap(CIFilter(name: "CICheckerboardGenerator", parameters: [
            kCIInputWidthKey: 3,
            "inputColor0": CIColor(red: 0.45, green: 0.29, blue: 0.20),
            "inputColor1": CIColor(red: 0.65, green: 0.39, blue: 0.29),
        ])?.outputImage).cropped(to: extent)
        let off = try SampleRaster(PortraitRendering.beautify(source, face: face, level: .off))
        let gentle = try SampleRaster(PortraitRendering.beautify(source, face: face, level: .soft))
        let smooth = try SampleRaster(PortraitRendering.beautify(source, face: face, level: .smooth))
        XCTAssertEqual(off.bytes, try SampleRaster(source).bytes)
        let center = CGPoint(x: face.minX + face.width * 0.24, y: face.minY + face.height * 0.36)
        let base = off.region(center, radius: 7, extent: extent).map(\.brightness)
        func change(_ image: SampleRaster) -> Double {
            zip(base, image.region(center, radius: 7, extent: extent)).reduce(0) { sum, pair in
                sum + abs(pair.0 - pair.1.brightness)
            }
        }
        XCTAssertGreaterThan(change(gentle), 0.02)
        XCTAssertGreaterThan(change(smooth), change(gentle))
        XCTAssertEqual(off.pixel(5, 5).brightness, smooth.pixel(5, 5).brightness, accuracy: 0.001)
    }

    func testEachOutfitChangesTorsoAndKeepsFaceAndOriginal() throws {
        let extent = CGRect(x: 0, y: 0, width: 320, height: 400)
        let source = CIImage(color: .white).cropped(to: extent)
        let head = HeadGeometry(centerX: 160, top: 370, chin: 190, eyeY: 265, width: 105)
        let original = try SampleRaster(source)
        let removed = try PortraitRendering.dress(source, head: head, outfit: .original, offset: 0)
        XCTAssertEqual(try SampleRaster(removed).bytes, original.bytes)
        let face = CGPoint(x: 160, y: 260)
        let torso = CGPoint(x: 92, y: 98)
        for outfit in [Outfit.navy, .charcoal] {
            let dressed = try SampleRaster(PortraitRendering.dress(source, head: head, outfit: outfit, offset: 0))
            XCTAssertEqual(dressed.at(face, extent: extent).brightness, 1, accuracy: 0.001)
            XCTAssertLessThan(dressed.at(torso, extent: extent).brightness, 0.8, outfit.rawValue)
        }
    }

    func testCustomOutfitPNGRemainsReusable() throws {
        let data = try XCTUnwrap(UIImage(named: "OutfitNavy")?.pngData())
        let prepared = try OutfitPNG.prepare(data)
        let sprite = try OutfitPNG.image(prepared)
        XCTAssertEqual(sprite.width, 1_536)
        XCTAssertEqual(sprite.height, 830)
        XCTAssertThrowsError(try OutfitPNG.prepare(Data("not a PNG".utf8)))
        let stock = Standard.custom(width: 30, height: 40, head: 64)
        var edits = PortraitEdits()
        edits.outfit = .custom
        edits.outfitPNG = prepared
        edits.restrict(to: stock)
        let encoded = try PropertyListEncoder().encode(edits)
        let decoded = try PropertyListDecoder().decode(PortraitEdits.self, from: encoded)
        XCTAssertEqual(decoded.outfit, .custom)
        XCTAssertEqual(decoded.outfitPNG, prepared)
    }

    func testEditsRespectOfficialPresetsAndLegacyProjectsDecode() throws {
        let passport = try XCTUnwrap(Standard.all.first { $0.id == "usPaper" })
        let original = try XCTUnwrap(Standard.all.first { $0.id == "usOriginal" })
        let resume = try XCTUnwrap(Standard.all.first { $0.id == "jpResume" })
        struct OldProject: Encodable {
            let id = UUID()
            let standard: Standard
            let backdrop: Backdrop = .original
            let crop: CGRect? = nil
            let data = Data([1, 2, 3])
        }
        let old = OldProject(standard: passport)
        let restored = try PropertyListDecoder().decode(RecentProject.self, from: PropertyListEncoder().encode(old))
        XCTAssertNil(restored.edits)
        XCTAssertEqual(restored.data, old.data)
        let edits = PortraitEdits(angle: 12, beauty: .soft, outfit: .navy, outfitOffset: 2)
        var allowed = edits
        allowed.restrict(to: resume)
        XCTAssertEqual(allowed, edits)
        allowed.restrict(to: passport)
        XCTAssertEqual(allowed, PortraitEdits(angle: 12))
        allowed.restrict(to: original)
        XCTAssertEqual(allowed, PortraitEdits())
    }
}
