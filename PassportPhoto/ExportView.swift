import PDFKit
import SwiftUI

struct ExportView: View {
    @ObservedObject var work: Workspace
    @Environment(\.dynamicTypeSize) private var typeSize
    let draft: ExportDraft
    let editLimit: () -> Void
    let save: (ExportedFile) -> Void
    let savePrint: () -> Void
    let savePDF: () -> Void
    let airPrint: (Bool) -> Void
    let shareFile: (ExportedFile) -> Void
    let shareApp: () -> Void
    let shareMilestone: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            self.digital
            if let photo = self.draft.processedPhoto { self.printOptions(photo) }
            VStack(spacing: 8) {
                ActionButton(key: self.work.standard.preservesFile ? "export.saveOriginal" : "export.saveFiles",
                             icon: "folder", id: "export.saveFiles", primary: self.work.standard.preservesFile) {
                    self.save(self.draft.digital)
                }
                if self.draft.processedPhoto != nil {
                    ActionButton(key: "export.saveAgain", icon: "square.and.arrow.down", id: "export.saveDigital", primary: false) {
                        Task { await self.work.saveToPhotos(self.draft.digital) }
                    }
                }
                if self.work.milestone {
                    ActionButton(key: "share.milestone", icon: "sparkles", id: "share.milestone",
                                 primary: false, action: self.shareMilestone)
                }
                ActionButton(key: "share.app", icon: "square.and.arrow.up", id: "share.app", primary: false, action: self.shareApp)
            }
        }
    }

    var actions: some View {
        let secondary = self.typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 7)) : AnyLayout(HStackLayout(spacing: 7))
        return VStack(spacing: 7) {
            if self.draft.processedPhoto != nil {
                ActionButton(key: "export.airPrint", icon: "printer", id: "export.airPrint") {
                    self.airPrint(false)
                }
                .disabled(self.layout.positions.isEmpty)
            }
            secondary {
                if self.draft.processedPhoto != nil {
                    ActionButton(key: "export.printSave", icon: "square.and.arrow.down", id: "export.printSave",
                                 primary: false, action: self.savePrint)
                        .disabled(self.layout.positions.isEmpty)
                }
                ActionButton(key: self.work.standard.preservesFile ? "export.shareOriginal" : "export.share",
                             icon: "square.and.arrow.up", id: "export.share", primary: self.draft.processedPhoto == nil) {
                    self.shareFile(self.draft.digital)
                }
            }
        }
    }

    private var digital: some View {
        let size = self.draft.digital.size?.label ?? ""
        let format = self.draft.digital.type.preferredFilenameExtension?.uppercased() ?? "IMAGE"
        let meta = [format, size, self.work.standard.preservesFile ? "" : "300 dpi"].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 10) {
            self.heading(self.work.standard.preservesFile ? "original.file" : "export.digital",
                         detail: meta, icon: "photo.on.rectangle", tint: Theme.panel)
            HStack(alignment: .firstTextBaseline) {
                Text(self.draft.digital.kilobytes).font(.title3.bold()).monospacedDigit()
                    .accessibilityIdentifier("export.bytes")
                Spacer(minLength: 6)
                if self.work.notice == L.t("export.saved") {
                    Text(L.t("export.saved")).font(.caption).foregroundStyle(Theme.positive)
                        .accessibilityIdentifier("status.digitalSaved")
                }
            }
            if let previous = self.draft.previousBytes, previous != self.draft.digital.data.count {
                let difference = abs(previous - self.draft.digital.data.count)
                let kb = (Double(difference) / 1_000).formatted(.number.precision(.fractionLength(1)))
                Text(L.f(previous > self.draft.digital.data.count ? "export.smaller" : "export.larger", kb))
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            if !self.work.standard.preservesFile {
                Button(action: self.editLimit) {
                    HStack {
                        Text(L.t("export.limit"))
                        Spacer()
                        Text(self.draft.limit.map { L.f("export.target", String($0)) } ?? L.t("export.unset"))
                            .fontWeight(.semibold)
                        Image(systemName: "chevron.right").font(.caption2)
                    }
                    .font(.footnote)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(Theme.panel.opacity(0.64), in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("export.limit")
            } else {
                Text(L.t("export.originalNote")).font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var layout: PrintLayout {
        PrintLayout(paper: self.work.paper, width: self.work.standard.width, height: self.work.standard.height)
    }

    private func printOptions(_ photo: CGImage) -> some View {
        let layout = self.layout
        let paper = layout.paper
        return VStack(alignment: .leading, spacing: 8) {
            self.heading("export.print", detail: L.f("export.onePhoto", self.work.standard.metricLabel),
                         icon: "printer", tint: Theme.sky.opacity(0.45))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(Paper.allCases) { type in
                        Button { self.work.paper = type } label: { Chip(title: type.label, selected: type == paper) }
                            .buttonStyle(.plain).accessibilityAddTraits(type == paper ? .isSelected : [])
                            .accessibilityIdentifier("paper." + type.rawValue)
                    }
                }
            }
            if layout.positions.isEmpty {
                MessageCard(message: L.t("issue.print"), warning: true)
            } else {
                Canvas { context, size in
                    context.withCGContext { cg in
                        cg.translateBy(x: 0, y: size.height)
                        cg.scaleBy(x: 1, y: -1)
                        layout.draw(onto: cg, photo: photo, scale: size.width / paper.width, raster: false,
                                    ruler: self.work.printerRuler)
                    }
                }
                .aspectRatio(paper.width / paper.height, contentMode: .fit)
                .frame(maxWidth: 266)
                .shadow(color: Theme.navy.opacity(0.15), radius: 3, y: 2)
                .padding(10)
                .frame(maxWidth: .infinity)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel(L.t("export.print"))
                .accessibilityIdentifier("export.layout")
                Text(L.f(layout.positions.count == 1 ? "export.oneCount" : "export.count",
                         String(layout.positions.count), paper.pixels.label) + " · 300 dpi")
                    .font(.caption).foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("export.printCount")
            }
            Text("\(L.millimeters(paper.width)) × \(L.millimeters(paper.height)) mm · " + L.t("export.actual"))
                .font(.caption).foregroundStyle(Theme.muted)
            Text(L.t("export.airPrintHint")).font(.caption).foregroundStyle(Theme.muted)
            HStack(spacing: 7) {
                Button { self.work.printerRuler.toggle() } label: {
                    Chip(title: L.t("export.ruler"), selected: self.work.printerRuler)
                }.buttonStyle(.plain).accessibilityIdentifier("export.ruler")
                Button(action: self.savePDF) { Chip(title: L.t("export.pdf")) }
                    .buttonStyle(.plain).accessibilityIdentifier("export.pdf")
                    .disabled(layout.positions.isEmpty)
            }
            ActionButton(key: "export.airPrintOne", icon: "printer", id: "export.airPrintOne", primary: false) {
                self.airPrint(true)
            }
            .disabled(layout.positions.isEmpty)
        }.card()
    }

    private func heading(_ title: String, detail: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 9) {
            Stamp(icon: icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t(title)).font(.headline).accessibilityAddTraits(.isHeader)
                Text(detail).font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }
}

struct PrintPDFPreview: View {
    let file: ExportedFile
    let paper: Paper
    let standard: Standard

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Self.Document(data: self.file.data)
                .accessibilityIdentifier("export.pdfDocument")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(L.f("export.onePhoto", self.standard.metricLabel)).font(.subheadline.weight(.semibold))
            Text("\(L.millimeters(self.paper.width)) × \(L.millimeters(self.paper.height)) mm · "
                 + L.t("export.actual"))
                .font(.caption).foregroundStyle(Theme.muted)
                .accessibilityIdentifier("export.pdfDimensions")
        }
        .card()
    }

    private struct Document: UIViewRepresentable {
        let data: Data

        func makeUIView(context: Context) -> PDFView {
            let view = PDFView()
            view.backgroundColor = UIColor(Theme.panel)
            view.displayMode = .singlePage
            view.document = PDFDocument(data: self.data)
            view.autoScales = true
            return view
        }

        func updateUIView(_ view: PDFView, context: Context) {}
    }
}
