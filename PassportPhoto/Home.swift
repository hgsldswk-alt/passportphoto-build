import PhotosUI
import SwiftUI

struct Home: View {
    @ObservedObject var work: Workspace
    @Binding var selection: PhotosPickerItem?
    let selectType: (String) -> Void
    let showSpec: () -> Void
    let openRecent: () -> Void
    let openSampleRecent: (RecentProject) -> Void
    let camera: () -> Void
    let openSeed: () -> Void
    let importFile: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(spacing: 15) {
            self.hero
            SectionLabel(title: L.t("home.types"), detail: L.t("home.remember"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: self.textSize.isAccessibilitySize ? 1 : 2),
                      spacing: 8) {
                self.tile("us", code: "US", tint: Theme.panel, standard: Standard.all.first { $0.id == "usPaper" })
                self.tile("jpPassport", code: "JP", tint: Theme.coral.opacity(0.14), standard: Standard.all.first { $0.id == "jpPassport" })
                self.tile("china", code: "CN", tint: Theme.warm, standard: Standard.all.first { $0.id == "cnPassport" })
                self.tile("schengen", code: "EU", tint: Theme.panel, standard: Standard.all.first { $0.id == "schengen" })
                self.tile("jpResume", code: "CV", tint: Theme.sky.opacity(0.46), standard: Standard.all.first { $0.id == "jpResume" })
                self.tile("custom", code: "+", tint: Theme.sky.opacity(0.35), standard: nil)
            }
            self.specCard
            if !self.work.screenshotRecents.isEmpty { self.sampleRecents }
        }
    }

    var actions: some View {
        VStack(spacing: 7) {
            ActionButton(key: "home.camera", icon: "camera", id: "home.camera", action: self.camera)
            if self.work.seed {
                ActionButton(key: "home.photos", icon: "photo.on.rectangle", id: "home.photos", primary: false,
                             action: self.openSeed)
            } else {
                PhotosPicker(selection: self.$selection, matching: .images, preferredItemEncoding: .current) {
                    ActionLabel(key: "home.photos", icon: "photo.on.rectangle", primary: false)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.photos")
            }
            Button(action: self.importFile) {
                Label(L.t("home.files"), systemImage: "folder")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.files")
        }
    }

    private var hero: some View {
        VStack(spacing: 6) {
            Image("PassportHero").resizable().scaledToFit().frame(maxWidth: 235, maxHeight: 108)
                .accessibilityHidden(true)
            Text(L.t("home.hero")).font(.title3.bold())
            Text(L.t("home.sub")).font(.footnote).foregroundStyle(Theme.muted)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [.white, Color(red: 0.93, green: 0.97, blue: 0.99)],
                                   startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: Theme.navy.opacity(0.08), radius: 10, x: 0, y: 4)
    }

    private func tile(_ id: String, code: String, tint: Color, standard: Standard?) -> some View {
        let current = self.work.standard
        let selected = current.id == id || (id == "us" && current.id.hasPrefix("us"))
            || (id == "china" && current.id.hasPrefix("cn"))
            || (id == "jpPassport" && ["jpMyna", "jpORR"].contains(current.id))
        let caption = selected ? current.sizeLabel : (standard?.sizeLabel ?? L.t("home.units"))
        return Button {
            self.selectType(id)
        } label: {
            HStack(spacing: 7) {
                Stamp(code: code, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(selected && id != "custom" ? current.label : L.t("preset." + id))
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(caption).font(.caption2).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill").font(.caption2).accessibilityHidden(true) }
            }
            .padding(8)
            .frame(minHeight: 57)
            .background(selected ? Theme.sky.opacity(0.18) : .white, in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? Theme.positive.opacity(0.7) : .clear)
            }
            .shadow(color: Theme.navy.opacity(0.07), radius: 7, x: 0, y: 3)
            .contentShape(RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("preset." + id)
    }

    private var specCard: some View {
        let recent = self.work.recent
        let item = recent ?? self.work.standard
        return Button(action: recent == nil ? self.showSpec : self.openRecent) {
            HStack(spacing: 9) {
                Stamp(icon: recent == nil ? "ruler" : "clock.arrow.circlepath")
                VStack(alignment: .leading, spacing: 3) {
                    Text(L.t(recent == nil ? "home.active" : "home.recent")).font(.subheadline.weight(.semibold))
                    Text(item.label + " · " + item.sizeLabel).font(.caption).foregroundStyle(Theme.muted)
                    if recent == nil, let limit = self.work.defaultLimit {
                        Text(L.f("export.target", String(limit))).font(.caption2).foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(recent == nil ? "home.spec" : "home.recent")
    }

    private var sampleRecents: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L.t("home.recentRecords")).font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            ForEach(self.work.screenshotRecents, id: \.id) { recent in
                Button {
                    self.openSampleRecent(recent)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath").accessibilityHidden(true)
                        Text(recent.standard.label).font(.subheadline)
                        Spacer(minLength: 4)
                        Text(recent.standard.sizeLabel).font(.caption).foregroundStyle(Theme.muted)
                        Image(systemName: "chevron.right").font(.caption2).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.sampleRecent." + recent.standard.id)
                if recent.id != self.work.screenshotRecents.last?.id { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 8)
    }
}
