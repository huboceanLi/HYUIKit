import UIKitExtensions
import XCTest

final class StringExtensionsTests: XCTestCase {
    func testCharactersAndWhitespace() {
        let text = " A  👩🏽‍💻\t\n"
        XCTAssertEqual(text.hyCharacters, [" ", "A", " ", " ", "👩🏽‍💻", "\t", "\n"])
        XCTAssertEqual(text.hyNonWhitespaceCharacters, ["A", "👩🏽‍💻"])
        XCTAssertEqual("".hyCharacters, [])
        XCTAssertEqual("\0\tA B\n\0".hyTrimmed, "A B")
        XCTAssertEqual(" A\u{3000}B\tC\r\n".hyRemovingWhitespace, "ABC")
        XCTAssertEqual("A\r\nB\nC".hyReplacingLineBreaksWithSpaces, "A  B C")
    }

    func testTruncationKeepsWholeEmoji() {
        let text = "😊😞"
        XCTAssertEqual(text.hySubstring(from: 0), text)
        XCTAssertEqual(text.hySubstring(from: 1), text)
        XCTAssertEqual(text.hySubstring(from: 1, rounding: .inward), "😞")
        XCTAssertEqual(text.hySubstring(from: 2), "😞")
        XCTAssertEqual(text.hySubstring(to: 1), "")
        XCTAssertEqual(text.hySubstring(to: 1, rounding: .outward), "😊")
        XCTAssertEqual(text.hySubstring(to: 2, rounding: .outward), "😊")
        XCTAssertEqual(text.hySubstring(in: NSRange(location: 0, length: 1)), "")
        XCTAssertEqual(text.hySubstring(in: NSRange(location: 0, length: 2)), "😊")
        XCTAssertEqual(text.hySubstring(in: NSRange(location: 1, length: 2), rounding: .outward), text)
    }

    func testComposedCharactersAndDeletion() {
        for character in ["👨‍👩‍👧‍👦", "👩🏽‍💻", "🇨🇳", "e\u{301}"] {
            let text = "A" + character + "B"
            let partial = NSRange(location: 2, length: 1)
            XCTAssertEqual(text.hySubstring(in: partial), "")
            XCTAssertEqual(text.hySubstring(in: partial, rounding: .outward), character)
            XCTAssertEqual(text.hySubstring(in: NSRange(location: 2, length: 0), rounding: .outward), "")
            XCTAssertEqual(text.hyRemovingCharacter(at: 2), "AB")
            XCTAssertEqual(("A" + character).hyRemovingLastCharacter, "A")
        }
    }

    func testWeightedOffsets() {
        let text = "A中😊"
        XCTAssertEqual(text.hyWeightedLength, 7)
        XCTAssertEqual(text.hySubstring(to: 2, unit: .weighted), "A")
        XCTAssertEqual(text.hySubstring(to: 2, rounding: .outward, unit: .weighted), "A中")
        XCTAssertEqual(text.hySubstring(from: 2, rounding: .inward, unit: .weighted), "😊")
        XCTAssertEqual(text.hySubstring(in: NSRange(location: 1, length: 2), unit: .weighted), "中")
        XCTAssertEqual(text.hySubstring(in: NSRange(location: 3, length: 4), unit: .weighted), "😊")
        XCTAssertEqual(text.hySubstring(to: 7, unit: .weighted), text)
        XCTAssertNil(text.hySubstring(to: 8, unit: .weighted))
    }

    func testInvalidOffsetsAndEmptyText() {
        XCTAssertEqual("".hySubstring(from: 0), "")
        XCTAssertEqual("".hyRemovingLastCharacter, "")
        XCTAssertNil("".hyRemovingCharacter(at: 0))
        XCTAssertNil("A".hyRemovingCharacter(at: 1))
        XCTAssertNil("A".hySubstring(from: -1))
        XCTAssertNil("A".hySubstring(to: 2))
        XCTAssertNil("A".hySubstring(in: NSRange(location: NSNotFound, length: 0)))
        XCTAssertNil("A".hySubstring(in: NSRange(location: 1, length: Int.max)))
        XCTAssertNil("A".hySubstring(in: NSRange(location: 2, length: 0)))
    }

    func testCleaningAndEncoding() {
        XCTAssertEqual("backgroundView".hyCapitalizingFirst, "BackgroundView")
        XCTAssertEqual("".hyCapitalizingFirst, "")
        XCTAssertEqual("e\u{301}é".hyRemovingCombiningMarks, "eé")
        XCTAssertEqual("A B&中=#".hyEncodedQueryValue, "A%20B%26%E4%B8%AD%3D%23")
        XCTAssertEqual("abc".hyMD5, "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual("".hyMD5, "d41d8cd98f00b204e9800998ecf8427e")
        XCTAssertNotEqual("A\0B".hyMD5, "A".hyMD5)
    }

    func testRegularExpressionCapturesAndReplacement() {
        let text = "😊String0.05 string2"
        let pattern = #"ing(?<number>[\d.]+)"#
        XCTAssertEqual(text.hyFirstMatch(pattern: "STRING"), "String")
        XCTAssertEqual(text.hyFirstMatch(pattern: pattern, group: 1), "0.05")
        XCTAssertEqual(text.hyFirstMatch(pattern: pattern, groupNamed: "number"), "0.05")
        XCTAssertNil(text.hyFirstMatch(pattern: pattern, groupNamed: "missing"))
        XCTAssertNil(text.hyFirstMatch(pattern: pattern, group: 2))
        XCTAssertNil(text.hyFirstMatch(pattern: "(", group: 0))
        XCTAssertNil("A".hyFirstMatch(pattern: "(B)?A", group: 1))
        XCTAssertNil(text.hyFirstMatch(pattern: ""))
        XCTAssertEqual(text.hyReplacing(pattern: pattern, with: "[$1]"), "😊Str[0.05] str[2]")
        XCTAssertEqual(text.hyReplacing(pattern: "[", with: ""), text)
    }

    func testFormatting() {
        XCTAssertEqual(String.hyHex(10), "A")
        XCTAssertEqual(String.hyHex(-255), "-FF")
        XCTAssertEqual(String.hyConcat("第", 3, "项"), "第3项")
        XCTAssertEqual(String.hyInteger(-8), "-8")
        XCTAssertEqual(String.hyDecimal(1.2), "1.20")
        XCTAssertEqual(String.hyDecimal(1.875, decimalPlaces: 1), "1.9")
        XCTAssertEqual(String.hyDecimal(2, decimalPlaces: -1), "2")
        XCTAssertEqual(String.hyMinutesAndSeconds(100.9), "01:40")
        XCTAssertEqual(String.hyMinutesAndSeconds(6000), "100:00")
        XCTAssertNil(String.hyMinutesAndSeconds(-1))
        XCTAssertNil(String.hyMinutesAndSeconds(.infinity))
        XCTAssertNil(String.hyMinutesAndSeconds(.nan))
    }
}
