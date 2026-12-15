import XCTest

final class FlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        executionTimeAllowance = 900
    }

    private func launch(_ language: String = "en", seed: Bool = true, extra: [String] = []) {
        app = XCUIApplication()
        let locales = ["en": "en_US", "pt-BR": "pt_BR", "es": "es_MX"]
        app.launchArguments = ["-ui-testing", "-reset", "-AppleLanguages", "(\(language))", "-AppleLocale", locales[language] ?? "en_US"]
            + (seed ? ["-seed"] : []) + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, scroll: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id)
        _ = target.waitForExistence(timeout: scroll ? 2 : 7)
        if scroll {
            for _ in 0..<6 {
                if target.exists && target.isHittable { break }
                app.swipeUp()
            }
        }
        XCTAssertTrue(target.exists && target.isHittable, id, file: file, line: line)
        target.tap()
    }

    private func shot(_ name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let path = ProcessInfo.processInfo.environment["SHOTS_DIR"] ?? ProcessInfo.processInfo.environment["TEST_RUNNER_SHOTS_DIR"] {
            let root = URL(fileURLWithPath: path, isDirectory: true)
            try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: root.appendingPathComponent(name + ".png"))
        }
    }

    func testReviewDemo() {
        func pause(_ s: Double = 2) { Thread.sleep(forTimeInterval: s) }
        launch(seed: false)
        pause(3)
        tap("industry.nails"); pause()
        tap("onboarding.presets"); pause()
        tap("agenda.add"); pause()
        let name = element("booking.name")
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Ana Souza"); pause()
        tap("service.Manicure"); pause()
        let custom = element("booking.custom")
        for _ in 0..<4 where !custom.isHittable { app.swipeUp() }
        custom.switches.firstMatch.exists ? custom.switches.firstMatch.tap() : custom.tap()
        pause()
        tap("booking.save"); pause(3)
        XCTAssertTrue(element("booking.row").waitForExistence(timeout: 5))
        launch(extra: ["-store-shots"])
        pause(3)
        app.tabBars.buttons.element(boundBy: 1).tap(); pause(3)
        app.tabBars.buttons.element(boundBy: 2).tap(); pause(3)
        app.tabBars.buttons.element(boundBy: 0).tap(); pause()
        tap("agenda.slots"); pause(3)
        XCTAssertTrue(element("image.preview").waitForExistence(timeout: 5))
        launch(extra: ["-confirm", "-store-shots"])
        pause(3)
        tap("confirm.send"); pause(3)
        tap("confirm.mark"); pause()
        tap("confirm.done"); pause(3)
    }

    func testOnboardingLoadsPresetsAndShowsEmptyDay() {
        launch(seed: false)
        shot("paid-02-empty-onboarding")  // 12-07：给用户选界面要有空状态（CI 只收 store-/paid- 前缀；不用 store- 免得进商店）
        tap("industry.nails")
        tap("onboarding.presets")
        if !element("empty.slots").waitForExistence(timeout: 15) {
            shot("debug-onboarding")
            let tree = app.debugDescription.split(separator: "\n").filter { ($0.contains("identifier") || $0.contains("label")) && !$0.contains("strip.") }.suffix(50).joined(separator: " | ")
            XCTFail("empty.slots missing; tree: \(tree)")
        }
        shot("paid-03-empty-agenda")
        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(element("clients.empty.add").waitForExistence(timeout: 7), "clients.empty.add")
        shot("paid-04-empty-clients")
    }

    func testBookingFlowAddsRow() {
        launch(seed: false)
        tap("industry.nails")
        tap("onboarding.presets")
        tap("agenda.add")
        let name = element("booking.name")
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Ana Souza")
        tap("service.Manicure")
        let custom = element("booking.custom")
        for _ in 0..<4 where !custom.isHittable { app.swipeUp() }
        custom.switches.firstMatch.exists ? custom.switches.firstMatch.tap() : custom.tap()
        tap("booking.save")
        XCTAssertTrue(element("booking.row").waitForExistence(timeout: 5))
    }

    func testPayAndFiadoFromBooking() {
        launch(extra: ["-store-shots"])
        let row = element("booking.row")
        XCTAssertTrue(row.waitForExistence(timeout: 7))
        app.swipeUp()
        app.staticTexts["Fernanda Rocha"].firstMatch.tap()
        tap("pay.fiado", scroll: true)
        XCTAssertTrue(app.staticTexts["Owes"].firstMatch.waitForExistence(timeout: 5))
    }

    func testFreeSlotImageAndLockedStyle() {
        launch(extra: ["-store-shots"])
        tap("agenda.slots")
        XCTAssertTrue(element("image.preview").waitForExistence(timeout: 5))
        tap("style.3")
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 5))
    }

    func testShareImageAndTableCode() {
        launch(extra: ["-pro", "-store-shots"])
        tap("agenda.slots")
        tap("style.1")
        tap("image.share")
        XCTAssertTrue(element("share.requested").waitForExistence(timeout: 5))
        tap("share.close")
    }

    func testConfirmRoundOpensWhatsApp() {
        launch(extra: ["-confirm", "-store-shots"])
        tap("confirm.send")
        tap("confirm.mark")
        tap("confirm.done")
    }

    func testClientsAndCaixa() {
        launch(extra: ["-store-shots"])
        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(element("client.row").waitForExistence(timeout: 5))
        app.tabBars.buttons.element(boundBy: 2).tap()
        XCTAssertTrue(element("caixa.income").waitForExistence(timeout: 5))
        tap("caixa.settings")
        XCTAssertTrue(element("settings.name").waitForExistence(timeout: 5))
        tap("settings.done")
    }

    func testStoreShots() {
        for lang in ["pt-BR", "en", "es"] {
            launch(lang, extra: ["-store-shots"])
            XCTAssertTrue(element("next.card").waitForExistence(timeout: 7))
            shot("store-\(lang)-01-agenda")
            app.terminate()

            launch(lang, extra: ["-store-shots", "-lock-preview"])
            XCTAssertTrue(element("lock.preview").waitForExistence(timeout: 7))
            shot("store-\(lang)-02-lockscreen")
            app.terminate()

            launch(lang, extra: ["-store-shots", "-slots", "-pro"])
            XCTAssertTrue(element("image.preview").waitForExistence(timeout: 7))
            tap("style.1")
            shot("store-\(lang)-03-free-slots")
            app.terminate()

            launch(lang, extra: ["-store-shots", "-tab-clients"])
            let row = element("client.row")
            XCTAssertTrue(row.waitForExistence(timeout: 7))
            app.staticTexts["Júlia Lima"].firstMatch.tap()
            sleep(1)
            shot("store-\(lang)-04-client")
            app.terminate()

            launch(lang, extra: ["-store-shots", "-tab-caixa"])
            XCTAssertTrue(element("caixa.income").waitForExistence(timeout: 7))
            shot("store-\(lang)-05-caixa")
            app.terminate()
        }
    }

    func testPaywallShot() {
        launch("pt-BR", extra: ["-paywall", "-store-shots"])
        XCTAssertTrue(element("paywall.title").waitForExistence(timeout: 7))
        shot("paid-01-paywall")
    }
}
