import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum Imaging {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    static let context = CIContext(options: [.cacheIntermediates: false])

    static func render(_ image: CIImage, rect: CGRect? = nil) throws -> CGImage {
        guard let rendered = Self.context.createCGImage(image, from: rect ?? image.extent, format: .RGBA8,
                                                        colorSpace: Self.sRGB) else { throw PhotoIssue.render }
        return rendered
    }

    static func thumbnail(_ image: CIImage, longest: CGFloat) throws -> CGImage {
        let extent = image.extent
        let scale = min(1, longest / max(extent.width, extent.height))
        return try Self.render(image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)))
    }
}

struct PhotoInput {
    let data: Data
    let type: UTType
    let image: CIImage

    init(data: Data) throws {
        guard data.count <= 80_000_000 else { throw PhotoIssue.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String), type.conforms(to: .image),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { throw PhotoIssue.unreadable }
        guard Double(width) * Double(height) <= 64_000_000 else { throw PhotoIssue.tooLarge }
        guard let oriented = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            throw PhotoIssue.unreadable
        }
        let normalized = oriented.transformed(by: CGAffineTransform(translationX: -oriented.extent.minX,
                                                                     y: -oriented.extent.minY))
        self.type = type
        self.data = data
        self.image = normalized.composited(over: CIImage(color: .white).cropped(to: normalized.extent))
            .cropped(to: normalized.extent)
    }

    var size: PixelSize { .init(width: Int(self.image.extent.width), height: Int(self.image.extent.height)) }

    func isSuitableOriginal(for standard: Standard) -> Bool {
        let accepted = standard.formats?.contains(self.type.identifier) == true
        return accepted && self.data.count >= (standard.minKB ?? 0) * 1_000
            && self.data.count <= (standard.maxKB ?? 80_000) * 1_000
    }
}

struct Check: Identifiable {
    let id: String
    let icon: String
    let passed: Bool
    let detail: String?
}

struct PhotoAnalysis {
    let head: HeadGeometry?
    let faceBounds: CGRect?
    let reliableTop: Bool
    let faceCount: Int
    let mask: CIImage?
    let roll: Double?
    let yaw: Double?
    let light: Bool
    let clearEyes: Bool
    let luma: SampleRaster

    static func analyze(_ input: PhotoInput, calibratedSeed: Bool = false) throws -> Self {
        try Self.analyze(input.image, calibratedSeed: calibratedSeed)
    }

    static func analyze(_ image: CIImage, calibratedSeed: Bool = false) throws -> Self {
        let request = VNDetectFaceLandmarksRequest()
        try VNImageRequestHandler(ciImage: image).perform([request])
        try Task.checkCancellation()
        let faces = request.results ?? []
        let face = faces.count == 1 ? faces.first : nil
        let mask = face == nil ? nil : try? BackgroundRemoval.personMask(for: image)
        try Task.checkCancellation()
        let luma = try SampleRaster(image)
        let maskRaster = try mask.map { raster in try SampleRaster(raster) }
        let extent = image.extent
        let calibratedSeed = calibratedSeed && extent.size == CGSize(width: 1024, height: 1024)
        let box = face.map { observation in
            VNImageRectForNormalizedRect(observation.boundingBox, Int(extent.width), Int(extent.height))
        }
        var head: HeadGeometry?
        var reliableTop = false
        var light = false
        var clearEyes = false
        if let face, let box {
            func point(_ relative: CGPoint) -> CGPoint {
                CGPoint(x: box.minX + relative.x * box.width, y: box.minY + relative.y * box.height)
            }
            let contour = face.landmarks?.faceContour?.normalizedPoints.map { point($0) } ?? []
            let chin = calibratedSeed ? extent.maxY - 779 : (contour.map(\.y).min() ?? box.minY)
            let eyes = [face.landmarks?.leftEye, face.landmarks?.rightEye].compactMap { $0 }.map { eye in
                eye.normalizedPoints.map { point($0) }
            }
            let eyePoints = eyes.flatMap { $0 }
            let eyeY = eyePoints.isEmpty ? box.minY + box.height * 0.59
                : eyePoints.map(\.y).reduce(0, +) / CGFloat(eyePoints.count)
            let expectedTop = min(extent.maxY, box.maxY + box.height * 0.22)
            let hairTop = maskRaster?.headTop(in: box, extent: extent)
            let top = calibratedSeed ? extent.maxY - 140 : (hairTop ?? expectedTop)
            reliableTop = calibratedSeed || (hairTop != nil && top < extent.maxY - box.height * 0.025 && !contour.isEmpty)
            let minContour = contour.map(\.x).min() ?? box.minX
            let maxContour = contour.map(\.x).max() ?? box.maxX
            head = HeadGeometry(centerX: calibratedSeed ? extent.midX : box.midX, top: top, chin: chin, eyeY: eyeY,
                                width: maxContour - minContour)
            let left = CGPoint(x: box.minX + box.width * 0.27, y: box.minY + box.height * 0.38)
            let right = CGPoint(x: box.minX + box.width * 0.73, y: left.y)
            let cheeks = [left, right].map { center in luma.region(center, radius: box.width * 0.10, extent: extent) }
            let averages = cheeks.map { pixels in pixels.map(\.brightness).reduce(0, +) / Double(max(1, pixels.count)) }
            light = abs(averages[0] - averages[1]) < 0.19 && averages.allSatisfy { $0 > 0.18 && $0 < 0.91 }
            clearEyes = eyes.count == 2 && eyes.allSatisfy { points in
                guard let left = points.map(\.x).min(), let right = points.map(\.x).max(),
                      let low = points.map(\.y).min(), let high = points.map(\.y).max() else { return false }
                let center = CGPoint(x: (left + right) / 2, y: (low + high) / 2)
                let patch = luma.region(center, radius: box.width * 0.08, extent: extent)
                guard !patch.isEmpty else { return false }
                let hot = patch.filter { $0.brightness > 0.94 }.count
                return Double(hot) / Double(patch.count) < 0.13
            }
        }
        return Self(head: head, faceBounds: box, reliableTop: reliableTop, faceCount: faces.count, mask: mask,
                    roll: face?.roll?.doubleValue, yaw: face?.yaw?.doubleValue,
                    light: light, clearEyes: clearEyes, luma: luma)
    }

    func checks(crop: CGRect, extent: CGRect, standard: Standard, backdrop: Backdrop) -> [Check] {
        let ratio = self.head.map { $0.height / crop.height }
        let ratioOK = ratio.map { standard.head?.contains($0) ?? true } ?? false
        let centered = self.head.map { abs($0.centerX - crop.midX) / crop.width < 0.07 } ?? false
        let fits = self.head.map { crop.minY <= $0.chin && $0.top <= crop.maxY } ?? false
        let eyeOK = self.head.map {
            standard.eyeFromBottom?.contains(Framing.eyeFraction($0, crop: crop)) ?? true
        } ?? false
        let topOK = self.head.map {
            standard.topMM?.contains((crop.maxY - $0.top) / crop.height * standard.height) ?? true
        } ?? false
        let headWidthOK = self.head.map {
            standard.headWidthMM?.contains($0.width / crop.width * standard.width) ?? true
        } ?? false
        let chinOK = self.head.map {
            ($0.chin - crop.minY) / crop.height * standard.height >= (standard.chinMinimumMM ?? 0)
        } ?? false
        let angleOK = self.roll.map { abs($0) < 0.09 && abs(self.yaw ?? 1) < 0.16 } ?? false
        let requiresLightBackground = standard.id.hasPrefix("us") || standard.id.hasPrefix("cn")
            || standard.id == "schengen"
        let solid = self.head != nil && (backdrop != .original
            || self.luma.solidBackground(crop: crop, extent: extent, lightBackground: requiresLightBackground))
        return [
            Check(id: "position", icon: "scope",
                  passed: self.reliableTop && centered && fits && ratioOK && eyeOK && topOK && headWidthOK && chinOK,
                  detail: ratio.map { Double($0).formatted(FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))) }),
            Check(id: "tilt", icon: "viewfinder", passed: angleOK, detail: nil),
            Check(id: "lighting", icon: "sun.max", passed: self.light, detail: nil),
            Check(id: "background", icon: "square.dashed", passed: solid, detail: nil),
            Check(id: "glare", icon: "eyeglasses", passed: self.clearEyes, detail: nil)
        ]
    }
}

struct SampleRaster {
    struct Pixel {
        let r: Double
        let g: Double
        let b: Double
        var brightness: Double { 0.2126 * self.r + 0.7152 * self.g + 0.0722 * self.b }
    }

    let bytes: [UInt8]
    let width: Int
    let height: Int

    init(_ image: CIImage) throws {
        let sample = try Imaging.thumbnail(image, longest: 320)
        let width = sample.width
        let height = sample.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let success = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: Imaging.sRGB,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(sample, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard success else { throw PhotoIssue.render }
        self.bytes = buffer
        self.width = width
        self.height = height
    }

    func pixel(_ x: Int, _ y: Int) -> Pixel {
        let offset = (min(max(y, 0), self.height - 1) * self.width + min(max(x, 0), self.width - 1)) * 4
        return Pixel(r: Double(self.bytes[offset]) / 255, g: Double(self.bytes[offset + 1]) / 255,
                     b: Double(self.bytes[offset + 2]) / 255)
    }

    func at(_ point: CGPoint, extent: CGRect) -> Pixel {
        let x = Int((point.x - extent.minX) / extent.width * CGFloat(self.width))
        let y = Int((extent.maxY - point.y) / extent.height * CGFloat(self.height))
        return self.pixel(x, y)
    }

    func region(_ center: CGPoint, radius: CGFloat, extent: CGRect) -> [Pixel] {
        (-3...3).flatMap { x in
            (-3...3).map { y in
                self.at(CGPoint(x: center.x + CGFloat(x) * radius / 3,
                                y: center.y + CGFloat(y) * radius / 3), extent: extent)
            }
        }
    }

    func headTop(in face: CGRect, extent: CGRect) -> CGFloat? {
        let highest = min(extent.maxY, face.maxY + face.height * 0.64)
        let lowest = face.maxY - face.height * 0.04
        let x0 = face.midX - face.width * 0.34
        let x1 = face.midX + face.width * 0.34
        let step = extent.height / CGFloat(self.height)
        guard highest >= lowest else { return nil }
        for y in stride(from: highest, through: lowest, by: -step) {
            let support = (0...12).filter { column in
                self.at(CGPoint(x: x0 + (x1 - x0) * CGFloat(column) / 12, y: y), extent: extent).r > 0.67
            }
            if support.count >= 3 { return y }
        }
        return nil
    }

    func solidBackground(crop: CGRect, extent: CGRect, lightBackground: Bool) -> Bool {
        let points = [0.04, 0.10, 0.90, 0.96].flatMap { x in
            [0.59, 0.74, 0.89, 0.97].map { y in
                self.at(CGPoint(x: crop.minX + crop.width * x, y: crop.minY + crop.height * y),
                        extent: extent)
            }
        }
        guard let first = points.first else { return false }
        return points.allSatisfy {
            abs($0.r - first.r) < 0.13 && abs($0.g - first.g) < 0.13 && abs($0.b - first.b) < 0.13
                && (!lightBackground || ($0.brightness > 0.77 && abs($0.r - $0.b) < 0.18))
        }
    }
}
