import XCTest

/// Nikki Plus に未加入でも、テンプレートを件数の上限なく作成・復元できることを検証する (issue #109)。
/// ボタンを押した先がペイウォールか作成フォームかという画面の遷移が対象のため、XCUITest で確かめる。
///
/// クラスを nonisolated にして UI を触るメソッドに @MainActor を付ける理由は NotebookEditUITests と同じ。
nonisolated final class NotebookCreateUITests: XCTestCase {
    override func setUp() {
        // 行や入力欄が見つからない時点で後続の assert に意味がないため、最初の失敗で止める。
        continueAfterFailure = false
    }

    /// カタログモードで、既定のテンプレートが4件入った状態の screen を直接起動したアプリを返す。
    /// 起動の引数の理由は NotebookEditUITests と同じ。
    @MainActor
    private func launchedApp(screen: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["NIKKI_SCREEN"] = screen
        app.launchEnvironment["NIKKI_AUTOLOCK_DISABLED"] = "1"
        app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launch()
        return app
    }

    /// 設定画面から、既定のテンプレートが並ぶ一覧まで進めたアプリを返す。
    /// 件数の値で行を引く理由は NotebookEditUITests と同じ。
    @MainActor
    private func appOpeningNotebookSettings() -> XCUIApplication {
        let app = launchedApp(screen: "settings")
        let notebooksRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "4件")).firstMatch
        XCTAssertTrue(notebooksRow.waitForExistence(timeout: 10), "既定のテンプレートが4件ある状態で始まること")
        notebooksRow.tap()
        return app
    }

    /// button を押すと、ペイウォールではなく作成フォームが開くことを確かめる。
    @MainActor
    private func assertOpensCreateForm(app: XCUIApplication, button: XCUIElement) {
        XCTAssertTrue(button.waitForExistence(timeout: 10), "作成フォームへ進むボタンが表示されること")
        button.tap()
        XCTAssertTrue(app.buttons["作成"].waitForExistence(timeout: 5), "ペイウォールではなく作成フォームが開くこと")
    }

    /// ホームのリストモードの「+」から作成フォームが開く。
    @MainActor
    func testHomeListAddButtonOpensCreateForm() throws {
        let app = launchedApp(screen: "entryList")
        assertOpensCreateForm(app: app, button: homeAddButton(app: app))
    }

    /// ホームのカレンダーモードの「+」から作成フォームが開く。
    @MainActor
    func testHomeCalendarAddButtonOpensCreateForm() throws {
        let app = launchedApp(screen: "calendar")
        assertOpensCreateForm(app: app, button: homeAddButton(app: app))
    }

    /// 日記のエディタから開くテンプレート一覧の「新しいテンプレート」から作成フォームが開く。
    @MainActor
    func testNotebookListFooterOpensCreateForm() throws {
        let app = launchedApp(screen: "notebookList")
        assertOpensCreateForm(app: app, button: app.buttons["新しいテンプレート"])
    }

    /// ホームの「+」。文言の無いアイコンだけのボタンのため、SF Symbols の plus に OS が付けるラベルで引く。
    @MainActor
    private func homeAddButton(app: XCUIApplication) -> XCUIElement {
        app.buttons["追加"].firstMatch
    }

    /// 既定のテンプレートがそろった状態から、自分のテンプレートを続けて作れる。
    @MainActor
    func testCreatesNotebooksBeyondSeedNotebooks() throws {
        let app = appOpeningNotebookSettings()

        for notebookName in ["買い物", "読書"] {
            let newNotebookButton = app.buttons["新しいテンプレート"]
            XCTAssertTrue(newNotebookButton.waitForExistence(timeout: 5), "件数によらず「新しいテンプレート」が出ること")
            newNotebookButton.tap()

            let nameField = app.textFields.firstMatch
            XCTAssertTrue(nameField.waitForExistence(timeout: 5), "ペイウォールではなく作成フォームが開くこと")
            nameField.tap()
            nameField.typeText(notebookName)
            app.buttons["作成"].tap()

            XCTAssertTrue(
                app.buttons.matching(NSPredicate(format: "label CONTAINS %@", notebookName)).firstMatch.waitForExistence(timeout: 5),
                "作成した「\(notebookName)」が一覧に並ぶこと"
            )
        }
    }

    /// 既定のテンプレートを1件消しても、残りの件数によらず復元できる。
    @MainActor
    func testRestoresDeletedSeedNotebook() throws {
        let app = appOpeningNotebookSettings()

        let notebookRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "旅の記録")).firstMatch
        XCTAssertTrue(notebookRow.waitForExistence(timeout: 5), "一覧に「旅の記録」が表示されること")
        notebookRow.tap()

        let deleteButtons = app.buttons.matching(NSPredicate(format: "label == %@", "テンプレートを削除"))
        XCTAssertTrue(deleteButtons.firstMatch.waitForExistence(timeout: 5), "編集画面に削除ボタンが表示されること")
        deleteButtons.firstMatch.tap()
        // 確認ダイアログの実行ボタンは、編集画面の削除ボタンと同じ文言で後ろに並ぶ。
        XCTAssertTrue(deleteButtons.element(boundBy: 1).waitForExistence(timeout: 5), "削除の確認が表示されること")
        deleteButtons.element(boundBy: 1).tap()

        let restoreButton = app.buttons["既定のテンプレートを復元"]
        XCTAssertTrue(restoreButton.waitForExistence(timeout: 5), "削除すると一覧へ戻ること")
        XCTAssertFalse(notebookRow.exists, "「旅の記録」が一覧から消えていること")
        restoreButton.tap()

        XCTAssertTrue(notebookRow.waitForExistence(timeout: 5), "ペイウォールを挟まず「旅の記録」が一覧に戻ること")
    }
}
