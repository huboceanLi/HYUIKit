import UIKitExtensions
import XCTest

final class StringExtensionsTests: XCTestCase {
    func testCharactersAndWhitespace() {
        let text = " A  👩🏽‍💻\t\n"
        XCTAssertEqual(text.characterArray, [" ", "A", " ", " ", "👩🏽‍💻", "\t", "\n"])
        XCTAssertEqual(text.nonWhitespaceCharacters, ["A", "👩🏽‍💻"])
        XCTAssertEqual("".characterArray, [])
        XCTAssertEqual("\0\tA B\n\0".trimmed, "A B")
        XCTAssertEqual(" A\u{3000}B\tC\r\n".removingWhitespace, "ABC")
        XCTAssertEqual("A\r\nB\nC".replacingLineBreaksWithSpaces, "A  B C")
    }

    func testTruncationKeepsWholeEmoji() {
        let text = "😊😞"
        XCTAssertEqual(text.substring(from: 0), text)
        XCTAssertEqual(text.substring(from: 1), text)
        XCTAssertEqual(text.substring(from: 1, rounding: .inward), "😞")
        XCTAssertEqual(text.substring(from: 2), "😞")
        XCTAssertEqual(text.substring(to: 1), "")
        XCTAssertEqual(text.substring(to: 1, rounding: .outward), "😊")
        XCTAssertEqual(text.substring(to: 2, rounding: .outward), "😊")
        XCTAssertEqual(text.substring(in: NSRange(location: 0, length: 1)), "")
        XCTAssertEqual(text.substring(in: NSRange(location: 0, length: 2)), "😊")
        XCTAssertEqual(text.substring(in: NSRange(location: 1, length: 2), rounding: .outward), text)
    }

    func testComposedCharactersAndDeletion() {
        for character in ["👨‍👩‍👧‍👦", "👩🏽‍💻", "🇨🇳", "e\u{301}"] {
            let text = "A" + character + "B"
            let partial = NSRange(location: 2, length: 1)
            XCTAssertEqual(text.substring(in: partial), "")
            XCTAssertEqual(text.substring(in: partial, rounding: .outward), character)
            XCTAssertEqual(text.substring(in: NSRange(location: 2, length: 0), rounding: .outward), "")
            XCTAssertEqual(text.removingCharacter(at: 2), "AB")
            XCTAssertEqual(("A" + character).removingLastCharacter, "A")
        }
    }

    func testWeightedOffsets() {
        let text = "A中😊"
        XCTAssertEqual(text.weightedLength, 7)
        XCTAssertEqual(text.substring(to: 2, unit: .weighted), "A")
        XCTAssertEqual(text.substring(to: 2, rounding: .outward, unit: .weighted), "A中")
        XCTAssertEqual(text.substring(from: 2, rounding: .inward, unit: .weighted), "😊")
        XCTAssertEqual(text.substring(in: NSRange(location: 1, length: 2), unit: .weighted), "中")
        XCTAssertEqual(text.substring(in: NSRange(location: 3, length: 4), unit: .weighted), "😊")
        XCTAssertEqual(text.substring(to: 7, unit: .weighted), text)
        XCTAssertNil(text.substring(to: 8, unit: .weighted))
    }

    func testInvalidOffsetsAndEmptyText() {
        XCTAssertEqual("".substring(from: 0), "")
        XCTAssertEqual("".removingLastCharacter, "")
        XCTAssertNil("".removingCharacter(at: 0))
        XCTAssertNil("A".removingCharacter(at: 1))
        XCTAssertNil("A".substring(from: -1))
        XCTAssertNil("A".substring(to: 2))
        XCTAssertNil("A".substring(in: NSRange(location: NSNotFound, length: 0)))
        XCTAssertNil("A".substring(in: NSRange(location: 1, length: Int.max)))
        XCTAssertNil("A".substring(in: NSRange(location: 2, length: 0)))
    }

    func testCleaningAndEncoding() {
        XCTAssertEqual("backgroundView".capitalizingFirst, "BackgroundView")
        XCTAssertEqual("".capitalizingFirst, "")
        XCTAssertEqual("e\u{301}é".removingCombiningMarks, "eé")
        XCTAssertEqual("A B&中=#".encodedQueryValue, "A%20B%26%E4%B8%AD%3D%23")
        XCTAssertEqual("abc".md5, "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual("".md5, "d41d8cd98f00b204e9800998ecf8427e")
        XCTAssertNotEqual("A\0B".md5, "A".md5)
    }

    func testRegularExpressionCapturesAndReplacement() {
        let text = "😊String0.05 string2"
        let pattern = #"ing(?<number>[\d.]+)"#
        XCTAssertEqual(text.firstMatch(pattern: "STRING"), "String")
        XCTAssertEqual(text.firstMatch(pattern: pattern, group: 1), "0.05")
        XCTAssertEqual(text.firstMatch(pattern: pattern, groupNamed: "number"), "0.05")
        XCTAssertNil(text.firstMatch(pattern: pattern, groupNamed: "missing"))
        XCTAssertNil(text.firstMatch(pattern: pattern, group: 2))
        XCTAssertNil(text.firstMatch(pattern: "(", group: 0))
        XCTAssertNil("A".firstMatch(pattern: "(B)?A", group: 1))
        XCTAssertNil(text.firstMatch(pattern: ""))
        XCTAssertEqual(text.replacing(pattern: pattern, with: "[$1]"), "😊Str[0.05] str[2]")
        XCTAssertEqual(text.replacing(pattern: "[", with: ""), text)
    }

    func testFormatting() {
        XCTAssertEqual(String.hex(10), "A")
        XCTAssertEqual(String.hex(-255), "-FF")
        XCTAssertEqual(String.concat("第", 3, "项"), "第3项")
        XCTAssertEqual(String.integer(-8), "-8")
        XCTAssertEqual(String.decimal(1.2), "1.20")
        XCTAssertEqual(String.decimal(1.875, decimalPlaces: 1), "1.9")
        XCTAssertEqual(String.decimal(2, decimalPlaces: -1), "2")
        XCTAssertEqual(String.minutesAndSeconds(100.9), "01:40")
        XCTAssertEqual(String.minutesAndSeconds(6000), "100:00")
        XCTAssertNil(String.minutesAndSeconds(-1))
        XCTAssertNil(String.minutesAndSeconds(.infinity))
        XCTAssertNil(String.minutesAndSeconds(.nan))
    }
}
