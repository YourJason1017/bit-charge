import XCTest
import UIKit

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
    private func assertLabel(_ element: XCUIElement, _ value: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        let match = XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@",value),object:element)
        XCTAssertEqual(XCTWaiter.wait(for:[match],timeout:6),.completed,file:file,line:line)
    }
    private func selectTab(_ name: String) {
        // iPadOS can present tabs in a floating bar at the top.
        let tab = app.tabBars.buttons[name].firstMatch
        if tab.exists && tab.isHittable {
            tap(tab)
        } else {
            let items = app.buttons.matching(NSPredicate(format:"label == %@",name))
            tap(items.firstMatch)
        }
    }
    func testFollowAndMonitor() throws {
        XCTAssertTrue(app.staticTexts["北理充电"].waitForExistence(timeout:25))
        XCTAssertTrue(app.staticTexts["已核实 7 / 9 台"].waitForExistence(timeout:5))
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        if pad {
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(app.buttons["monitor"].waitForExistence(timeout:6))
            XCTAssertGreaterThan(app.windows.firstMatch.frame.width, 600)
        }
        capture("01-home")
        if pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            let screen = app.windows.firstMatch
            let horizontal = NSPredicate { _, _ in screen.frame.width > screen.frame.height }
            let ready = XCTNSPredicateExpectation(predicate:horizontal,object:screen)
            XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:12),.completed)
            XCTAssertTrue(app.buttons["monitor"].isHittable)
            capture("04-landscape")
            XCUIDevice.shared.orientation = .portrait
            let vertical = NSPredicate { _, _ in screen.frame.height > screen.frame.width }
            let restored = XCTNSPredicateExpectation(predicate:vertical,object:screen)
            XCTAssertEqual(XCTWaiter.wait(for:[restored],timeout:12),.completed)
        }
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
        selectTab("看空位")
        XCTAssertTrue(app.staticTexts["已核实 8 / 10 台"].waitForExistence(timeout:8))
        tap(app.segmentedControls.buttons["有空位"])
        XCTAssertTrue(app.buttons["jump-dorm1"].waitForExistence(timeout:5))
        tap(app.buttons["jump-dorm1"])
        XCTAssertTrue(app.secureTextFields["wechatURL"].waitForExistence(timeout:6))
        XCTAssertTrue(app.buttons["保存"].waitForExistence(timeout:6))
        XCTAssertFalse(app.buttons["保存"].isEnabled)
        tap(app.buttons["cancelLink"])
        selectTab("记录")
        XCTAssertTrue(app.staticTexts["已暂停监测"].waitForExistence(timeout:6))
        selectTab("设置")
        XCTAssertTrue(app.switches["settingsWatch"].waitForExistence(timeout:6))
        capture("03-settings")
    }

    func testFiltersAndSearch() {
        XCTAssertTrue(app.staticTexts["3 台有空位"].waitForExistence(timeout:25))
        let picker = app.segmentedControls.buttons
        tap(picker["待核实"])
        XCTAssertTrue(app.buttons["jump-canteen"].waitForExistence(timeout:6))
        XCTAssertFalse(app.buttons["jump-class1"].exists)
        tap(picker["已满"])
        XCTAssertTrue(app.buttons["jump-class1"].waitForExistence(timeout:6))
        XCTAssertFalse(app.buttons["jump-dorm1"].exists)
        tap(picker["有空位"])
        XCTAssertTrue(app.buttons["jump-dorm1"].waitForExistence(timeout:6))
        XCTAssertFalse(app.buttons["jump-canteen"].exists)
        // The summary always counts every followed station, regardless of the selected filter.
        XCTAssertTrue(app.staticTexts["已核实 7 / 9 台"].exists)
        tap(app.buttons["showFinder"])
        let search = app.textFields["search"]
        tap(search)
        search.typeText("11")
        let first = app.buttons["follow-dorm1"]
        XCTAssertTrue(first.waitForExistence(timeout:6))
        XCTAssertTrue(app.buttons["follow-dorm2"].exists)
        XCTAssertFalse(app.buttons["follow-ndemo"].exists)
        tap(first)
        assertLabel(first,"关注")
        // Dismiss the software keyboard before selecting the bottom tab on compact iPhones.
        if app.keyboards.firstMatch.exists {
            search.typeText("\n")
        }
        selectTab("看空位")
        XCTAssertTrue(app.staticTexts["已核实 6 / 8 台"].waitForExistence(timeout:6))
        XCTAssertTrue(app.staticTexts["2 台有空位"].exists)
        XCTAssertFalse(app.buttons["jump-dorm1"].exists)
    }

    func testMonitoringAcrossForegroundAndJournal() {
        XCTAssertTrue(app.buttons["monitor"].waitForExistence(timeout:25))
        selectTab("记录")
        XCTAssertTrue(app.staticTexts["暂无提醒记录"].waitForExistence(timeout:6))
        tap(app.buttons["返回看空位"])
        tap(app.buttons["monitor"])
        XCTAssertTrue(app.staticTexts["监测中"].waitForExistence(timeout:6))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.wait(for:.runningForeground,timeout:12))
        XCTAssertTrue(app.staticTexts["监测中"].waitForExistence(timeout:8))
        tap(app.buttons["monitor"])
        selectTab("记录")
        XCTAssertTrue(app.staticTexts["已开启监测"].waitForExistence(timeout:6))
        XCTAssertTrue(app.staticTexts["已暂停监测"].exists)
        tap(app.buttons["清空"])
        tap(app.buttons["清空记录"])
        XCTAssertTrue(app.staticTexts["暂无提醒记录"].waitForExistence(timeout:6))
        selectTab("设置")
        tap(app.buttons["后台刷新与定时检查"])
        XCTAssertTrue(app.navigationBars["定时检查"].waitForExistence(timeout:6))
        tap(app.buttons["完成"])
        XCTAssertTrue(app.switches["settingsWatch"].waitForExistence(timeout:6))
    }
}
