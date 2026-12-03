import SwiftUI

struct Inspect: View {
    @Environment(\.displayScale) private var displayScale
    @State private var area = 0
    let photo: ProjectPhoto
    let close: () -> Void

    var body: some View {
        SheetPage(title: "adjust.inspect", close: self.close) {
            Text(L.t("inspect.hint")).font(.footnote).foregroundStyle(Theme.muted)
            HStack(spacing: 6) {
                ForEach([0, 1, 2], id: \.self) { index in
                    Button { self.area = index } label: {
                        Chip(title: L.t("inspect.area" + String(index)), selected: self.area == index)
                    }.buttonStyle(.plain).accessibilityIdentifier("inspect.area" + String(index))
                }
            }
            GeometryReader { geometry in
                let extent = self.photo.rotation.safeArea
                let side = min(extent.width, extent.height, max(1, (geometry.size.width * self.displayScale - 32) / 2))
                let head = self.photo.analysis.head
                let offset = (head?.width ?? extent.width * 0.3) * 0.46
                let x = (head?.centerX ?? extent.midX) - (self.area == 0 ? offset * 0.5 : offset)
                let y = self.area == 0 ? (head?.top ?? extent.maxY * 0.70)
                    : self.area == 1 ? (head?.eyeY ?? extent.midY) - offset * 0.26
                    : (head?.chin ?? extent.midY) - offset * 0.8
                let rect = Framing.rect(extent: extent, center: CGPoint(x: x, y: y), height: side, ratio: 1).integral
                HStack(alignment: .top, spacing: 10) {
                    self.detail(title: "inspect.original", image: try? Imaging.render(self.photo.source, rect: rect))
                    self.detail(title: "inspect.result", image: try? Imaging.render(self.photo.processed, rect: rect))
                }.frame(maxWidth: .infinity)
            }.frame(minHeight: 205)
        }
    }

    private func detail(title: String, image: CGImage?) -> some View {
        VStack(spacing: 7) {
            Text(L.t(title)).font(.caption.weight(.semibold))
            if let image {
                Image(decorative: image, scale: self.displayScale)
                    .interpolation(.none)
                    .accessibilityLabel(L.t(title))
            }
        }
    }
}
