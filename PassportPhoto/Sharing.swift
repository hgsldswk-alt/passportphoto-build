import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

enum StoreLink {
    static var url: URL? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "APP_STORE_ID") as? String,
              !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }), id.first != "0" else { return nil }
        return URL(string: "https://apps.apple.com/app/id" + id)
    }

    static func copy(_ text: String) -> String {
        guard let url = Self.url else { return text }
        return text + "\n" + url.absoluteString
    }

    static func qr() -> CGImage? {
        guard let url = Self.url else { return nil }
        let code = CIFilter.qrCodeGenerator()
        code.message = Data(url.absoluteString.utf8)
        guard let image = code.outputImage else { return nil }
        return try? Imaging.render(image.transformed(by: CGAffineTransform(scaleX: 6, y: 6)))
    }
}

struct ShareCard: View {
    let milestone: Bool
    var body: some View {
        VStack(spacing: 16) {
            Image("PassportHero").resizable().scaledToFit().frame(width: 260, height: 125)
                .accessibilityHidden(true)
            if self.milestone {
                Text("10").font(.system(size: 66, weight: .bold, design: .rounded)).foregroundStyle(Theme.navy)
            }
            Text(L.t(self.milestone ? "share.milestoneTitle" : "app.title")).font(.title2.bold())
            Text(L.t("share.cardLine")).font(.subheadline).foregroundStyle(Theme.muted)
            if let qr = StoreLink.qr() {
                Image(decorative: qr, scale: 1).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 76, height: 76).padding(6).background(.white)
            }
        }
        .multilineTextAlignment(.center)
        .padding(26)
        .frame(width: 350)
        .foregroundStyle(Theme.navy)
        .background(.white, in: RoundedRectangle(cornerRadius: 21))
        .padding(3)
        .background(LinearGradient(colors: [Theme.navy, Theme.sky], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 24))
    }
}
