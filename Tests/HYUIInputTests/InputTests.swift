import UIKit
import XCTest
@testable import HYUIInput

final class InputTests: XCTestCase {
    func testCounterThresholdsAndUnlimitedText() {
        func counter(_ length: Int, limit: Int?) -> String? {
            HYInputState(text: String(repeating: "字", count: length), maximumLength: limit).counterText
        }
        XCTAssertNil(counter(300, limit: nil))
        XCTAssertNil(counter(50, limit: 50))
        XCTAssertEqual(counter(51, limit: 50), "-1")
        XCTAssertNil(counter(30, limit: 51))
        XCTAssertEqual(counter(31, limit: 51), "20")
        XCTAssertEqual(counter(51, limit: 51), "0")
        XCTAssertEqual(counter(52, limit: 51), "-1")
        XCTAssertEqual(counter(1, limit: 0), "-1")
    }

    func testCompositionOnlyCountsConfirmedCharacters() {
        let original = HYInputState(text: "👨‍👩‍👧‍👦", maximumLength: 1)
        let draft = original.updating("👨‍👩‍👧‍👦zhong", composing: true, editing: true)
        XCTAssertTrue(draft.isComposing)
        XCTAssertEqual(draft.displayedText, "👨‍👩‍👧‍👦zhong")
        XCTAssertEqual(draft.text, original.text)
        XCTAssertEqual(draft.remainingCount, 0)
        XCTAssertTrue(draft.isWithinLimit)
        let committed = draft.updating("👨‍👩‍👧‍👦中", composing: false, editing: false)
        XCTAssertFalse(committed.isComposing)
        XCTAssertFalse(committed.isWithinLimit)
        XCTAssertEqual(committed.counterText, "-1")
    }

    @MainActor
    private func find<T: UIView>(_ id: String, in input: HYInputView, as type: T.Type) throws -> T {
        var pending: [UIView] = [input]
        while let view = pending.popLast() {
            if view.accessibilityIdentifier == id, let match = view as? T { return match }
            pending.append(contentsOf: view.subviews)
        }
        return try XCTUnwrap(nil as T?, "缺少 \(id)")
    }

    @MainActor
    func testNativeEntryPointsRemainCompatible() {
        let field: UITextField = HYInput.make(placeholder: "姓名")
        let other: UITextField = HYDesign.current.input(placeholder: "昵称")
        XCTAssertEqual(field.clearButtonMode, .whileEditing)
        XCTAssertEqual(other.borderStyle, .roundedRect)
        XCTAssertEqual(other.placeholder, "昵称")
    }

    @MainActor
    func testPlaceholderAndClearButtonUseCatalogWithoutChangingInput() throws {
        let context = HYDesignContext(localization: .init("en"))
        let input = HYInput.singleLine(placeholder: "", context: context)
        let field = try find("HYInput.editor", in: input, as: UITextField.self)
        let clear = try find("HYInput.clear", in: input, as: UIButton.self)
        input.setText("保持原文")
        input.setPlaceholder("请输入姓名")
        XCTAssertEqual(field.attributedPlaceholder?.string, "Enter your name")
        XCTAssertEqual(clear.accessibilityLabel, "Clear")
        context.update { $0.localization = .init("ar") }
        XCTAssertEqual(field.attributedPlaceholder?.string, "أدخل اسمك")
        XCTAssertEqual(clear.accessibilityLabel, "مسح")
        XCTAssertEqual(input.text, "保持原文")
    }

    @MainActor
    func testSingleLineBackfillAndCallbackDeduplication() throws {
        let input = HYInput.singleLine(title: "编号", placeholder: "请输入", maximumLength: 3,
                                        allowedCharacters: .decimalDigits)
        var states = [HYInputState]()
        var texts = [String]()
        input.onStateChange = { states.append($0) }
        input.onTextChange = { texts.append($0) }
        input.setText(" A\r\n12 ")
        input.setText(" A 12 ")
        input.setPlaceholder("新提示")
        XCTAssertEqual(input.text, " A 12 ")
        XCTAssertEqual(texts, [" A 12 "])
        XCTAssertEqual(states.count, 2)
        XCTAssertEqual(states.last?.counterText, "-3")
        let field = try find("HYInput.editor", in: input, as: UITextField.self)
        XCTAssertEqual(field.attributedPlaceholder?.string, "新提示")
        XCTAssertFalse(input.isFirstResponder)
        let counter = try find("HYInput.counter", in: input, as: UILabel.self)
        XCTAssertFalse(counter.isHidden)
        XCTAssertEqual(counter.text, "-3")
    }

    @MainActor
    func testFilteringPasteRestoresCaretAndReturnHonorsLimit() throws {
        let input = HYInput.singleLine(placeholder: "编号", maximumLength: 3, returnKeyType: .next,
                                        allowedCharacters: .decimalDigits)
        let field = try find("HYInput.editor", in: input, as: UITextField.self)
        var submitted = [String]()
        input.onSubmit = { submitted.append($0) }
        field.text = "1a2b34"
        let start = try XCTUnwrap(field.position(from: field.beginningOfDocument, offset: 4))
        field.selectedTextRange = field.textRange(from: start, to: start)
        field.sendActions(for: .editingChanged)
        XCTAssertEqual(field.text, "1234")
        let caret = try XCTUnwrap(field.selectedTextRange?.start)
        XCTAssertEqual(field.offset(from: field.beginningOfDocument, to: caret), 2)
        XCTAssertEqual(field.returnKeyType, .next)
        XCTAssertEqual(field.delegate?.textFieldShouldReturn?(field), false)
        XCTAssertTrue(submitted.isEmpty)
        input.setText("123")
        XCTAssertEqual(field.delegate?.textFieldShouldReturn?(field), true)
        XCTAssertEqual(submitted, ["123"])
    }

    @MainActor
    func testClearVisibilityFocusAndResource() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = UIViewController()
        await showForTesting(page, in: window, asKey: true)
        defer { window.isHidden = true }
        let input = HYInput.singleLine(title: "名称", placeholder: "请输入", maximumLength: 1)
        input.frame = CGRect(x: 20, y: 100, width: 260, height: 80)
        page.view.addSubview(input)
        let clear = try find("HYInput.clear", in: input, as: UIButton.self)
        let line = try find("HYInput.underline", in: input, as: UIView.self)
        input.setText("长文本")
        XCTAssertTrue(clear.isHidden)
        XCTAssertTrue(input.becomeFirstResponder())
        input.layoutIfNeeded()
        XCTAssertFalse(clear.isHidden)
        XCTAssertEqual(clear.bounds.size, CGSize(width: 44, height: 44))
        let icon = try XCTUnwrap(clear.subviews.compactMap { $0 as? UIImageView }.first?.image)
        XCTAssertFalse(icon.isSymbolImage)
        XCTAssertEqual(line.bounds.height, 2)
        clear.sendActions(for: .touchUpInside)
        XCTAssertTrue(input.text.isEmpty)
        XCTAssertTrue(input.isFirstResponder)
        XCTAssertTrue(clear.isHidden)
        input.setText("再次超限")
        input.resignFirstResponder()
        XCTAssertEqual(input.state.counterText, "-3")
        XCTAssertFalse(input.state.isEditing)
    }

    @MainActor
    func testMixedTextSwitchIsLocalAndPreservesSelection() throws {
        let input = HYInput.multiline(title: "ភាសាខ្មែរ", placeholder: "中文 English")
        let other = HYInput.multiline(placeholder: "English")
        let view = try find("HYInput.editor", in: input, as: UITextView.self)
        let text = "中文 👋\nខ្ញុំស្រឡាញ់ភាសាខ្មែរ g"
        input.setText(text)
        view.selectedRange = NSRange(location: 2, length: 0)
        var changes = 0
        input.onTextChange = { _ in changes += 1 }
        XCTAssertTrue(input.adjustsLineHeightForContent)
        for enabled in [false, true] {
            input.adjustsLineHeightForContent = enabled
            XCTAssertEqual(view.layoutManager.delegate === HYTextLineLayoutDelegate.shared, enabled)
            XCTAssertEqual(input.text, text)
            XCTAssertEqual(view.selectedRange, NSRange(location: 2, length: 0))
            XCTAssertTrue(other.adjustsLineHeightForContent)
        }
        XCTAssertEqual(changes, 0)
    }

    @MainActor
    func testMultilinePreservesNewlinesAndGrowsWithContent() throws {
        let input = HYInput.multiline(title: "备注", placeholder: "输入", minimumHeight: 60)
        let view = try find("HYInput.editor", in: input, as: UITextView.self)
        // 外层约束只确定宽度，由组件决定自身高度。
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 260, height: 600))
        input.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(input)
        NSLayoutConstraint.activate([
            input.topAnchor.constraint(equalTo: host.topAnchor),
            input.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            input.trailingAnchor.constraint(equalTo: host.trailingAnchor)
        ])
        host.layoutIfNeeded()
        XCTAssertFalse(view.isScrollEnabled)
        XCTAssertGreaterThanOrEqual(view.bounds.height, 60)
        let short = view.bounds.height
        input.setText(String(repeating: "第一行\n第二行\n", count: 6))
        host.layoutIfNeeded()
        XCTAssertEqual(view.text, input.text)
        XCTAssertGreaterThan(view.bounds.height, short)
        XCTAssertNil(input.state.counterText)
        let long = view.bounds.height
        input.setText("")
        host.layoutIfNeeded()
        XCTAssertLessThan(view.bounds.height, long)
        input.setPlaceholder(String(repeating: "长占位文案", count: 35))
        host.layoutIfNeeded()
        XCTAssertGreaterThan(view.bounds.height, short)
        let narrow = view.bounds.height
        host.bounds.size.width = 520
        host.layoutIfNeeded()
        host.layoutIfNeeded()
        XCTAssertLessThan(view.bounds.height, narrow)
        let measured = input.sizeThatFits(
            CGSize(width: host.bounds.width, height: .greatestFiniteMagnitude))
        XCTAssertEqual(input.bounds.height, measured.height, accuracy: 0.5)
    }

    @MainActor
    func testMultilineRespectsFrameWhileContentChanges() throws {
        let input = HYInput.multiline(title: "备注", placeholder: "输入", minimumHeight: 60)
        let editor = try find("HYInput.editor", in: input, as: UITextView.self)
        input.setText(String(repeating: "长文本随窗口宽度换行", count: 25))
        for width: CGFloat in [300, 640, 280] {
            let size = input.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            let frame = CGRect(origin: CGPoint(x: 20, y: 40), size: size)
            input.frame = frame
            input.layoutIfNeeded()
            XCTAssertEqual(input.frame, frame)
            XCTAssertEqual(editor.bounds.width, width, accuracy: 0.5)
            XCTAssertLessThanOrEqual(editor.frame.maxY, input.bounds.height)
            XCTAssertTrue(input.translatesAutoresizingMaskIntoConstraints)
        }
    }
}
