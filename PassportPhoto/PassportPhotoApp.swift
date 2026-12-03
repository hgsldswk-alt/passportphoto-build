import AVFoundation
import PhotosUI
import StoreKit
import SwiftUI
import UniformTypeIdentifiers
import UIKit

@main
struct PassportPhotoApp: App {
    var body: some Scene {
        WindowGroup {
            PassportRoot()
                .preferredColorScheme(.light)
        }
    }
}

struct PassportRoot: View {
    enum Screen { case home, adjust, export, printPDF }
    enum Panel: String, Identifiable {
        case settings, spec, usa, china, japan, custom, limit, inspect, seed, sharing
        var id: String { self.rawValue }
    }

    @StateObject private var work = Workspace()
    @Environment(\.scenePhase) private var phase
    @Environment(\.requestReview) private var requestReview
    @State private var screen: Screen = .home
    @State private var panel: Panel?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showCamera = false
    @State private var importFile = false
    @State private var exportFile = false
    @State private var file: ExportedFile?
    @State private var printPDF: ExportedFile?
    @State private var printJob: AirPrintJob?
    @State private var shareItems: [Any] = []
    @State private var pendingShare: [Any] = []
    @State private var milestonePresented = false
    @State private var sharingFolder: URL?
    @State private var handlingPicker = false

    private var idleForReview: Bool {
        self.work.readyForReview && self.screen == .export && self.phase == .active && !self.work.busy
            && self.panel == nil && !self.showCamera && !self.importFile && !self.exportFile
            && self.work.problem == nil && !self.handlingPicker && self.printJob == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            self.header.padding(.horizontal, 16)
            Group {
                if self.screen == .printPDF {
                    self.pageContent
                } else {
                    ScrollView { self.pageContent }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                self.actions
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 2)
                    .frame(maxWidth: 600)
                    .frame(maxWidth: .infinity)
                    .background(Theme.background)
                    .disabled(self.work.busy)
            }
            .id(self.screen)
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.navy)
        .tint(Theme.navy)
        .sheet(item: self.$panel, onDismiss: self.panelDismissed) { item in
            self.present(item)
        }
        .fullScreenCover(isPresented: self.$showCamera) {
            CameraPicker { result in
                self.showCamera = false
                switch result {
                case let .some(.success(data)): self.load { data }
                case .some(.failure): self.work.problem = L.t("issue.camera")
                case nil: break
                }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: self.$importFile, allowedContentTypes: [.image]) { result in
            switch result {
            case let .success(url):
                self.load {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let attributes = try url.resourceValues(forKeys: [.fileSizeKey])
                    guard (attributes.fileSize ?? 0) <= 80_000_000 else { throw PhotoIssue.tooLarge }
                    return try Data(contentsOf: url)
                }
            case let .failure(issue): self.work.problem = issue.localizedDescription
            }
        }
        .fileExporter(isPresented: self.$exportFile, document: self.file.map { ExportDocument(data: $0.data) },
                      contentType: self.file?.type ?? .jpeg, defaultFilename: self.file?.name) { result in
            switch result {
            case .success:
                Task { await self.work.fileSaved() }
            case let .failure(issue):
                self.work.problem = issue.localizedDescription
            }
        }
        .onChange(of: self.selectedPhoto) { _, item in
            guard let item else { return }
            self.selectedPhoto = nil
            self.load {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw PhotoIssue.unreadable }
                return data
            }
        }
        .task(id: self.idleForReview) {
            guard self.idleForReview else { return }
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled, self.work.takeReview(version: Workspace.version, idle: self.idleForReview) else { return }
            self.requestReview()
        }
    }

    private var pageContent: some View {
        VStack(spacing: 12) {
            self.status
            self.content
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        switch self.screen {
        case .home:
            Header(title: "app.title", detail: L.t("home.local"), detailPill: true, settings: { self.panel = .settings })
        case .adjust:
            Header(title: "adjust.title", detail: self.work.standard.label, back: { self.showHome() })
        case .export:
            Header(title: "export.title", detail: self.work.standard.label, back: {
                guard !self.work.busy else { return }
                self.screen = .adjust
                self.work.notice = nil
                self.work.problem = nil
            })
        case .printPDF:
            Header(title: "export.pdf", detail: self.work.paper.label, back: {
                guard !self.work.busy else { return }
                self.screen = .export
                self.printPDF = nil
                self.work.problem = nil
            })
        }
    }

    @ViewBuilder private var status: some View {
        if self.work.busy {
            HStack {
                ProgressView()
                Text(L.t("status.working")).font(.footnote)
                Spacer()
                if self.screen == .home {
                    Button {
                        self.work.cancelImport()
                    } label: {
                        Text(L.t("nav.cancel")).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("home.cancel")
                }
            }.accessibilityElement(children: .contain).accessibilityIdentifier("status.working")
        }
        if let problem = self.work.problem { MessageCard(message: problem, warning: true) }
        if let notice = self.work.notice, self.screen != .export || notice != L.t("export.saved") {
            MessageCard(message: notice, warning: false)
        }
    }

    @ViewBuilder private var content: some View {
        switch self.screen {
        case .home:
            self.home.disabled(self.work.busy)
        case .adjust:
            if let photo = self.work.photo {
                Adjust(work: self.work, photo: photo, spec: { self.panel = .spec },
                       inspect: { self.panel = .inspect }, retake: { self.showHome() }, shareOutfit: self.shareFile)
                    .disabled(self.work.busy)
                if self.work.defaultLimit != nil && !self.work.standard.preservesFile {
                    Button { self.panel = .limit } label: {
                        Chip(title: L.f("export.target", String(self.work.defaultLimit ?? 0)))
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("adjust.limit")
                    .disabled(self.work.busy)
                }
            }
        case .export:
            if let draft = self.work.draft { self.exportView(draft).disabled(self.work.busy) }
        case .printPDF:
            if let pdf = self.printPDF {
                PrintPDFPreview(file: pdf, paper: self.work.paper, standard: self.work.standard)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        switch self.screen {
        case .home:
            self.home.actions
        case .adjust:
            if self.work.standard.preservesFile {
                ActionButton(key: "original.open", icon: "arrow.right", id: "adjust.save") {
                    Task { await self.export(saveNow: false) }
                }
            } else {
                VStack(spacing: 6) {
                    ActionButton(key: "adjust.save", icon: "square.and.arrow.down", id: "adjust.save") {
                        Task { await self.export(saveNow: true) }
                    }
                    Button {
                        Task { await self.export(saveNow: false) }
                    } label: { Chip(title: L.t("export.options")) }
                    .buttonStyle(.plain).accessibilityIdentifier("adjust.exportOptions")
                }
            }
        case .export:
            if let draft = self.work.draft { self.exportView(draft).actions }
        case .printPDF:
            if let pdf = self.printPDF {
                HStack(spacing: 8) {
                    ActionButton(key: "export.savePDF", icon: "folder", id: "export.savePDF", primary: false) {
                        self.saveFile(pdf)
                    }
                    ActionButton(key: "export.airPrintPDF", icon: "printer", id: "export.airPrintPDF") {
                        self.presentPrint(pdf)
                    }
                }
            }
        }
    }

    private var home: Home {
        Home(work: self.work, selection: self.$selectedPhoto, selectType: self.select,
             showSpec: { self.panel = .spec },
             openRecent: { self.work.reopen { self.screen = .adjust } },
             openSampleRecent: { recent in self.work.prepareSeed(recent) { self.screen = .adjust } },
             camera: { self.openCamera() },
             openSeed: { self.panel = .seed }, importFile: { self.importFile = true })
    }

    private func exportView(_ draft: ExportDraft) -> ExportView {
        ExportView(work: self.work, draft: draft,
                   editLimit: { self.panel = .limit }, save: self.saveFile,
                   savePrint: { self.exportPrint(pdf: false) }, savePDF: { self.exportPrint(pdf: true) },
                   airPrint: self.sendToPrinter,
                   shareFile: self.shareFile, shareApp: { self.shareCard(milestone: false) },
                   shareMilestone: { self.shareCard(milestone: true) })
    }

    @ViewBuilder private func present(_ item: Panel) -> some View {
        switch item {
        case .settings:
            SettingsPage(work: self.work, version: Workspace.version, close: self.closePanel)
        case .spec:
            SpecPage(standard: self.work.standard, close: self.closePanel)
        case .usa, .china, .japan:
            let prefix = item == .usa ? "us" : item == .china ? "cn" : "jp"
            let title = item == .usa ? "preset.us" : item == .china ? "preset.china" : "preset.jpPassport"
            SheetPage(title: title, close: self.closePanel) {
                ForEach(Standard.all.filter { $0.id.hasPrefix(prefix) && $0.id != "jpResume" }) { standard in
                    Button {
                        self.work.choose(standard)
                        self.closePanel()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(standard.label).font(.headline)
                                Text(standard.sizeLabel).font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            if self.work.standard.id == standard.id { Image(systemName: "checkmark") }
                        }.frame(minHeight: 44).card().contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("preset." + standard.id)
                }
            }
        case .custom:
            let pixels = self.work.custom.fixedPixels
            CustomPage(width: pixels.map { String($0.width) } ?? L.millimeters(self.work.customRule.width),
                       height: pixels.map { String($0.height) } ?? L.millimeters(self.work.customRule.height),
                       head: String(self.work.customRule.head), color: self.work.customRule.color, pixels: pixels != nil,
                       close: self.closePanel,
                       apply: { rule, size in
                           self.work.setCustom(rule, pixels: size)
                           self.closePanel()
                       }, share: { token in
                           self.pendingShare = [StoreLink.copy(token)]
                           self.closePanel()
                       })
        case .limit:
            let limit = self.work.draft?.limit ?? self.work.defaultLimit
            LimitPage(value: limit.map { String($0) } ?? "", maximum: self.work.standard.maxKB,
                      current: self.work.draft?.digital.kilobytes ?? L.t("export.unset"),
                      close: self.closePanel, apply: self.applyLimit)
        case .inspect:
            if let photo = self.work.photo { Inspect(photo: photo, close: self.closePanel) }
        case .seed:
            SheetPage(title: "home.photos", close: self.closePanel) {
                if self.work.seed {
                    Button {
                        self.closePanel()
                        self.work.prepareSeed { self.screen = .adjust }
                    } label: {
                        VStack(spacing: 7) {
                            Image("DemoPortrait").resizable().scaledToFit().frame(width: 140, height: 140)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .accessibilityHidden(true)
                            Text(L.t("home.sample"))
                        }.frame(maxWidth: .infinity).card().contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("seed.photo")
                }
            }
        case .sharing:
            ShareSheet(items: self.shareItems)
        }
    }

    private func select(_ id: String) {
        switch id {
        case "us": self.panel = .usa
        case "china": self.panel = .china
        case "jpPassport": self.panel = .japan
        case "custom": self.panel = .custom
        default:
            if let standard = Standard.all.first(where: { $0.id == id }) { self.work.choose(standard) }
        }
    }

    private func closePanel() { self.panel = nil }

    private func panelDismissed() {
        if let folder = self.sharingFolder {
            try? FileManager.default.removeItem(at: folder)
            self.sharingFolder = nil
        }
        self.shareItems = []
        if self.milestonePresented {
            self.work.consumeMilestone()
            self.milestonePresented = false
        }
        guard !self.pendingShare.isEmpty else { return }
        self.shareItems = self.pendingShare
        self.pendingShare = []
        self.panel = .sharing
    }

    private func showHome() {
        guard !self.work.busy else { return }
        self.screen = .home
        self.work.photo = nil
        self.work.draft = nil
        self.work.notice = nil
        self.work.problem = nil
    }

    private func load(_ source: @escaping @Sendable () async throws -> Data) {
        self.work.prepare(source: source) { self.screen = .adjust }
    }

    private func openCamera() {
        guard !self.handlingPicker else { return }
        self.handlingPicker = true
        Task {
            defer { self.handlingPicker = false }
            guard CameraPicker.available else {
                self.work.problem = L.t("issue.camera")
                return
            }
            let state = AVCaptureDevice.authorizationStatus(for: .video)
            let allowed: Bool
            switch state {
            case .authorized: allowed = true
            case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
            default: allowed = false
            }
            if allowed { self.showCamera = true }
            else { self.work.problem = L.t("issue.camera") }
        }
    }

    private func export(saveNow: Bool) async {
        if self.work.draft == nil {
            guard await self.work.buildDraft(limit: self.work.defaultLimit) else { return }
        }
        self.screen = .export
        if saveNow, let draft = self.work.draft { await self.work.saveToPhotos(draft.digital) }
    }

    private func applyLimit(_ text: String) {
        let limit = Int(text)
        let max = self.work.standard.maxKB ?? 10_000
        self.closePanel()
        guard (text.isEmpty && self.work.standard.maxKB == nil) || limit.map({ (1...max).contains($0) }) == true else {
            self.work.problem = L.t("issue.invalidKB")
            return
        }
        Task {
            _ = await self.work.buildDraft(limit: limit, remember: true)
        }
    }

    private func saveFile(_ file: ExportedFile) {
        self.work.problem = nil
        self.file = file
        self.exportFile = true
    }

    private func exportPrint(pdf: Bool) {
        Task {
            guard let file = await self.work.printFile(pdf: pdf) else { return }
            if pdf {
                self.work.notice = nil
                self.work.problem = nil
                self.printPDF = file
                self.screen = .printPDF
            } else {
                await self.work.saveToPhotos(file, print: true)
            }
        }
    }

    private func sendToPrinter(single: Bool) {
        guard self.printJob == nil, !self.work.busy else { return }
        Task {
            guard let file = await self.work.printFile(pdf: true, single: single) else { return }
            self.presentPrint(file)
        }
    }

    private func presentPrint(_ file: ExportedFile) {
        guard self.printJob == nil else { return }
        self.work.problem = nil
        self.work.notice = nil
        guard UIPrintInteractionController.isPrintingAvailable, let job = try? AirPrintJob(file) else {
            self.work.problem = L.t("issue.airPrint")
            return
        }
        self.printJob = job
        if !job.present(completion: { completed, error in
            self.printJob = nil
            if error != nil { self.work.problem = L.t("issue.airPrint") }
            else if completed { self.work.notice = L.t("export.printSent") }
        }) {
            self.printJob = nil
            self.work.problem = L.t("issue.airPrint")
        }
    }

    private func shareFile(_ file: ExportedFile) {
        do {
            let url = try file.temporaryURL()
            self.sharingFolder = url.deletingLastPathComponent()
            self.shareItems = [url]
            self.panel = .sharing
        } catch {
            self.work.problem = L.t("issue.save")
        }
    }

    private func shareCard(milestone: Bool) {
        let renderer = ImageRenderer(content: ShareCard(milestone: milestone))
        renderer.scale = 3
        guard let image = renderer.uiImage else { return }
        self.shareItems = [image, StoreLink.copy(L.t("share.copy"))]
        self.milestonePresented = milestone
        self.panel = .sharing
    }
}
