import CoreGraphics
import Foundation
import UniformTypeIdentifiers

enum L {
    static func t(_ key: String) -> String { NSLocalizedString(key, comment: "") }
    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: Self.t(key), locale: Locale.current, arguments: args)
    }
    static func millimeters(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
}

enum PhotoIssue: String, LocalizedError {
    case unreadable, tooLarge, noMask, render, small, invalidKB, save, camera, code, dimensions, print, outfitPNG
    var errorDescription: String? { L.t("issue." + self.rawValue) }
}

enum Backdrop: String, Codable, CaseIterable, Identifiable {
    case original, white, blue, gray, red
    var id: String { self.rawValue }
    var label: String { L.t("backdrop." + self.rawValue) }
    var rgb: (Double, Double, Double) {
        switch self {
        case .original, .white: return (1, 1, 1)
        case .blue: return (0.26, 0.55, 0.79)
        case .gray: return (0.87, 0.88, 0.90)
        case .red: return (0.85, 0.10, 0.10)
        }
    }
}

struct PixelSize: Codable, Equatable {
    let width: Int
    let height: Int
    var label: String { "\(self.width) × \(self.height) px" }
}

struct Interval: Codable, Equatable {
    let min: Double
    let max: Double
    var midpoint: Double { (self.min + self.max) / 2 }
    func contains(_ value: Double) -> Bool { (self.min...self.max).contains(value) }
}

struct RuleSource: Codable, Equatable, Identifiable {
    let name: String
    let url: URL
    let published: String?
    var id: URL { self.url }
}

struct Standard: Codable, Equatable, Identifiable {
    let id: String
    let revision: Int
    let issuer: String
    let channel: String
    let width: Double
    let height: Double
    let head: Interval?
    let eyeFromBottom: Interval?
    let topMM: Interval?
    let headWidthMM: Interval?
    let chinMinimumMM: Double?
    let backgrounds: [Backdrop]
    let sources: [RuleSource]
    let checked: String
    let originalOnly: Bool?
    let maxKB: Int?
    let minKB: Int?
    let formats: [String]?
    let compressionRatio: Int?
    let fixedPixels: PixelSize?

    var label: String { L.t("preset." + self.id) }
    var preservesFile: Bool { self.originalOnly == true }
    var allowsPortraitStyling: Bool { !self.preservesFile && ["jpResume", "custom"].contains(self.id) }
    var pixels: PixelSize {
        self.fixedPixels ?? PixelSize(width: Self.pixels(self.width), height: Self.pixels(self.height))
    }
    var sizeLabel: String {
        if self.preservesFile { return L.t("original.file") }
        if self.width == 50.8 && self.height == 50.8 { return "2 × 2 in" }
        return self.metricLabel
    }
    var metricLabel: String { "\(L.millimeters(self.width)) × \(L.millimeters(self.height)) mm" }
    static func pixels(_ mm: Double) -> Int { Int((mm / 25.4 * 300).rounded()) }

    static func custom(width: Double, height: Double, head: Int,
                       pixels: PixelSize? = nil) -> Self {
        let ratio = Double(head) / 100
        return Self(id: "custom", revision: 1, issuer: "custom", channel: "custom",
                    width: width, height: height,
                    head: Interval(min: max(0.1, ratio - 0.04), max: min(0.95, ratio + 0.04)),
                    eyeFromBottom: nil, topMM: nil, headWidthMM: nil, chinMinimumMM: nil,
                    backgrounds: [.original, .white, .blue, .gray, .red],
                    sources: [], checked: Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash)),
                    originalOnly: nil, maxKB: nil, minKB: nil, formats: nil,
                    compressionRatio: nil, fixedPixels: pixels)
    }

    static let all: [Self] = {
        guard let url = Bundle.main.url(forResource: "Specifications", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let standards = try? JSONDecoder().decode([Self].self, from: data) else {
            preconditionFailure("Specifications.json is missing or invalid")
        }
        return standards
    }()
}

struct PhotoRule: Equatable {
    static let prefix = "PPHOTO1:"
    let width: Double
    let height: Double
    let head: Int
    let color: Backdrop

    init(width: Double, height: Double, head: Int, color: Backdrop) throws {
        guard width.isFinite, height.isFinite, (10...150).contains(width),
              (10...150).contains(height), (20...90).contains(head) else { throw PhotoIssue.code }
        self.width = (width * 1000).rounded() / 1000
        self.height = (height * 1000).rounded() / 1000
        self.head = head
        self.color = color
    }

    init(_ token: String) throws {
        guard token.utf8.count <= 64, token.hasPrefix(Self.prefix) else { throw PhotoIssue.code }
        let fields = token.dropFirst(Self.prefix.count).split(separator: ",", omittingEmptySubsequences: false)
        let decimal = #"\A[0-9]{1,3}(\.[0-9]{1,3})?\z"#
        guard fields.count == 4, fields[0].range(of: decimal, options: .regularExpression) != nil,
              fields[1].range(of: decimal, options: .regularExpression) != nil,
              fields[2].range(of: #"\A[0-9]{2}\z"#, options: .regularExpression) != nil,
              let width = Double(fields[0]), let height = Double(fields[1]),
              let head = Int(fields[2]), let color = Backdrop(rawValue: String(fields[3])) else {
            throw PhotoIssue.code
        }
        try self.init(width: width, height: height, head: head, color: color)
    }

    var token: String {
        let locale = Locale(identifier: "en_US_POSIX")
        let w = String(format: "%.3f", locale: locale, self.width)
        let h = String(format: "%.3f", locale: locale, self.height)
        return "\(Self.prefix)\(w),\(h),\(self.head),\(self.color.rawValue)"
    }

    var standard: Standard { .custom(width: self.width, height: self.height, head: self.head) }
}

struct HeadGeometry {
    let centerX: CGFloat
    let top: CGFloat
    let chin: CGFloat
    let eyeY: CGFloat
    let width: CGFloat
    var height: CGFloat { self.top - self.chin }
}

enum Framing {
    static func initial(extent: CGRect, standard: Standard, head: HeadGeometry?) -> CGRect {
        let ratio = CGFloat(standard.width / standard.height)
        let maxHeight = min(extent.height, extent.width / ratio)
        var height = maxHeight
        var center = CGPoint(x: extent.midX, y: extent.midY)
        if let head, head.height > 0 {
            let target = standard.head?.midpoint ?? 0.63
            height = min(maxHeight, head.height / target)
            if standard.topMM == nil, let eye = standard.eyeFromBottom,
               let range = standard.head {
                let availableTop = max(0.01, 1 - eye.midpoint)
                let eyeAlignedHeight = (head.top - head.eyeY) / availableTop
                height = min(maxHeight, max(height, min(eyeAlignedHeight, head.height / range.min)))
            }
            let topMargin: CGFloat = standard.topMM.map { CGFloat($0.midpoint / standard.height) * height } ?? height * 0.075
            let y: CGFloat = standard.eyeFromBottom.map { head.eyeY - CGFloat($0.midpoint) * height } ?? (head.top + topMargin - height)
            center = CGPoint(x: head.centerX, y: y + height / 2)
        }
        return Self.rect(extent: extent, center: center, height: height, ratio: ratio)
    }

    static func rect(extent: CGRect, center: CGPoint, height: CGFloat, ratio: CGFloat) -> CGRect {
        let h = min(max(1, height), min(extent.height, extent.width / ratio))
        let w = h * ratio
        return CGRect(x: min(max(center.x - w / 2, extent.minX), extent.maxX - w),
                      y: min(max(center.y - h / 2, extent.minY), extent.maxY - h), width: w, height: h)
    }

    static func eyeFraction(_ head: HeadGeometry, crop: CGRect) -> Double {
        (head.eyeY - crop.minY) / crop.height
    }
}

struct ExportProgress: Codable {
    private(set) var count = 0
    private(set) var pendingMilestone = false
    private var exportedProjects: Set<UUID> = []
    private var milestoneEarned = false
    private var reviewedVersions: Set<String> = []
    private var versionsWithExport: Set<String> = []

    mutating func recordSuccess(project: UUID, version: String) {
        self.versionsWithExport.insert(version)
        guard self.exportedProjects.insert(project).inserted else { return }
        self.count += 1
        if self.count == 10 && !self.milestoneEarned {
            self.milestoneEarned = true
            self.pendingMilestone = true
        }
    }

    mutating func consumeMilestone() {
        self.pendingMilestone = false
    }

    func hasPendingReview(for version: String) -> Bool {
        self.versionsWithExport.contains(version) && !self.reviewedVersions.contains(version)
    }

    mutating func takeReview(version: String, idle: Bool) -> Bool {
        guard idle, self.hasPendingReview(for: version) else { return false }
        return self.reviewedVersions.insert(version).inserted
    }
}
