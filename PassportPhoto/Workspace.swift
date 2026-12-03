import Combine
import CoreImage
import Foundation
import Photos
import UniformTypeIdentifiers

struct ProjectPhoto {
    let id: UUID
    let input: PhotoInput
    var source: CIImage
    var rotation: PhotoRotation
    var analysis: PhotoAnalysis
    var initial: CGRect
    var crop: CGRect
    var backdrop: Backdrop
    var edits: PortraitEdits
    var processed: CIImage
    var preview: CGImage
    var renderedBackdrop: Backdrop { self.analysis.mask == nil ? .original : self.backdrop }

    static func prepare(data: Data, standard: Standard, backdrop: Backdrop, saved: RecentProject?,
                        calibratedSeed: Bool = false) throws -> Self {
        let input = try PhotoInput(data: data)
        var edits = saved?.edits ?? PortraitEdits()
        edits.restrict(to: standard)
        let rotation = PhotoRotation(extent: input.image.extent, angle: edits.angle)
        let source = rotation.apply(to: input.image)
        let analysis = try PhotoAnalysis.analyze(source, calibratedSeed: calibratedSeed && edits.angle == 0)
        let extent = rotation.safeArea
        let initial = standard.preservesFile ? extent : Framing.initial(extent: extent, standard: standard, head: analysis.head)
        let savedCrop = saved?.crop
        let crop = savedCrop.flatMap { rect in
            extent.insetBy(dx: -0.001, dy: -0.001).contains(rect) && rect.width > 0 && rect.height > 0 ? rect : nil
        } ?? initial
        let preferred = saved?.backdrop ?? backdrop
        let chosen = !standard.preservesFile && standard.backgrounds.contains(preferred)
            ? preferred : .original
        let processed = try Self.render(source, analysis: analysis, backdrop: chosen, edits: edits)
        return Self(id: saved?.id ?? UUID(), input: input, source: source, rotation: rotation,
                    analysis: analysis, initial: initial, crop: crop, backdrop: chosen, edits: edits, processed: processed,
                    preview: try Imaging.thumbnail(processed, longest: 1_100))
    }

    func updating(standard: Standard, backdrop: Backdrop, edits: PortraitEdits) throws -> Self {
        var next = self
        next.edits = edits
        next.edits.restrict(to: standard)
        next.backdrop = standard.backgrounds.contains(backdrop) && !standard.preservesFile ? backdrop : .original
        if next.edits.angle != self.edits.angle {
            next.rotation = PhotoRotation(extent: self.input.image.extent, angle: next.edits.angle)
            next.source = next.rotation.apply(to: self.input.image)
            next.analysis = try PhotoAnalysis.analyze(next.source)
            next.initial = Framing.initial(extent: next.rotation.safeArea, standard: standard, head: next.analysis.head)
            let oldCenter = CGPoint(x: self.crop.midX, y: self.crop.midY)
            let mappedCenter = oldCenter.applying(self.rotation.transform.inverted()).applying(next.rotation.transform)
            next.crop = Framing.rect(extent: next.rotation.safeArea, center: mappedCenter, height: self.crop.height,
                                     ratio: standard.width / standard.height)
            if self.analysis.head == nil && next.analysis.head != nil { next.crop = next.initial }
        }
        next.processed = try Self.render(next.source, analysis: next.analysis, backdrop: next.backdrop, edits: next.edits)
        next.preview = try Imaging.thumbnail(next.processed, longest: 1_100)
        return next
    }

    private static func render(_ source: CIImage, analysis: PhotoAnalysis, backdrop: Backdrop,
                               edits: PortraitEdits) throws -> CIImage {
        var image = source
        if let mask = analysis.mask, backdrop != .original {
            image = try BackgroundRemoval.replace(image: image, mask: mask, with: backdrop)
        }
        if let face = analysis.faceBounds { image = PortraitRendering.beautify(image, face: face, level: edits.beauty) }
        if let head = analysis.head {
            image = try PortraitRendering.dress(image, head: head, outfit: edits.outfit, offset: edits.outfitOffset,
                                                customPNG: edits.outfitPNG)
        }
        return image
    }
}

struct RecentProject: Codable {
    let id: UUID
    let standard: Standard
    let backdrop: Backdrop
    let crop: CGRect?
    let data: Data
    var edits: PortraitEdits? = nil
}

struct ExportDraft {
    let digital: ExportedFile
    let processedPhoto: CGImage?
    let limit: Int?
    let previousBytes: Int?
}

@MainActor
final class Workspace: ObservableObject {
    @Published var standard: Standard
    @Published var custom: Standard
    @Published var customRule: PhotoRule
    @Published var photo: ProjectPhoto?
    @Published var draft: ExportDraft?
    @Published var paper: Paper
    @Published var recent: Standard?
    @Published var notice: String?
    @Published var problem: String?
    @Published var busy = false
    @Published var readyForReview = false
    @Published var milestone = false
    @Published var printerRuler = false
    @Published private(set) var limits: [String: Int]
    @Published private(set) var customOutfitPNG: Data?

    let seed: Bool
    let screenshots: Bool
    let screenshotRecents: [RecentProject]
    private let defaults: UserDefaults
    private let recentURL: URL?
    private let outfitURL: URL?
    private var progress: ExportProgress
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    private var loadID = UUID()
    private var loadTask: Task<Void, Never>?

    init() {
        #if DEBUG
        let seed = ProcessInfo.processInfo.arguments.contains("-seed")
        #else
        let seed = false
        #endif
        self.seed = seed
        let screenshots = seed && ProcessInfo.processInfo.arguments.contains("-store-screenshots")
        self.screenshots = screenshots
        if screenshots, let data = try? Self.seedPortraitData() {
            self.screenshotRecents = ["cnPassport", "jpPassport"].compactMap { id in
                Standard.all.first(where: { $0.id == id }).map { standard in
                    RecentProject(id: UUID(), standard: standard, backdrop: .original, crop: nil, data: data)
                }
            }
        } else {
            self.screenshotRecents = []
        }
        let defaults = seed ? (UserDefaults(suiteName: "PassportPhoto.UITest") ?? .standard) : .standard
        if seed { defaults.removePersistentDomain(forName: "PassportPhoto.UITest") }
        self.defaults = defaults
        let regional = ["JP": "jpPassport", "CN": "cnPassport"][Locale.current.region?.identifier ?? ""] ?? "usPaper"
        let fallback = Standard.all.first(where: { $0.id == regional }) ?? Standard.all[0]
        let stored = defaults.data(forKey: "standard").flatMap { try? JSONDecoder().decode(Standard.self, from: $0) }
        let custom = defaults.data(forKey: "custom").flatMap { try? JSONDecoder().decode(Standard.self, from: $0) }
        let preferred = Backdrop(rawValue: defaults.string(forKey: "customColor") ?? "") ?? .white
        let customValue = custom ?? .custom(width: 35, height: 45, head: 64)
        self.custom = customValue
        self.customRule = (try? PhotoRule(width: customValue.width, height: customValue.height,
                                         head: Int(((customValue.head?.midpoint ?? 0.64) * 100).rounded()),
                                         color: preferred))
            ?? (try! PhotoRule(width: 35, height: 45, head: 64, color: .white))
        self.standard = stored ?? fallback
        self.paper = Locale.current.region?.identifier == "JP" && !seed ? .l : .fourBySix
        self.limits = defaults.dictionary(forKey: "sizeLimits") as? [String: Int] ?? [:]
        self.progress = defaults.data(forKey: "progress").flatMap { try? JSONDecoder().decode(ExportProgress.self, from: $0) }
            ?? ExportProgress()
        self.milestone = self.progress.pendingMilestone
        self.readyForReview = !seed && self.progress.hasPendingReview(for: Self.version)
        let storage = URL.applicationSupportDirectory.appendingPathComponent("PassportPhoto", isDirectory: true)
        let recentURL = storage.appendingPathComponent("RecentProject.plist")
        self.recentURL = seed ? nil : recentURL
        let outfitURL = storage.appendingPathComponent("MyOutfit.png")
        self.outfitURL = seed ? nil : outfitURL
        if !seed, let data = try? Data(contentsOf: outfitURL), data.count <= OutfitPNG.byteLimit {
            self.customOutfitPNG = data
        }
        if !seed && FileManager.default.fileExists(atPath: recentURL.path),
           let data = defaults.data(forKey: "recentStandard") {
            self.recent = try? JSONDecoder().decode(Standard.self, from: data)
        }
    }

    var allowedBackgrounds: [Backdrop] {
        guard self.photo?.analysis.mask != nil else { return [.original] }
        return self.standard.backgrounds
    }

    var defaultLimit: Int? { self.limits[self.standard.id] ?? self.standard.maxKB }

    func choose(_ standard: Standard) {
        self.standard = standard
        self.defaults.set(try? JSONEncoder().encode(standard), forKey: "standard")
    }

    func setCustom(_ rule: PhotoRule, pixels: PixelSize?) {
        self.customRule = rule
        self.custom = .custom(width: rule.width, height: rule.height, head: rule.head, pixels: pixels)
        self.defaults.set(try? JSONEncoder().encode(self.custom), forKey: "custom")
        self.defaults.set(rule.color.rawValue, forKey: "customColor")
        self.choose(self.custom)
    }

    func prepare(source: @escaping @Sendable () async throws -> Data, onReady: @escaping () -> Void) {
        self.begin(standard: self.standard, selectedColor: self.standard.id == "custom" ? self.customRule.color : .original,
                   load: { (try await source(), nil) }, onReady: onReady)
    }

    func prepareSeed(_ recent: RecentProject? = nil, onReady: @escaping () -> Void) {
        guard self.seed else { return }
        let standard = recent?.standard ?? self.standard
        self.begin(standard: standard, selectedColor: standard.id == "custom" ? self.customRule.color : .original,
                   calibratedSeed: self.screenshots, load: {
                       if let recent { return (recent.data, recent) }
                       return (try Self.seedPortraitData(), nil)
                   }, onReady: onReady)
    }

    private nonisolated static func seedPortraitData() throws -> Data {
        guard let url = Bundle.main.url(forResource: "SeedPortrait", withExtension: "jpg") else {
            throw PhotoIssue.unreadable
        }
        return try Data(contentsOf: url)
    }

    func reopen(onReady: @escaping () -> Void) {
        guard let url = self.recentURL, let standard = self.recent else { return }
        self.begin(standard: standard, selectedColor: .original, load: {
            let saved = try PropertyListDecoder().decode(RecentProject.self, from: Data(contentsOf: url))
            return (saved.data, saved)
        }, onReady: onReady)
    }

    private func begin(standard: Standard, selectedColor: Backdrop, calibratedSeed: Bool = false,
                       load: @escaping @Sendable () async throws -> (Data, RecentProject?),
                       onReady: @escaping () -> Void) {
        self.cancelImport()
        let id = UUID()
        self.loadID = id
        self.busy = true
        self.notice = nil
        self.problem = nil
        self.loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let (next, savedStandard) = try await Self.worker {
                    let (data, saved) = try await load()
                    try Task.checkCancellation()
                    return (try ProjectPhoto.prepare(data: data, standard: saved?.standard ?? standard,
                                                     backdrop: selectedColor, saved: saved,
                                                     calibratedSeed: calibratedSeed), saved?.standard)
                }
                guard !Task.isCancelled, self.loadID == id else { return }
                self.choose(savedStandard ?? standard)
                self.photo = next
                self.draft = nil
                self.busy = false
                self.loadTask = nil
                onReady()
            } catch {
                guard !Task.isCancelled, self.loadID == id else { return }
                self.problem = error.localizedDescription
                self.busy = false
                self.loadTask = nil
            }
        }
    }

    func cancelImport() {
        guard let task = self.loadTask else { return }
        self.loadID = UUID()
        task.cancel()
        self.loadTask = nil
        self.busy = false
    }

    func removeRecent() {
        do {
            if let url = self.recentURL, FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            self.recent = nil
            self.defaults.removeObject(forKey: "recentStandard")
        } catch {
            self.problem = L.t("issue.save")
        }
    }

    func setCrop(_ rect: CGRect) {
        guard !self.busy, !self.standard.preservesFile, self.photo?.crop != rect else { return }
        self.photo?.crop = rect
        self.draft = nil
        self.notice = nil
    }

    func replace(_ color: Backdrop) async {
        guard let photo = self.photo, self.allowedBackgrounds.contains(color), color != photo.backdrop else { return }
        await self.update(photo, backdrop: color, edits: photo.edits)
    }

    func editPortrait(_ change: (inout PortraitEdits) -> Void) async {
        guard let photo = self.photo, !self.standard.preservesFile else { return }
        var edits = photo.edits
        change(&edits)
        edits.restrict(to: self.standard)
        guard edits != photo.edits else { return }
        await self.update(photo, backdrop: photo.backdrop, edits: edits)
    }

    func importOutfit(from url: URL) async {
        guard let photo = self.photo, !self.busy, self.standard.allowsPortraitStyling,
              photo.analysis.head != nil else { return }
        let standard = self.standard
        let destination = self.outfitURL
        self.busy = true
        self.problem = nil
        defer { self.busy = false }
        do {
            let next = try await Self.worker {
                let usingScope = url.startAccessingSecurityScopedResource()
                defer { if usingScope { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard (1...OutfitPNG.byteLimit).contains(size) else { throw PhotoIssue.outfitPNG }
                var edits = photo.edits
                edits.outfit = .custom
                edits.outfitOffset = 0
                let data = try OutfitPNG.prepare(Data(contentsOf: url))
                edits.outfitPNG = data
                let next = try photo.updating(standard: standard, backdrop: photo.backdrop, edits: edits)
                if let destination {
                    try Self.localStorage(at: destination)
                    try data.write(to: destination, options: [.atomic, .completeFileProtection])
                }
                return next
            }
            self.customOutfitPNG = next.edits.outfitPNG
            self.photo = next
            self.draft = nil
            self.notice = nil
        } catch {
            self.problem = error.localizedDescription
        }
    }

    private func update(_ photo: ProjectPhoto, backdrop: Backdrop, edits: PortraitEdits) async {
        guard !self.busy else { return }
        let standard = self.standard
        self.busy = true
        self.problem = nil
        defer { self.busy = false }
        do {
            self.photo = try await Self.worker {
                try photo.updating(standard: standard, backdrop: backdrop, edits: edits)
            }
            self.draft = nil
            self.notice = nil
        } catch {
            self.problem = error.localizedDescription
        }
    }

    func buildDraft(limit: Int?, remember: Bool = false) async -> Bool {
        guard let photo = self.photo, !self.busy else { return false }
        let standard = self.standard
        let previousBytes = remember ? self.draft?.digital.data.count : nil
        self.busy = true
        self.problem = nil
        defer { self.busy = false }
        do {
            guard limit.map({ $0 <= (standard.maxKB ?? 10_000) }) ?? true else { throw PhotoIssue.invalidKB }
            let draft = try await Self.worker {
                if standard.preservesFile {
                    return ExportDraft(digital: ExportedFile(data: photo.input.data, type: photo.input.type,
                                                             size: photo.input.size, name: "PassportPhoto-Original"),
                                       processedPhoto: nil, limit: nil, previousBytes: nil)
                }
                let pixels = standard.pixels
                let crop = try JPEG.renderCrop(photo.processed, crop: photo.crop, pixels: pixels)
                let ratioFloor = standard.compressionRatio.map { pixels.width * pixels.height * 3 / $0 } ?? 0
                let minBytes = max(ratioFloor, (standard.minKB ?? 0) * 1_000)
                let data = try JPEG.fit(crop, limitKB: limit, minBytes: minBytes)
                return ExportDraft(digital: ExportedFile(data: data, type: .jpeg, size: pixels, name: "PassportPhoto"),
                                   processedPhoto: crop, limit: limit, previousBytes: previousBytes)
            }
            self.draft = draft
            if remember {
                self.limits[standard.id] = limit
                self.defaults.set(self.limits, forKey: "sizeLimits")
                self.notice = nil
            }
            return true
        } catch {
            self.problem = error.localizedDescription
            return false
        }
    }

    func printFile(pdf: Bool, single: Bool = false) async -> ExportedFile? {
        guard let image = self.draft?.processedPhoto, !self.busy else { return nil }
        let layout = PrintLayout(paper: self.paper, width: self.standard.width, height: self.standard.height,
                                 single: single)
        let ruler = self.printerRuler
        self.busy = true
        self.problem = nil
        defer { self.busy = false }
        do {
            return try await Self.worker {
                if pdf { return try layout.pdf(photo: image, ruler: ruler) }
                return try layout.jpeg(photo: image, ruler: ruler)
            }
        } catch {
            self.problem = error.localizedDescription
            return nil
        }
    }

    func saveToPhotos(_ file: ExportedFile, print: Bool = false) async {
        guard !self.busy else { return }
        self.busy = true
        self.problem = nil
        self.notice = nil
        defer { self.busy = false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            self.problem = L.t("issue.photoAccess")
            return
        }
        do {
            let url = try file.temporaryURL()
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.uniformTypeIdentifier = file.type.identifier
                options.originalFilename = file.fileName
                request.addResource(with: .photo, fileURL: url, options: options)
            }
            await self.countExport()
            self.notice = L.t(print ? "export.printSaved" : "export.saved")
        } catch {
            self.problem = L.t("issue.save")
        }
    }

    func fileSaved() async {
        self.busy = true
        defer { self.busy = false }
        await self.countExport()
        self.notice = L.t("export.fileSaved")
    }

    private func countExport() async {
        guard let photo = self.photo else { return }
        self.progress.recordSuccess(project: photo.id, version: Self.version)
        self.milestone = self.progress.pendingMilestone
        self.readyForReview = !self.seed
        self.persistProgress()
        if let url = self.recentURL {
            let standard = self.standard
            let saved = RecentProject(id: photo.id, standard: standard, backdrop: photo.backdrop,
                                      crop: photo.crop, data: photo.input.data, edits: photo.edits)
            do {
                try await Self.worker {
                    try Self.localStorage(at: url)
                    let encoder = PropertyListEncoder()
                    encoder.outputFormat = .binary
                    try encoder.encode(saved).write(to: url, options: [.atomic, .completeFileProtection])
                }
                self.recent = standard
                self.defaults.set(try? JSONEncoder().encode(standard), forKey: "recentStandard")
            } catch {
                self.problem = L.t("issue.recent")
            }
        }
    }

    func consumeMilestone() {
        self.progress.consumeMilestone()
        self.milestone = false
        self.persistProgress()
    }

    func takeReview(version: String, idle: Bool) -> Bool {
        guard self.readyForReview, idle else { return false }
        self.readyForReview = false
        let result = self.progress.takeReview(version: version, idle: idle)
        if result { self.persistProgress() }
        return result
    }

    private func persistProgress() {
        self.defaults.set(try? JSONEncoder().encode(self.progress), forKey: "progress")
    }

    private nonisolated static func localStorage(at url: URL) throws {
        var folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    nonisolated static func worker<T>(_ action: @escaping @Sendable () async throws -> T) async throws -> T {
        let task = Task.detached(priority: .userInitiated, operation: action)
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }
}
