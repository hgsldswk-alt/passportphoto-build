import XCTest

final class FlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        self.continueAfterFailure = false
        self.executionTimeAllowance = 900
    }

    func testExportFlow() {
        self.launch(language: "en")
        self.tap("preset.us")
        self.tap("preset.usPaper")
        self.loadPortrait()
        let check = self.app.descendants(matching: .any).matching(identifier: "check.position").firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 15))
        self.tap("adjust.save")
        self.allowPhotos(success: "Saved to Photos")
        XCTAssertTrue(self.app.staticTexts["export.bytes"].firstMatch.exists)
        XCTAssertTrue(self.app.buttons["export.airPrint"].firstMatch.isHittable)
        let printCount = self.app.staticTexts["export.printCount"].firstMatch
        self.bringIntoView(printCount)
        XCTAssertTrue(printCount.label.hasPrefix("2 photos"))
        XCTAssertTrue(printCount.label.contains("1800 × 1200"))
        self.tap("paper.l")
        XCTAssertTrue(printCount.label.contains("1500 × 1051"))
        self.tap("paper.fourBySix")
        self.tap("export.printSave")
        self.allowPhotos(success: "Print sheet saved to Photos")
    }

    func testStoreScreenshots() {
        for language in ["en", "zh-Hans", "zh-Hant", "ja"] {
            self.launch(language: language, screenshots: true)
            self.tap("preset.us")
            self.tap("preset.usPaper")
            for id in ["cnPassport", "jpPassport"] {
                XCTAssertTrue(self.app.buttons["home.sampleRecent." + id].firstMatch.isHittable)
            }
            self.shot("store-" + language + "-01-home")
            self.loadPortrait()
            self.verifyStoreChecks(language: language)
            self.shot("store-" + language + "-02-adjust")
            if language == "zh-Hans" {
                self.tap("adjust.manual")
                self.tap("adjust.zoomIn")
                self.tap("adjust.zoomIn")
                let position = self.app.descendants(matching: .any).matching(identifier: "check.position").firstMatch
                XCTAssertTrue(position.label.contains("警告"), position.label)
                self.tap("adjust.auto")
                self.verifyStoreChecks(language: language)
            }
            self.tap("adjust.exportOptions")
            XCTAssertTrue(self.app.staticTexts["export.bytes"].firstMatch.waitForExistence(timeout: 30))
            self.shot("store-" + language + "-03-digital")
            self.tap("paper.a4")
            self.tap("export.ruler")
            self.tap("export.pdf")
            XCTAssertTrue(self.app.buttons["export.savePDF"].firstMatch.waitForExistence(timeout: 30))
            XCTAssertTrue(self.app.staticTexts["export.pdfDimensions"].firstMatch.label.contains("297 × 210 mm"))
            self.shot("store-" + language + "-04-print")
            self.tap("nav.back")
            self.tap("nav.back")
            self.tap("nav.back")
            self.tap("preset.custom")
            XCTAssertTrue(self.app.textFields["custom.width"].firstMatch.waitForExistence(timeout: 10))
            self.shot("store-" + language + "-05-custom")
        }
    }

    private func verifyStoreChecks(language: String) {
        let pass = ["en": "Pass", "zh-Hans": "通过", "zh-Hant": "通過", "ja": "問題なし"][language] ?? "Pass"
        let elements = self.app.descendants(matching: .any)
        for id in ["position", "tilt", "lighting", "background", "glare"] {
            let row = elements.matching(identifier: "check." + id).firstMatch
            XCTAssertTrue(row.exists, row.debugDescription)
            XCTAssertTrue(row.label.contains(pass), row.label)
            if id == "position" {
                let percent = row.label.components(separatedBy: CharacterSet.decimalDigits.inverted)
                    .compactMap { Int($0) }.first ?? 0
                XCTAssertTrue((50...69).contains(percent), row.label)
            }
        }
        XCTAssertFalse(elements.matching(identifier: "status.error").firstMatch.exists)
        XCTAssertFalse(elements.matching(identifier: "adjust.requirementsHint").firstMatch.exists)
    }

    func testOriginalAndFeedback() {
        self.launch(language: "en")
        self.tap("settings.open")
        let feedback = self.app.descendants(matching: .any).matching(identifier: "settings.feedback").firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 8))
        XCTAssertTrue(feedback.label.contains("2522855586@qq.com") || self.app.staticTexts["2522855586@qq.com"].firstMatch.exists)
        self.tap("sheet.done")
        self.tap("preset.us")
        self.tap("preset.usOriginal")
        self.loadPortrait()
        XCTAssertFalse(self.app.buttons["adjust.background"].firstMatch.exists)
        XCTAssertFalse(self.app.buttons["portrait.rotate"].firstMatch.exists)
        XCTAssertFalse(self.app.buttons["portrait.beauty"].firstMatch.exists)
        XCTAssertFalse(self.app.buttons["portrait.outfit"].firstMatch.exists)
        self.tap("adjust.save")
        XCTAssertTrue(self.app.staticTexts["export.bytes"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertFalse(self.app.buttons["export.printSave"].firstMatch.exists)
        XCTAssertFalse(self.app.buttons["export.airPrint"].firstMatch.exists)
        self.bringIntoView(self.app.buttons["export.saveFiles"].firstMatch)
    }

    func testCustomCodeMustBePreviewedBeforeImport() {
        self.launch(language: "en")
        self.tap("preset.custom")
        XCTAssertFalse(self.app.buttons["custom.import"].firstMatch.exists)
        let entry = self.app.textFields["custom.token"].firstMatch
        self.bringIntoView(entry)
        entry.tap()
        entry.typeText("PPHOTO1:33,48,65,blue\n")
        self.tap("custom.preview")
        XCTAssertTrue(self.app.staticTexts["custom.previewResult"].firstMatch.waitForExistence(timeout: 10))
        self.tap("custom.import")
        let custom = self.app.buttons["preset.custom"].firstMatch
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: custom)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 8), .completed)
    }

    private func launch(language: String, screenshots: Bool = false) {
        self.app?.terminate()
        self.app = XCUIApplication()
        let locale = ["en": "en_US", "zh-Hans": "zh_CN", "zh-Hant": "zh_TW", "ja": "ja_JP"][language] ?? "en_US"
        self.app.launchArguments = ["-seed", "-AppleLanguages", "(" + language + ")", "-AppleLocale", locale]
        if screenshots { self.app.launchArguments.append("-store-screenshots") }
        self.app.launch()
        XCTAssertTrue(self.app.buttons["home.photos"].firstMatch.waitForExistence(timeout: 20))
    }

    private func loadPortrait() {
        self.tap("home.photos")
        self.tap("seed.photo")
        XCTAssertTrue(self.app.buttons["adjust.save"].firstMatch.waitForExistence(timeout: 45))
    }

    private func tap(_ id: String) {
        let button = self.app.buttons[id].firstMatch
        self.bringIntoView(button)
        button.tap()
    }

    private func bringIntoView(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), element.debugDescription)
        for _ in 0..<5 {
            if element.isHittable { return }
            let scroll = self.app.scrollViews.firstMatch
            if scroll.exists { scroll.swipeUp() } else { self.app.swipeUp() }
        }
        XCTAssertTrue(element.isHittable, element.debugDescription)
    }

    private func allowPhotos(success: String) {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let identifier = success == "Saved to Photos" ? "status.digitalSaved" : "status.success"
        let result = self.app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        let deadline = Date.now.addingTimeInterval(40)
        while Date.now < deadline {
            for surface in [system, self.app!] {
                let alert = surface.alerts.firstMatch
                if alert.exists {
                    let allow = alert.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "OK", "Allow Access", "Allow Access to All Photos"])).firstMatch
                    if allow.exists { allow.tap() }
                }
            }
            if result.waitForExistence(timeout: 1), result.label.contains(success) { return }
        }
        XCTFail("Photos save did not complete")
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(data: self.app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        self.add(attachment)
    }
}
