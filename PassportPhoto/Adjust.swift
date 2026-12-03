import SwiftUI
import UniformTypeIdentifiers

struct Adjust: View {
    @ObservedObject var work: Workspace
    let photo: ProjectPhoto
    let spec: () -> Void
    let inspect: () -> Void
    let retake: () -> Void
    let shareOutfit: (ExportedFile) -> Void

    @State private var editing = false
    @State private var guides = true
    @GestureState private var drag = CGSize.zero
    @GestureState private var magnification: CGFloat = 1

    private var crop: CGRect { self.photo.crop }
    private var extent: CGRect { self.photo.source.extent }

    var body: some View {
        VStack(spacing: 12) {
            self.preview
            if !self.work.standard.preservesFile {
                self.controls
                PortraitTools(work: self.work, photo: self.photo, shareOutfit: self.shareOutfit)
            }
            SectionLabel(title: L.t("adjust.checks"), detail: self.work.standard.sizeLabel)
            self.checklist
            if self.photo.analysis.faceCount != 1 {
                MessageCard(message: L.t(self.photo.analysis.faceCount > 1 ? "adjust.multiple" : "adjust.lowConfidence"),
                            warning: true)
            } else if !self.photo.analysis.reliableTop {
                Label(L.t("adjust.lowConfidence"), systemImage: "info.circle")
                    .font(.footnote).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            }
            if self.work.standard.preservesFile && !self.photo.input.isSuitableOriginal(for: self.work.standard) {
                MessageCard(message: L.t("adjust.originalIssue"), warning: true)
            }
            HStack(spacing: 8) {
                self.requirements
                self.photoActions
            }
            Text(L.t("adjust.disclaimer")).font(.caption).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
    }

    private var preview: some View {
        GeometryReader { geometry in
            let bounds = geometry.size
            let ratio = self.crop.width / self.crop.height
            let targetWidth = min(bounds.width - 18, bounds.height * ratio)
            let targetHeight = targetWidth / ratio
            let display = CGSize(width: targetWidth, height: targetHeight)
            let shown = self.edited(drag: self.drag, factor: self.magnification, display: display)
            let scaleX = targetWidth / shown.width
            let scaleY = targetHeight / shown.height
            ZStack {
                Image(decorative: self.photo.preview, scale: 1)
                    .resizable()
                    .frame(width: self.extent.width * scaleX, height: self.extent.height * scaleY)
                    .position(x: (self.extent.midX - shown.minX) * scaleX,
                              y: (shown.maxY - self.extent.midY) * scaleY)
                    .accessibilityHidden(true)
                if self.guides && !self.work.standard.preservesFile {
                    let fromBottom = self.work.standard.eyeFromBottom?.midpoint ?? 0.60
                    let height = self.work.standard.head?.midpoint ?? 0.63
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: targetHeight * (1 - fromBottom)))
                        path.addLine(to: CGPoint(x: targetWidth, y: targetHeight * (1 - fromBottom)))
                    }
                    .stroke(Theme.positive.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .accessibilityHidden(true)
                    Path { path in
                        let x = targetWidth * 0.11
                        let y = targetHeight * 0.11
                        path.move(to: CGPoint(x: x + 6, y: y))
                        path.addLine(to: CGPoint(x: x, y: y))
                        path.addLine(to: CGPoint(x: x, y: y + height * targetHeight))
                        path.addLine(to: CGPoint(x: x + 6, y: y + height * targetHeight))
                    }
                    .stroke(Theme.positive.opacity(0.75), lineWidth: 1)
                    .accessibilityHidden(true)
                }
            }
            .frame(width: targetWidth, height: targetHeight)
            .clipped()
            .overlay { Rectangle().strokeBorder(Theme.navy.opacity(0.17)) }
            .contentShape(Rectangle())
            .gesture(self.pan(display), including: self.editing ? .all : .none)
            .simultaneousGesture(self.zoom(display), including: self.editing ? .all : .none)
            .accessibilityLabel(L.t("adjust.preview"))
            .accessibilityIdentifier("adjust.preview")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 219)
        .padding(11)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 17))
    }

    private func edited(drag: CGSize, factor: CGFloat, display: CGSize) -> CGRect {
        let crop = self.crop
        if drag == .zero && factor == 1 { return crop }
        let target = crop.height / max(0.25, factor)
        let height = min(self.photo.initial.height * 1.7, max(self.photo.initial.height * 0.35, target))
        let pixelScale = crop.width / max(1, display.width)
        return Framing.rect(extent: self.photo.rotation.safeArea,
                            center: CGPoint(x: crop.midX - drag.width * pixelScale, y: crop.midY + drag.height * pixelScale),
                            height: height, ratio: crop.width / crop.height)
    }

    private func pan(_ display: CGSize) -> some Gesture {
        DragGesture()
            .updating(self.$drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                self.work.setCrop(self.edited(drag: value.translation, factor: 1, display: display))
            }
    }

    private func zoom(_ display: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating(self.$magnification) { value, state, _ in state = value.magnification }
            .onEnded { value in
                self.work.setCrop(self.edited(drag: .zero, factor: value.magnification, display: display))
            }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    self.work.setCrop(self.photo.initial)
                    self.editing = false
                } label: { Chip(title: L.t("adjust.auto"), selected: !self.editing) }
                .buttonStyle(.plain).accessibilityIdentifier("adjust.auto")
                Button {
                    self.editing.toggle()
                } label: { Chip(title: L.t("adjust.manual"), selected: self.editing) }
                .buttonStyle(.plain).accessibilityIdentifier("adjust.manual")
                if self.work.allowedBackgrounds.count > 1 {
                    Menu {
                        ForEach(self.work.allowedBackgrounds) { color in
                            Button(color.label) { Task { await self.work.replace(color) } }
                                .accessibilityIdentifier("backdrop." + color.rawValue)
                        }
                    } label: { Chip(title: self.photo.renderedBackdrop.label) }
                    .accessibilityIdentifier("adjust.background")
                } else {
                    Chip(title: Backdrop.original.label)
                }
            }
            if self.editing {
                Text(L.t("adjust.gestures")).font(.caption).foregroundStyle(Theme.muted)
                HStack(spacing: 8) {
                    Button { self.guides.toggle() } label: {
                        Chip(title: L.t("adjust.guides"), selected: self.guides)
                    }.buttonStyle(.plain).accessibilityIdentifier("adjust.guides")
                    Button { self.scaleBy(0.92) } label: { Chip(title: L.t("adjust.zoomIn")) }
                        .buttonStyle(.plain).accessibilityIdentifier("adjust.zoomIn")
                    Button { self.scaleBy(1.08) } label: { Chip(title: L.t("adjust.zoomOut")) }
                        .buttonStyle(.plain).accessibilityIdentifier("adjust.zoomOut")
                }
            }
        }
    }

    private func scaleBy(_ factor: CGFloat) {
        self.work.setCrop(self.edited(drag: .zero, factor: 1 / factor, display: CGSize(width: 1, height: 1)))
    }

    private var checklist: some View {
        let crop = self.work.standard.preservesFile ? self.extent : self.crop
        let checks = self.photo.analysis.checks(crop: crop, extent: self.extent, standard: self.work.standard,
                                                backdrop: self.photo.renderedBackdrop)
        return VStack(spacing: 0) {
            ForEach(checks) { result in
                let needsReview = result.id == "position" && self.photo.analysis.faceCount == 1
                    && !self.photo.analysis.reliableTop
                let status = result.passed ? "check.pass" : needsReview ? "check.review" : "check.warning"
                HStack(spacing: 8) {
                    Stamp(icon: result.icon, tint: result.passed ? Theme.sky.opacity(0.39) : needsReview ? Theme.panel : Theme.warm)
                    Text(L.t("check." + result.id)).font(.subheadline)
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(L.t(status)).font(.caption.weight(.semibold))
                            .foregroundStyle(result.passed ? Theme.positive : needsReview ? Theme.muted
                                             : Color(red: 0.57, green: 0.13, blue: 0.19))
                        if let detail = result.detail { Text(detail).font(.caption2).foregroundStyle(Theme.muted) }
                    }
                }
                .padding(.vertical, 3)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("check." + result.id)
                if result.id != checks.last?.id { Divider() }
            }
        }
        .card(padding: 9)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("adjust.checks")
    }

    private var photoActions: some View {
        Menu {
            if !self.work.standard.preservesFile {
                Button(L.t("adjust.inspect"), action: self.inspect)
                    .accessibilityIdentifier("adjust.inspect")
            }
            Button(L.t("adjust.replace"), action: self.retake)
                .accessibilityIdentifier("adjust.replace")
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.navy)
                .frame(width: 44, height: 44)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(L.t("adjust.photoActions"))
        .accessibilityIdentifier("adjust.photoActions")
    }

    private var requirements: some View {
        let us = self.work.standard.id.hasPrefix("us")
        let hint: String? = us && self.work.screenshots ? nil : L.t(us ? "adjust.us" : "adjust.glareHint")
        return Button(action: self.spec) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle").accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    if let hint {
                        Text(hint).font(.caption).accessibilityIdentifier("adjust.requirementsHint")
                    }
                    Text(L.t("adjust.requirements")).font(.caption.weight(.semibold)).underline()
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(9)
            .foregroundStyle(Theme.navy)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("adjust.requirements")
    }
}

private struct PortraitTools: View {
    @ObservedObject var work: Workspace
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showRotation = false
    @State private var pendingAngle: Double?
    @State private var importOutfit = false
    let photo: ProjectPhoto
    let shareOutfit: (ExportedFile) -> Void

    var body: some View {
        let tiles = self.typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        VStack(spacing: 8) {
            tiles {
                Button { self.showRotation.toggle() } label: {
                    self.tile("portrait.rotate", icon: "rotate.right", active: self.photo.edits.angle != 0 || self.showRotation)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("portrait.rotate")
                .accessibilityValue(L.f("portrait.angle", self.photo.edits.angle))
                if self.work.standard.allowsPortraitStyling {
                    self.beauty
                    self.outfit
                }
            }
            if self.showRotation { self.rotation }
            if self.photo.edits.outfit != .original, self.photo.analysis.head != nil { self.collar }
            if self.work.standard.allowsPortraitStyling && self.photo.analysis.faceCount != 1 {
                Text(L.t("portrait.oneFace")).font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .fileImporter(isPresented: self.$importOutfit, allowedContentTypes: [.png]) { result in
            switch result {
            case let .success(url): Task { await self.work.importOutfit(from: url) }
            case let .failure(issue): self.work.problem = issue.localizedDescription
            }
        }
    }

    private var beauty: some View {
        Menu {
            ForEach(Beauty.allCases) { level in
                Button {
                    Task { await self.work.editPortrait { $0.beauty = level } }
                } label: {
                    if level == self.photo.edits.beauty { Label(level.label, systemImage: "checkmark") }
                    else { Text(level.label) }
                }
                .accessibilityIdentifier("beauty." + level.rawValue)
            }
        } label: { self.tile("portrait.beauty", icon: "wand.and.stars", active: self.photo.edits.beauty != .off) }
        .accessibilityValue(self.photo.edits.beauty.label)
        .accessibilityIdentifier("portrait.beauty")
        .disabled(self.photo.analysis.faceBounds == nil)
    }

    private var outfit: some View {
        Menu {
            ForEach(Outfit.allCases.filter { $0 != .custom || self.work.customOutfitPNG != nil || self.photo.edits.outfitPNG != nil }) { style in
                Button {
                    Task {
                        let custom = self.photo.edits.outfitPNG ?? self.work.customOutfitPNG
                        await self.work.editPortrait {
                            if $0.outfit != style { $0.outfitOffset = 0 }
                            $0.outfit = style
                            $0.outfitPNG = style == .custom ? custom : nil
                        }
                    }
                } label: {
                    if style == self.photo.edits.outfit { Label(style.label, systemImage: "checkmark") }
                    else { Text(style.label) }
                }
                .accessibilityIdentifier("outfit." + style.rawValue)
            }
            Section {
                Button { self.importOutfit = true } label: {
                    Label(L.t("outfit.import"), systemImage: "square.and.arrow.down")
                }
                .accessibilityIdentifier("outfit.import")
            } header: {
                Text(L.t("outfit.pngHint"))
            }
        } label: { self.tile("portrait.outfit", icon: "tshirt", active: self.photo.edits.outfit != .original) }
        .accessibilityValue(self.photo.edits.outfit.label)
        .accessibilityIdentifier("portrait.outfit")
        .disabled(self.photo.analysis.head == nil)
    }

    private var rotation: some View {
        let angle = self.photo.edits.angle
        let fine = Binding(get: { self.pendingAngle ?? Double(self.photo.edits.fineAngle) },
                           set: { self.pendingAngle = $0 })
        return VStack(spacing: 6) {
            HStack {
                Text(L.t("portrait.straighten")).font(.footnote.weight(.semibold))
                Spacer()
                Text(L.f("portrait.angle", self.photo.edits.quarterAngle + Int(fine.wrappedValue)))
                    .font(.footnote.monospacedDigit())
                    .accessibilityIdentifier("portrait.angle")
            }
            Slider(value: fine, in: -15...15, step: 1) { moving in
                guard !moving else { return }
                self.setAngle(self.photo.edits.quarterAngle + Int(fine.wrappedValue))
            }
            .accessibilityLabel(L.t("portrait.straighten"))
            .accessibilityValue(L.f("portrait.angle", Int(fine.wrappedValue)))
            .accessibilityAdjustableAction { direction in
                let current = self.photo.edits.fineAngle
                let next: Int
                switch direction {
                case .increment: next = min(15, current + 1)
                case .decrement: next = max(-15, current - 1)
                @unknown default: return
                }
                self.setAngle(self.photo.edits.quarterAngle + next)
            }
            HStack(spacing: 6) {
                self.toolButton("portrait.left", icon: "rotate.left") { self.setAngle(angle - 90) }
                self.toolButton("portrait.reset", icon: "arrow.counterclockwise") { self.setAngle(0) }.disabled(angle == 0)
                self.toolButton("portrait.right", icon: "rotate.right") { self.setAngle(angle + 90) }
            }
        }
        .card(padding: 10)
    }

    private var collar: some View {
        HStack(spacing: 6) {
            Text(L.t("portrait.collar")).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            self.toolButton("portrait.collarUp", icon: "arrow.up") {
                Task { await self.work.editPortrait { $0.outfitOffset -= 1 } }
            }.disabled(self.photo.edits.outfitOffset <= -5)
            self.toolButton("portrait.collarDown", icon: "arrow.down") {
                Task { await self.work.editPortrait { $0.outfitOffset += 1 } }
            }.disabled(self.photo.edits.outfitOffset >= 5)
            if let data = self.photo.edits.outfitPNG {
                self.toolButton("outfit.share", icon: "square.and.arrow.up") {
                    self.shareOutfit(ExportedFile(data: data, type: .png, size: nil, name: "PassportPhoto-Outfit"))
                }
            }
        }
        .card(padding: 10)
    }

    private func setAngle(_ angle: Int) {
        Task {
            await self.work.editPortrait { $0.angle = angle }
            self.pendingAngle = nil
        }
    }

    private func toolButton(_ key: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.t(key))
        .accessibilityIdentifier(key)
    }

    private func tile(_ key: String, icon: String, active: Bool) -> some View {
        Label(L.t(key), systemImage: icon)
            .font(.caption.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 4)
            .foregroundStyle(Theme.navy)
            .background(active ? Theme.sky.opacity(0.43) : Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
    }
}
