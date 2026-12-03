import UIKit

struct PrintPage {
    let document: CGPDFDocument
    let page: CGPDFPage

    init(_ file: ExportedFile) throws {
        guard let provider = CGDataProvider(data: file.data as CFData),
              let document = CGPDFDocument(provider), let page = document.page(at: 1) else { throw PhotoIssue.print }
        self.document = document
        self.page = page
    }

    var media: CGRect { self.page.getBoxRect(.mediaBox) }

    func placement(on paper: CGRect) -> CGRect {
        CGRect(x: paper.midX - self.media.width / 2, y: paper.midY - self.media.height / 2,
               width: self.media.width, height: self.media.height)
    }
}

@MainActor
final class AirPrintJob: UIPrintPageRenderer, UIPrintInteractionControllerDelegate {
    private let source: PrintPage

    init(_ file: ExportedFile) throws {
        self.source = try PrintPage(file)
        super.init()
    }

    override var numberOfPages: Int { 1 }

    func present(completion: @escaping (Bool, Error?) -> Void) -> Bool {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = L.t("app.title")
        info.outputType = .photo
        info.orientation = .landscape
        controller.printInfo = info
        controller.delegate = self
        controller.printPageRenderer = self
        controller.showsPageRange = false
        let presented = controller.present(animated: true) { controller, completed, error in
            controller.delegate = nil
            controller.printPageRenderer = nil
            completion(completed, error)
        }
        if !presented {
            controller.delegate = nil
            controller.printPageRenderer = nil
        }
        return presented
    }

    func printInteractionController(_ printInteractionController: UIPrintInteractionController,
                                    choosePaper paperList: [UIPrintPaper]) -> UIPrintPaper {
        let media = self.source.media
        return UIPrintPaper.bestPaper(forPageSize: CGSize(width: media.height, height: media.width),
                                     withPapersFrom: paperList)
    }

    override func drawPage(at pageIndex: Int, in printableRect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let rect = self.source.placement(on: self.paperRect)
        let media = self.source.media
        context.saveGState()
        context.clip(to: printableRect)
        context.translateBy(x: rect.minX - media.minX, y: rect.maxY + media.minY)
        context.scaleBy(x: 1, y: -1)
        context.drawPDFPage(self.source.page)
        context.restoreGState()
    }
}
