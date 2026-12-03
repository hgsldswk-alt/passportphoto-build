import SwiftUI

enum Theme {
    static let navy = Color(red: 29 / 255, green: 53 / 255, blue: 87 / 255)
    static let sky = Color(red: 168 / 255, green: 218 / 255, blue: 220 / 255)
    static let coral = Color(red: 230 / 255, green: 57 / 255, blue: 70 / 255)
    static let background = Color(red: 0.95, green: 0.97, blue: 0.99)
    static let panel = Color(red: 0.90, green: 0.93, blue: 0.97)
    static let muted = Color(red: 0.34, green: 0.41, blue: 0.48)
    static let positive = Color(red: 0.15, green: 0.37, blue: 0.36)
    static let warm = Color(red: 0.96, green: 0.90, blue: 0.79)
}

extension View {
    func card(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .background(.white, in: RoundedRectangle(cornerRadius: 17))
            .shadow(color: Theme.navy.opacity(0.075), radius: 10, x: 0, y: 4)
    }
}

struct ActionLabel: View {
    let key: String
    let icon: String
    var primary = true
    var body: some View {
        Label(L.t(self.key), systemImage: self.icon)
            .font(.headline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 8)
            .foregroundStyle(self.primary ? .white : Theme.navy)
            .background(self.primary ? Theme.navy : Theme.sky.opacity(0.42),
                        in: RoundedRectangle(cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct ActionButton: View {
    let key: String
    let icon: String
    let id: String
    var primary = true
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            ActionLabel(key: self.key, icon: self.icon, primary: self.primary)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(self.id)
    }
}

struct Chip: View {
    let title: String
    var selected = false
    var body: some View {
        Text(self.title)
            .font(.caption.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 5)
            .foregroundStyle(Theme.navy)
            .background(self.selected ? Theme.sky.opacity(0.43) : .white,
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10).strokeBorder(
                    self.selected ? Theme.positive.opacity(0.44) : Theme.navy.opacity(0.12)
                )
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct Stamp: View {
    var code: String? = nil
    var icon: String = "photo"
    var tint: Color = Theme.sky.opacity(0.5)

    var body: some View {
        Group {
            if let code = self.code { Text(code).font(.caption.bold()) }
            else { Image(systemName: self.icon).font(.subheadline.weight(.semibold)) }
        }
        .frame(width: 36, height: 36)
        .foregroundStyle(Theme.navy)
        .background(self.tint, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }
}

struct SectionLabel: View {
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(self.title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 6)
            Text(self.detail).font(.caption).foregroundStyle(Theme.muted)
        }
    }
}

struct Header: View {
    let title: String
    var detail: String? = nil
    var detailPill = false
    var back: (() -> Void)? = nil
    var settings: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let back = self.back {
                self.iconButton("chevron.left", key: "nav.back", id: "nav.back", action: back)
            }
            Text(L.t(self.title))
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(self.title)
            Spacer(minLength: 0)
            if let detail = self.detail {
                Text(detail).font(.caption.weight(self.detailPill ? .semibold : .regular))
                    .foregroundStyle(self.detailPill ? Theme.navy : Theme.muted)
                    .padding(.horizontal, self.detailPill ? 8 : 0)
                    .padding(.vertical, 4)
                    .background(self.detailPill ? Theme.sky.opacity(0.46) : .clear, in: Capsule())
            }
            if let settings = self.settings {
                self.iconButton("gearshape", key: "settings.title", id: "settings.open", action: settings)
            }
        }.frame(minHeight: 44)
    }

    private func iconButton(_ icon: String, key: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(.white, in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.t(key))
        .accessibilityIdentifier(id)
    }
}

struct MessageCard: View {
    let message: String
    let warning: Bool

    var body: some View {
        Label(self.message, systemImage: self.warning ? "exclamationmark.circle" : "checkmark.circle")
            .font(.footnote)
            .foregroundStyle(self.warning ? Color(red: 0.57, green: 0.13, blue: 0.19) : Theme.positive)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(self.warning ? Theme.coral.opacity(0.10) : Theme.sky.opacity(0.32),
                        in: RoundedRectangle(cornerRadius: 10))
            .accessibilityIdentifier(self.warning ? "status.error" : "status.success")
    }
}
