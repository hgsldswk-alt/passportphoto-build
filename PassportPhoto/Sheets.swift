import SwiftUI

struct SheetPage<Content: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(L.t(self.title)).font(.title2.bold())
                    Spacer()
                    Button(action: self.close) {
                        Text(L.t("nav.done"))
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("sheet.done")
                }
                self.content
            }
            .padding(18)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.navy)
    }
}

struct SettingsPage: View {
    @ObservedObject var work: Workspace
    let version: String
    let close: () -> Void

    var body: some View {
        SheetPage(title: "settings.title", close: self.close) {
            if let problem = self.work.problem { MessageCard(message: problem, warning: true) }
            if let url = self.feedbackURL {
                Link(destination: url) {
                    HStack(spacing: 10) {
                        Stamp(icon: "envelope")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L.t("settings.feedback")).font(.headline)
                            Text("2522855586@qq.com").font(.footnote).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .card()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("settings.feedback")
            }
            Text(L.f("settings.version", self.version)).font(.footnote).foregroundStyle(Theme.muted)
            if self.work.recent != nil {
                ActionButton(key: "settings.remove", icon: "trash", id: "settings.remove", primary: false) {
                    self.work.removeRecent()
                }
            }
        }
    }

    private var feedbackURL: URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "2522855586@qq.com"
        components.queryItems = [URLQueryItem(name: "subject", value: "Passport Photo \(self.version) Feedback")]
        return components.url
    }
}

struct SpecPage: View {
    let standard: Standard
    let close: () -> Void

    var body: some View {
        SheetPage(title: "adjust.requirements", close: self.close) {
            VStack(alignment: .leading, spacing: 8) {
                Text(self.standard.label).font(.headline)
                Text(L.t("issuer." + self.standard.issuer) + " · " + L.t("channel." + self.standard.channel))
                    .font(.footnote).foregroundStyle(Theme.muted)
                if !self.standard.preservesFile {
                    Text(self.standard.metricLabel + " · " + self.standard.pixels.label + " · 300 dpi").font(.subheadline)
                }
                if let head = self.standard.head {
                    Text(L.f("spec.head", Self.interval(head))).font(.footnote)
                }
                if let eye = self.standard.eyeFromBottom {
                    Text(L.f("spec.eye", Self.interval(eye))).font(.footnote)
                }
                if let top = self.standard.topMM {
                    Text(L.f("spec.top", Self.millimeterInterval(top))).font(.footnote)
                }
                if let width = self.standard.headWidthMM {
                    Text(L.f("spec.width", Self.millimeterInterval(width))).font(.footnote)
                }
                if let minimum = self.standard.chinMinimumMM {
                    Text(L.f("spec.chin", L.millimeters(minimum))).font(.footnote)
                }
                if let maximum = self.standard.maxKB {
                    let ceiling = L.f("export.target", String(maximum))
                    let size = self.standard.minKB.map { "\($0) KB – \(maximum) KB" } ?? ceiling
                    Text(size).font(.footnote)
                }
                Text(L.t("rule." + self.standard.id)).font(.footnote).foregroundStyle(Theme.muted)
                Text(L.f("spec.checked", self.standard.checked)).font(.caption).foregroundStyle(Theme.muted)
            }.frame(maxWidth: .infinity, alignment: .leading).card()
            ForEach(self.standard.sources) { item in
                Link(destination: item.url) {
                    HStack(spacing: 10) {
                        Stamp(icon: "link")
                        VStack(alignment: .leading) {
                            Text(item.name).font(.subheadline.weight(.semibold))
                            Text(item.published ?? L.t("spec.undated")).font(.caption).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.caption).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .card()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("spec.link." + String(self.standard.sources.firstIndex(of: item) ?? 0))
            }
            Text(L.t("adjust.disclaimer")).font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private static func millimeterInterval(_ interval: Interval) -> String {
        L.millimeters(interval.min) + " – " + L.millimeters(interval.max) + " mm"
    }

    private static func interval(_ range: Interval) -> String {
        func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0...1))) }
        return percent(range.min) + " – " + percent(range.max)
    }
}

struct LimitPage: View {
    @State var value: String
    let maximum: Int?
    let current: String
    let close: () -> Void
    let apply: (String) -> Void

    var body: some View {
        SheetPage(title: "export.limit", close: self.close) {
            Text(L.f("export.currentSize", self.current)).font(.subheadline)
            Text(L.t(self.maximum == nil ? "export.limitHint" : "export.requiredLimit"))
                .font(.footnote).foregroundStyle(Theme.muted)
            TextField(L.t("export.limit"), text: self.$value)
                .keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("limit.value")
            ActionButton(key: "export.generate", icon: "arrow.clockwise", id: "limit.apply") { self.apply(self.value) }
            if self.maximum == nil {
                ActionButton(key: "export.clear", icon: "xmark.circle", id: "limit.clear", primary: false) { self.apply("") }
            }
        }
    }
}

struct CustomPage: View {
    @State var width: String
    @State var height: String
    @State var head: String
    @State var color: Backdrop
    @State var pixels: Bool
    @State private var token = ""
    @State private var preview: PhotoRule?
    @FocusState private var editingToken: Bool
    @State private var message: String?
    let close: () -> Void
    let apply: (PhotoRule, PixelSize?) -> Void
    let share: (String) -> Void

    var body: some View {
        SheetPage(title: "preset.custom", close: self.close) {
            HStack(spacing: 8) {
                Button { self.changeUnits(to: false) } label: { Chip(title: "mm", selected: !self.pixels) }
                    .buttonStyle(.plain).accessibilityIdentifier("custom.mm")
                Button { self.changeUnits(to: true) } label: { Chip(title: "px", selected: self.pixels) }
                    .buttonStyle(.plain).accessibilityIdentifier("custom.px")
            }
            self.field("custom.width", value: self.$width, keyboard: self.pixels ? .numberPad : .decimalPad)
            self.field("custom.height", value: self.$height, keyboard: self.pixels ? .numberPad : .decimalPad)
            self.field("custom.head", value: self.$head, keyboard: .numberPad)
            Menu {
                ForEach(Backdrop.allCases) { shade in
                    Button(shade.label) { self.color = shade }.accessibilityIdentifier("custom.color." + shade.rawValue)
                }
            } label: { Chip(title: self.color.label) }
            .accessibilityIdentifier("custom.color")
            if self.pixels, let size = try? self.read().0.standard.metricLabel {
                Text(size + " · 300 dpi").font(.footnote).foregroundStyle(Theme.muted)
            }
            ActionButton(key: "custom.apply", icon: "checkmark", id: "custom.apply") {
                self.perform {
                    let (rule, size) = try self.read()
                    self.apply(rule, size)
                }
            }
            HStack(spacing: 8) {
                Button {
                    self.perform {
                        let (rule, _) = try self.read()
                        UIPasteboard.general.string = rule.token
                        self.message = L.t("custom.copied")
                    }
                } label: { Chip(title: L.t("custom.copy")) }
                .buttonStyle(.plain).accessibilityIdentifier("custom.copy")
                Button {
                    self.perform {
                        let (rule, _) = try self.read()
                        self.share(rule.token)
                    }
                } label: { Chip(title: L.t("custom.share")) }
                .buttonStyle(.plain).accessibilityIdentifier("custom.share")
            }
            TextField(L.t("custom.token"), text: self.$token)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .textFieldStyle(.roundedBorder).focused(self.$editingToken).accessibilityIdentifier("custom.token")
                .onChange(of: self.token) { _, _ in self.preview = nil }
                .submitLabel(.done)
                .onSubmit {
                    self.editingToken = false
                    self.perform { self.preview = try PhotoRule(self.token) }
                }
            ActionButton(key: "custom.preview", icon: "doc.text.magnifyingglass", id: "custom.preview", primary: false) {
                self.editingToken = false
                self.perform { self.preview = try PhotoRule(self.token) }
            }
            if let preview = self.preview {
                Text(preview.standard.metricLabel + " · \(preview.head)% · " + preview.color.label)
                    .font(.subheadline).accessibilityIdentifier("custom.previewResult")
                ActionButton(key: "custom.import", icon: "arrow.down.doc", id: "custom.import") {
                    self.apply(preview, nil)
                }
            }
            if let message = self.message { Text(message).font(.footnote).accessibilityIdentifier("custom.message") }
        }
    }

    private func field(_ title: String, value: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L.t(title)).font(.footnote.weight(.semibold))
            TextField(L.t(title), text: value).keyboardType(keyboard).textFieldStyle(.roundedBorder)
                .accessibilityIdentifier(title)
        }
    }

    private func parse(_ text: String) -> Double? {
        if let numeric = Double(text), numeric.isFinite { return numeric }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        guard let number = formatter.number(from: text)?.doubleValue, number.isFinite else { return nil }
        return number
    }

    private func changeUnits(to pixels: Bool) {
        guard self.pixels != pixels else { return }
        if let width = self.parse(self.width), let height = self.parse(self.height),
           (0...10_000).contains(width), (0...10_000).contains(height) {
            if pixels {
                self.width = String(Standard.pixels(width))
                self.height = String(Standard.pixels(height))
            } else {
                self.width = L.millimeters(width * 25.4 / 300)
                self.height = L.millimeters(height * 25.4 / 300)
            }
        }
        self.pixels = pixels
    }

    private func read() throws -> (PhotoRule, PixelSize?) {
        guard let width = self.parse(self.width), let height = self.parse(self.height),
              let head = Int(self.head) else { throw PhotoIssue.dimensions }
        if self.pixels {
            guard (118...1772).contains(width), (118...1772).contains(height),
                  width.rounded() == width, height.rounded() == height else { throw PhotoIssue.dimensions }
            let w = min(150, max(10, width * 25.4 / 300))
            let h = min(150, max(10, height * 25.4 / 300))
            return (try PhotoRule(width: w, height: h, head: head, color: self.color),
                    PixelSize(width: Int(width), height: Int(height)))
        }
        return (try PhotoRule(width: width, height: height, head: head, color: self.color), nil)
    }

    private func perform(_ action: () throws -> Void) {
        self.message = nil
        do { try action() } catch { self.message = error.localizedDescription }
    }
}
