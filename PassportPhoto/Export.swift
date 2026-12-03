import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ExportedFile {
    let data: Data
    let type: UTType
    let size: PixelSize?
    let name: String
    var fileName: String { self.name + "." + (self.type.preferredFilenameExtension ?? "dat") }
    var kilobytes: String {
        (Double(self.data.count) / 1_000).formatted(.number.precision(.fractionLength(1))) + " KB"
    }

    func temporaryURL() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PassportPhoto-Exports")
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(self.fileName)
        try self.data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

enum JPEG {
    private struct Candidate {
        let data: Data
        let quality: Double
    }

    static func renderCrop(_ image: CIImage, crop: CGRect, pixels: PixelSize) throws -> CGImage {
        guard crop.width + 0.51 >= CGFloat(pixels.width), crop.height + 0.51 >= CGFloat(pixels.height) else {
            throw PhotoIssue.small
        }
        let width = CGFloat(pixels.width)
        let height = CGFloat(pixels.height)
        let translated = image.transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
        let scaled = translated.transformed(by: CGAffineTransform(scaleX: width / crop.width, y: height / crop.height))
        return try Imaging.render(scaled, rect: CGRect(x: 0, y: 0, width: width, height: height))
    }

    static func encode(_ image: CGImage, quality: Double) throws -> Data {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw PhotoIssue.render }
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyDPIWidth: 300, kCGImagePropertyDPIHeight: 300,
            kCGImagePropertyJFIFDictionary: [
                kCGImagePropertyJFIFDensityUnit: 1,
                kCGImagePropertyJFIFXDensity: 300, kCGImagePropertyJFIFYDensity: 300
            ]
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoIssue.render }
        return bytes as Data
    }

    static func fit(_ image: CGImage, limitKB: Int?, minBytes: Int = 0) throws -> Data {
        guard limitKB.map({ (1...10_000).contains($0) }) ?? true else { throw PhotoIssue.invalidKB }
        let budget = limitKB.map { $0 * 1_000 } ?? Int.max
        func encode(_ q: Double) throws -> Candidate {
            try Task.checkCancellation()
            return Candidate(data: try Self.encode(image, quality: q), quality: q)
        }
        func fits(_ item: Candidate) -> Bool { item.data.count >= minBytes && item.data.count <= budget }
        let full = try encode(0.95)
        if fits(full) { return full.data }
        if full.data.count < minBytes {
            let higher = try encode(1.0)
            if fits(higher) { return higher.data }
        }
        let floor = try encode(0.16)
        var smallest = min(full.data.count, floor.data.count)
        var best = fits(floor) ? floor : nil
        var high = full.quality
        for quality in [0.82, 0.69, 0.57, 0.45, 0.30, 0.22] {
            let candidate = try encode(quality)
            smallest = min(smallest, candidate.data.count)
            if fits(candidate) {
                best = candidate
                break
            }
            high = quality
        }
        guard var validated = best else {
            if smallest <= budget && minBytes > 0 {
                let higher = try encode(1.0)
                if fits(higher) { return higher.data }
                throw PhotoIssue.render
            }
            throw LimitFailure(smallestBytes: smallest)
        }
        for _ in 0..<4 {
            let candidate = try encode((validated.quality + high) / 2)
            if fits(candidate) { validated = candidate } else { high = candidate.quality }
        }
        return validated.data
    }

    struct LimitFailure: LocalizedError {
        let smallestBytes: Int
        var errorDescription: String? {
            L.f("issue.fit", (Double(self.smallestBytes) / 1_000).formatted(.number.precision(.fractionLength(1))))
        }
    }
}

enum Paper: String, CaseIterable, Identifiable {
    case fourBySix, l, fiveBySeven, cm10x15, cm13x18, a4
    var id: String { self.rawValue }
    var label: String {
        switch self {
        case .fourBySix: "4 × 6 in"
        case .l: L.t("paper.l")
        case .fiveBySeven: "5 × 7 in"
        case .cm10x15: "10 × 15 cm"
        case .cm13x18: "13 × 18 cm"
        case .a4: "A4"
        }
    }
    var width: Double {
        switch self {
        case .fourBySix: 152.4
        case .l: 127
        case .fiveBySeven: 177.8
        case .cm10x15: 150
        case .cm13x18: 180
        case .a4: 297
        }
    }
    var height: Double {
        switch self {
        case .fourBySix: 101.6
        case .l: 89
        case .fiveBySeven: 127
        case .cm10x15: 100
        case .cm13x18: 130
        case .a4: 210
        }
    }
    var pixels: PixelSize { .init(width: Standard.pixels(self.width), height: Standard.pixels(self.height)) }
}

struct PrintLayout {
    struct Position {
        let rect: CGRect
        let rotated: Bool
    }

    let paper: Paper
    let positions: [Position]
    static let margin: Double = 3
    static let gap: Double = 2

    init(paper: Paper, width: Double, height: Double, single: Bool = false) {
        self.paper = paper
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            self.positions = []
            return
        }
        let usableWidth = paper.width - Self.margin * 2
        let usableHeight = paper.height - Self.margin * 2
        let shapes = [CGSize(width: width, height: height), CGSize(width: height, height: width)]
        if single {
            if let index = shapes.firstIndex(where: { $0.width <= usableWidth && $0.height <= usableHeight }) {
                let size = shapes[index]
                let rect = CGRect(x: (paper.width - size.width) / 2, y: (paper.height - size.height) / 2,
                                  width: size.width, height: size.height)
                self.positions = [Position(rect: rect, rotated: index == 1)]
            } else {
                self.positions = []
            }
            return
        }
        let fillPage = paper == .a4
        let maxRows = fillPage ? Int((usableHeight + Self.gap + 1e-6) / (min(width, height) + Self.gap)) : 8
        var best: [Position] = []
        for normalRows in 0...maxRows {
            let maxTurnedRows = width != height && (!fillPage || normalRows == 0) ? maxRows - normalRows : 0
            for turnedRows in 0...maxTurnedRows where normalRows + turnedRows > 0 {
                let rows = Array(repeating: 0, count: normalRows) + Array(repeating: 1, count: turnedRows)
                let totalHeight = rows.reduce(0.0) { $0 + shapes[$1].height } + Double(rows.count - 1) * Self.gap
                guard totalHeight <= usableHeight + 1e-6 else { continue }
                if paper == .l && width == 35 && height == 45 && normalRows > 0 && turnedRows > 0 { continue }
                var y = (paper.height - totalHeight) / 2
                var candidate: [Position] = []
                for index in rows {
                    let shape = shapes[index]
                    let columns = Int((usableWidth + Self.gap + 1e-6) / (shape.width + Self.gap))
                    let count = fillPage ? columns : min(8 - candidate.count, columns)
                    guard count > 0 else { break }
                    let totalWidth = Double(count) * shape.width + Double(count - 1) * Self.gap
                    let x = (paper.width - totalWidth) / 2
                    for column in 0..<count {
                        let rect = CGRect(x: x + Double(column) * (shape.width + Self.gap), y: y,
                                          width: shape.width, height: shape.height)
                        candidate.append(Position(rect: rect, rotated: index == 1))
                    }
                    y += shape.height + Self.gap
                }
                if candidate.count > best.count || (candidate.count == best.count && best.allSatisfy({ $0.rotated })
                                                    && candidate.contains(where: { !$0.rotated })) {
                    best = candidate
                }
            }
        }
        self.positions = best
    }

    func draw(onto context: CGContext, photo: CGImage, scale: CGFloat, raster: Bool, ruler: Bool) {
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: self.paper.width * scale, height: self.paper.height * scale))
        context.interpolationQuality = .high
        for item in self.positions {
            var rect = item.rect.applying(CGAffineTransform(scaleX: scale, y: scale))
            if raster {
                rect = CGRect(x: rect.minX.rounded(), y: rect.minY.rounded(),
                              width: rect.width.rounded(), height: rect.height.rounded())
            }
            if item.rotated {
                context.saveGState()
                context.concatenate(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: rect.maxX, ty: rect.minY))
                context.draw(photo, in: CGRect(x: 0, y: 0, width: rect.height, height: rect.width))
                context.restoreGState()
            } else {
                context.draw(photo, in: rect)
            }
            Self.marks(around: rect, on: context, scale: scale)
        }
        if ruler {
            let start = 3 * scale
            let y = 1.4 * scale
            context.setLineWidth(0.15 * scale)
            context.setStrokeColor(CGColor(gray: 0.33, alpha: 1))
            context.move(to: CGPoint(x: start, y: y))
            context.addLine(to: CGPoint(x: start + 50 * scale, y: y))
            for tick in 0...5 {
                let x = start + CGFloat(tick) * 10 * scale
                context.move(to: CGPoint(x: x, y: y - 0.55 * scale))
                context.addLine(to: CGPoint(x: x, y: y + 0.55 * scale))
            }
            context.strokePath()
        }
    }

    private static func marks(around rect: CGRect, on context: CGContext, scale: CGFloat) {
        context.setLineWidth(0.13 * scale)
        context.setStrokeColor(CGColor(gray: 0.45, alpha: 1))
        for (x, signX) in [(rect.minX, -1.0), (rect.maxX, 1.0)] {
            for (y, signY) in [(rect.minY, -1.0), (rect.maxY, 1.0)] {
                context.move(to: CGPoint(x: x + 0.2 * signX * scale, y: y))
                context.addLine(to: CGPoint(x: x + 0.9 * signX * scale, y: y))
                context.move(to: CGPoint(x: x, y: y + 0.2 * signY * scale))
                context.addLine(to: CGPoint(x: x, y: y + 0.9 * signY * scale))
            }
        }
        context.strokePath()
    }

    func jpeg(photo: CGImage, ruler: Bool) throws -> ExportedFile {
        let pixels = self.paper.pixels
        guard !self.positions.isEmpty,
              let context = CGContext(data: nil, width: pixels.width, height: pixels.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: Imaging.sRGB,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw PhotoIssue.print }
        self.draw(onto: context, photo: photo, scale: 300 / 25.4, raster: true, ruler: ruler)
        guard let rendered = context.makeImage() else { throw PhotoIssue.print }
        return ExportedFile(data: try JPEG.encode(rendered, quality: 0.95), type: .jpeg,
                            size: pixels, name: "PassportPhoto-Print-" + self.paper.rawValue)
    }

    func pdf(photo: CGImage, ruler: Bool) throws -> ExportedFile {
        let scale = 72.0 / 25.4
        var media = CGRect(x: 0, y: 0, width: self.paper.width * scale, height: self.paper.height * scale)
        let bytes = NSMutableData()
        guard !self.positions.isEmpty, let consumer = CGDataConsumer(data: bytes),
              let context = CGContext(consumer: consumer, mediaBox: &media, nil) else { throw PhotoIssue.print }
        context.beginPDFPage(nil)
        self.draw(onto: context, photo: photo, scale: scale, raster: false, ruler: ruler)
        context.endPDFPage()
        context.closePDF()
        return ExportedFile(data: bytes as Data, type: .pdf, size: nil, name: "PassportPhoto-Print-" + self.paper.rawValue)
    }
}
