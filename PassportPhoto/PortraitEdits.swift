import CoreImage
import ImageIO
import UniformTypeIdentifiers
import UIKit

enum Beauty: String, Codable, CaseIterable, Identifiable {
    case off, soft, smooth

    var id: String { self.rawValue }
    var label: String { L.t("beauty." + self.rawValue) }
}

enum Outfit: String, Codable, CaseIterable, Identifiable {
    case original, navy, charcoal, custom

    var id: String { self.rawValue }
    var label: String { L.t("outfit." + self.rawValue) }
    var asset: String? {
        switch self {
        case .original, .custom: nil
        case .navy: "OutfitNavy"
        case .charcoal: "OutfitCharcoal"
        }
    }

    var collarY: CGFloat {
        switch self {
        case .navy: 0.733
        case .charcoal: 0.636
        case .original, .custom: 0.65
        }
    }
}

enum OutfitPNG {
    static let byteLimit = 8_000_000

    static func image(_ data: Data) throws -> CGImage {
        guard data.count <= Self.byteLimit,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source), type as String == UTType.png.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (128...2_048).contains(width), (128...2_048).contains(height),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PhotoIssue.outfitPNG }
        switch image.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast: break
        default: throw PhotoIssue.outfitPNG
        }
        return image
    }

    static func prepare(_ data: Data) throws -> Data {
        let sprite = try Self.image(data)
        let side = 64
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        let drew = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(sprite, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        let alpha = stride(from: 3, to: rgba.count, by: 4).map { rgba[$0] }
        guard drew, alpha.contains(where: { $0 < 12 }), alpha.contains(where: { $0 > 230 }),
              let clean = UIImage(cgImage: sprite).pngData(), clean.count <= Self.byteLimit else {
            throw PhotoIssue.outfitPNG
        }
        return clean
    }
}

struct PortraitEdits: Codable, Equatable {
    var angle = 0
    var beauty: Beauty = .off
    var outfit: Outfit = .original
    var outfitOffset = 0
    var outfitPNG: Data? = nil

    static func normalizedAngle(_ angle: Int) -> Int {
        let remainder = angle % 360
        if remainder > 180 { return remainder - 360 }
        if remainder <= -180 { return remainder + 360 }
        return remainder
    }

    var quarterAngle: Int { Int((Double(self.angle) / 90).rounded()) * 90 }
    var fineAngle: Int { self.angle - self.quarterAngle }

    mutating func restrict(to standard: Standard) {
        self.angle = standard.preservesFile ? 0 : Self.normalizedAngle(self.angle)
        if !standard.allowsPortraitStyling {
            self.beauty = .off
            self.outfit = .original
        }
        if self.outfit == .custom && self.outfitPNG == nil { self.outfit = .original }
        if self.outfit != .custom { self.outfitPNG = nil }
        self.outfitOffset = self.outfit == .original ? 0 : min(5, max(-5, self.outfitOffset))
    }
}

struct PhotoRotation {
    let transform: CGAffineTransform
    let extent: CGRect
    let safeArea: CGRect

    init(extent: CGRect, angle: Int) {
        let radians = -CGFloat(PortraitEdits.normalizedAngle(angle)) * .pi / 180
        let c = cos(radians)
        let s = sin(radians)
        let rotation = CGAffineTransform(a: abs(c) < 1e-10 ? 0 : c, b: abs(s) < 1e-10 ? 0 : s,
                                         c: abs(s) < 1e-10 ? 0 : -s, d: abs(c) < 1e-10 ? 0 : c,
                                         tx: 0, ty: 0)
        let bounds = extent.applying(rotation).integral
        let transform = rotation.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
        self.transform = transform
        self.extent = CGRect(origin: .zero, size: bounds.size)
        let turnsSideways = abs(c) < abs(s)
        let w = turnsSideways ? extent.height : extent.width
        let h = turnsSideways ? extent.width : extent.height
        let parallel = max(abs(c), abs(s))
        let cross = min(abs(c), abs(s))
        let scale = min(w / (w * parallel + h * cross), h / (h * parallel + w * cross))
        let center = CGPoint(x: extent.midX, y: extent.midY).applying(transform)
        self.safeArea = CGRect(x: center.x - w * scale / 2, y: center.y - h * scale / 2,
                               width: w * scale, height: h * scale)
    }

    func apply(to image: CIImage) -> CIImage {
        let oriented = image.transformed(by: self.transform)
        guard oriented.extent != self.extent else { return oriented }
        return oriented.composited(over: CIImage(color: .white).cropped(to: self.extent)).cropped(to: self.extent)
    }
}

enum PortraitRendering {
    static func beautify(_ image: CIImage, face: CGRect, level: Beauty) -> CIImage {
        guard level != .off else { return image }
        let extent = image.extent
        let faceScale = max(1, face.width / 300)
        let smoothed = image.clampedToExtent().applyingGaussianBlur(sigma: min(6, faceScale * 1.7))
            .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: level == .soft ? 0.012 : 0.022])
            .cropped(to: extent)
        let weight: CGFloat = level == .soft ? 0.38 : 0.65
        let sites: [(CGFloat, CGFloat, CGFloat)] = [(0.24, 0.36, 0.19), (0.76, 0.36, 0.19), (0.50, 0.81, 0.19)]
        let mask = sites.reduce(CIImage(color: .black).cropped(to: extent)) { combined, site in
            let radius = min(face.width, face.height) * site.2
            let patch = CIFilter(name: "CIRadialGradient", parameters: [
                kCIInputCenterKey: CIVector(x: face.minX + face.width * site.0, y: face.minY + face.height * site.1),
                "inputRadius0": radius * 0.22,
                "inputRadius1": radius,
                "inputColor0": CIColor(red: weight, green: weight, blue: weight),
                "inputColor1": CIColor.black
            ])?.outputImage?.cropped(to: extent) ?? combined
            return patch.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: combined])
        }
        return smoothed.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: mask
        ]).cropped(to: extent)
    }

    static func dress(_ image: CIImage, head: HeadGeometry, outfit: Outfit, offset: Int,
                      customPNG: Data? = nil) throws -> CIImage {
        guard outfit != .original else { return image }
        let sprite: CGImage
        if outfit == .custom, let customPNG {
            sprite = try OutfitPNG.image(customPNG)
        } else {
            guard let name = outfit.asset, let builtIn = UIImage(named: name)?.cgImage else { throw PhotoIssue.render }
            sprite = builtIn
        }
        let garment = CIImage(cgImage: sprite)
        let width = head.width * 3.35
        let height = head.width * 0.34 / (1 - outfit.collarY)
        let collar = head.chin - head.width * (0.34 + CGFloat(offset) * 0.035)
        let layer = garment.transformed(by: CGAffineTransform(scaleX: width / garment.extent.width,
                                                              y: height / garment.extent.height))
            .transformed(by: CGAffineTransform(translationX: head.centerX - width / 2, y: collar - outfit.collarY * height))
        let extent = image.extent
        let belowChin = CGRect(x: extent.minX, y: extent.minY, width: extent.width,
                               height: max(0, min(extent.maxY, head.chin) - extent.minY))
        return layer.cropped(to: belowChin).composited(over: image).cropped(to: extent)
    }
}
