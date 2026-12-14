import XCTest

final class JourneyTests: XCTestCase {
    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launchArguments = ["-OfflineDemo","-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launch()
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
    private func tap(_ node: XCUIElement) {
        XCTAssertTrue(node.waitForExistence(timeout:10),node.debugDescription)
        node.tap()
    }
    func testFollowAndMonitor() throws {
        XCTAssertTrue(app.staticTexts["北理充电"].waitForExistence(timeout:25))
        XCTAssertTrue(app.staticTexts["已核实 7 / 9 台"].waitForExistence(timeout:5))
        capture("01-home")
        tap(app.buttons["monitor"])
        XCTAssertTrue(app.staticTexts["监测中"].waitForExistence(timeout:5))
        tap(app.buttons["monitor"])
        XCTAssertTrue(app.staticTexts["单次查看"].waitForExistence(timeout:5))
        tap(app.buttons["showFinder"])
        XCTAssertTrue(app.textFields["search"].waitForExistence(timeout:8))
        capture("02-finder")
        let follow = app.buttons["follow-ndemo"]
        tap(follow)
        XCTAssertEqual(follow.label,"已关注")
        tap(app.tabBars.buttons["看空位"])
        XCTAssertTrue(app.staticTexts["已核实 8 / 10 台"].waitForExistence(timeout:8))
        tap(app.segmentedControls.buttons["有空位"])
        XCTAssertTrue(app.buttons["jump-dorm1"].waitForExistence(timeout:5))
        tap(app.buttons["jump-dorm1"])
        XCTAssertTrue(app.secureTextFields["wechatURL"].waitForExistence(timeout:6))
        tap(app.buttons["cancelLink"])
        tap(app.tabBars.buttons["记录"])
        XCTAssertTrue(app.staticTexts["已暂停监测"].waitForExistence(timeout:6))
        tap(app.tabBars.buttons["设置"])
        XCTAssertTrue(app.switches["settingsWatch"].waitForExistence(timeout:6))
        capture("03-settings")
    }
}
