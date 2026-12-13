import XCTest

final class RSLUITests: XCTestCase {
    private var app: XCUIApplication!
    private let fixture = ["-nosplash", "1", "-nostore", "1", "-noaudio", "1", "-picture", "dark"]

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func testMainControlsHaveSeparateTapTargets() {
        launch(["-seed", "1"])
        let dialog = button("open-dialog")
        let camera = button("Сменить камеру")
        let gestures = button("Жесты")
        let voice = button("Голос")
        let text = button("Клавиатура")
        for item in [dialog, camera, gestures, voice, text] {
            XCTAssertTrue(item.isHittable, item.debugDescription)
            XCTAssertGreaterThanOrEqual(item.frame.height, 44)
        }
        XCTAssertFalse(camera.frame.intersects(dialog.frame))
        XCTAssertFalse(gestures.frame.intersects(voice.frame))
        XCTAssertFalse(voice.frame.intersects(text.frame))
        button("История диалогов").tap()
        XCTAssertTrue(app.textFields["history-search"].waitForExistence(timeout: 10))
        button("Закрыть меню").tap()
        XCTAssertTrue(button("open-dialog").isHittable)
    }

    private func launch(_ additional: [String] = []) {
        app.launchArguments = fixture + additional
        app.launch()
    }

    private func button(_ label: String) -> XCUIElement {
        let control = app.buttons[label].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 20), "Нет кнопки «\(label)»")
        return control
    }

    private func wait(_ element: XCUIElement, _ condition: String, timeout: TimeInterval = 10) -> Bool {
        let met = expectation(for: NSPredicate(format: condition), evaluatedWith: element)
        return XCTWaiter().wait(for: [met], timeout: timeout) == .completed
    }

    private func messages(_ text: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier == 'message' AND label == %@", text))
    }

    private func type(_ text: String) -> XCUIElement {
        let field = app.textFields["message-input"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        if !app.keyboards.firstMatch.exists { field.tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 12))
        field.typeText(text)
        return field
    }

    private func drag(x: CGFloat, from: CGFloat, to: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to))
        start.press(forDuration: 0.06, thenDragTo: end)
    }

    func testCameraAndGripToggleTheSameConversation() {
        launch(["-seed", "1"])
        let flip = button("Сменить камеру")
        XCTAssertEqual(flip.value as? String, "передняя")
        flip.tap()
        XCTAssertTrue(wait(flip, "value == 'задняя'"))

        button("open-dialog").tap()
        XCTAssertTrue(app.staticTexts["dialog-title"].waitForExistence(timeout: 10))
        XCTAssertTrue(messages("Моя семья").firstMatch.waitForExistence(timeout: 10))

        button("close-dialog").tap()
        XCTAssertTrue(wait(button("Сменить камеру"), "value == 'задняя'"))
        XCTAssertTrue(messages("Моя семья").firstMatch.exists)
    }

    func testSwipesOpenAndCloseWithoutClosingFromTheFeed() {
        launch(["-seed", "1"])
        XCTAssertTrue(button("open-dialog").isHittable)
        drag(x: 0.46, from: 0.42, to: 0.19)
        XCTAssertTrue(app.staticTexts["dialog-title"].waitForExistence(timeout: 10))

        drag(x: 0.49, from: 0.50, to: 0.73)
        XCTAssertTrue(app.staticTexts["dialog-title"].exists)

        let title = app.staticTexts["dialog-title"]
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.50)).press(
            forDuration: 0.06,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.39, dy: 0.36)))
        XCTAssertTrue(button("open-dialog").isHittable)
    }

    func testKeyboardCollapseKeepsDraftAndSendCommitsExactlyOnce() {
        launch()
        button("Клавиатура").tap()
        _ = type("2468")
        XCTAssertEqual(messages("2468").count, 0)
        button("Свернуть ввод").tap()
        XCTAssertTrue(wait(app.textFields["message-input"], "exists == false"))

        button("Клавиатура").tap()
        let field = app.textFields["message-input"]
        XCTAssertTrue(wait(field, "value == '2468'"))
        button("send-text").tap()
        XCTAssertTrue(messages("2468").firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(messages("2468").count, 1)
        XCTAssertTrue(wait(button("send-text"), "enabled == false"))

        _ = type("1357")
        app.typeText("\n")
        XCTAssertTrue(messages("1357").firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(messages("1357").count, 1)
    }

    func testHistorySearchAndContinuation() {
        launch(["-seed", "1"])
        button("Меню").tap()
        button("История").tap()
        let search = app.textFields["history-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("аптека")
        let row = button("Где находится аптека")
        XCTAssertFalse(app.buttons["Сколько стоит билет"].exists)
        row.tap()
        XCTAssertTrue(messages("За углом, направо.").firstMatch.waitForExistence(timeout: 10))

        button("Меню").tap()
        button("new-chat").tap()
        XCTAssertTrue(button("open-dialog").isHittable)
        XCTAssertEqual(messages("За углом, направо.").count, 0)
    }

    func testLargeMessageReturnsToCamera() {
        launch(["-seed", "1"])
        let sample = messages("Моя семья").firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        sample.tap()
        XCTAssertTrue(app.staticTexts["large-message"].waitForExistence(timeout: 10))
        XCTAssertTrue(button("Озвучить").exists)
        button("Закрыть реплику").tap()
        XCTAssertTrue(button("open-dialog").isHittable)
    }

    func testVoicePauseAndSendCommitsDraftOnce() {
        launch(["-screen", "voice", "-seed", "1"])
        XCTAssertTrue(app.staticTexts["voice-draft"].waitForExistence(timeout: 10))
        button("Пауза").tap()
        XCTAssertTrue(button("Продолжить").exists)
        XCTAssertTrue(app.staticTexts["voice-draft"].exists)
        button("send-voice").tap()
        XCTAssertTrue(messages("А кто ещё на фото?").firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(messages("А кто ещё на фото?").count, 1)
    }

    func testCancelVoiceDiscardsDraft() {
        launch(["-screen", "voice", "-seed", "1"])
        XCTAssertTrue(app.staticTexts["voice-draft"].waitForExistence(timeout: 10))
        button("Отменить запись").tap()
        XCTAssertTrue(app.staticTexts["dialog-title"].waitForExistence(timeout: 10))
        XCTAssertEqual(messages("А кто ещё на фото?").count, 0)
        button("Голос").tap()
        XCTAssertTrue(button("Отменить запись").exists)
        XCTAssertFalse(app.staticTexts["voice-draft"].exists)
        XCTAssertFalse(button("send-voice").isEnabled)
    }

    func testSettingsReflectSelectedVoiceAndMessageSize() {
        launch()
        button("Меню").tap()
        button("Настройки").tap()
        XCTAssertTrue(app.switches["Только на устройстве"].waitForExistence(timeout: 10))
        button("Большой размер реплик").tap()
        XCTAssertTrue(wait(button("Большой размер реплик"), "selected == true"))
        let voice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Голос'")).firstMatch
        XCTAssertTrue(voice.waitForExistence(timeout: 10))
        voice.tap()
        button("Юрий").tap()
        XCTAssertTrue(wait(button("Юрий"), "selected == true"))
    }
}
