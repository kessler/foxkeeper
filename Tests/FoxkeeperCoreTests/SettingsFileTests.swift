import Foundation
import Testing
@testable import FoxkeeperCore

@Suite struct SettingsFileTests {
    @Test func readsEveryValueTypeAndCommentStyle() {
        let p = PrefParser.parse("""
        // line comment
        # hash comment
        /* block
           comment */
        user_pref("a.bool", true);
        user_pref('a.int',-5); user_pref("a.text", "say \\"hi\\" \\\\ \\u00e9 \\ud83e\\udd8a \\x41 // not a comment");
        """)
        #expect(p.problems.isEmpty)
        #expect(p.values == ["a.bool": .bool(true), "a.int": .int(-5), "a.text": .string("say \"hi\" \\ é 🦊 A // not a comment")])
    }

    @Test func readsFirefoxDefaultFiles() {
        let p = PrefParser.parse("  pref(\"a\", true);\nsticky_pref(\"b\", 0);\npref(\"c\", \"\", locked);\n")
        #expect(p.problems.isEmpty)
        #expect(p.values == ["a": .bool(true), "b": .int(0), "c": .string("")])
    }

    @Test(arguments: [
        ("user_pref(\"a\", yes);", "text needs quotes"),
        ("user_prefs(\"a\", true);", "unknown function"),
        ("user_pref(\"a\", true)", "expected \";\""),
        ("user_pref(\"a, true);", "closing quote"),
        ("user_pref(\"a\", 1.5);", "decimals"),
        ("user_pref(\"a\", 99999999999);", "not a number Firefox can store"),
        ("user_pref(\"a\", \"C:\\dir\");", "unknown escape"),
        ("/* never closed", "never closed"),
    ])
    func reportsErrorsWithTheirLine(text: String, message: String) {
        let p = PrefParser.parse("// first line\n" + text)
        #expect(p.errors.first?.line == 2)
        #expect(p.errors.first?.message.contains(message) == true, "\(p.errors)")
    }

    @Test func oneBrokenLineDoesNotHideTheOthers() {
        let p = PrefParser.parse("user_pref(\"a\", 1);\nuser_pref(\"b\", oops);\nuser_pref(\"c\", 3);\n")
        #expect(p.values == ["a": .int(1), "c": .int(3)])
        #expect(p.errors.map(\.line) == [2])
    }

    @Test func foxkeeperFunctionsAreChecked() {
        let override = SettingsFile(text: "firefox_default(\"a\");\nset_once(\"b\", 1);\n", role: .override)
        #expect(override.entries == ["a": .firefoxDefault])
        #expect(override.errors.map(\.line) == [2])
        #expect(SettingsFile(text: "firefox_default(\"a\");", role: .master).errors.count == 1)
    }

    @Test func duplicatesWarnAndTheLastWins() {
        let f = SettingsFile(text: "user_pref(\"a\", 1);\nuser_pref(\"a\", 2);\n", role: .master)
        #expect(f.entries == ["a": .value(.int(2))])
        #expect(f.errors.isEmpty)
        #expect(f.problems.map(\.severity) == [.warning])
    }

    static let sample = """
    // My settings 🦊

    /* look */
    user_pref("ui.density",   1);   // compact
      user_pref("tabs.warn", false); user_pref("url.trim", true);
    # end

    """

    @Test func changingAValueTouchesNothingElse() {
        var f = SettingsFile(text: Self.sample, role: .master)
        f.set("ui.density", to: .value(.int(2)))
        #expect(f.text == Self.sample.replacingOccurrences(of: "  1);", with: "  2);"))
        f.set("url.trim", to: .value(.string("a\"b")))
        #expect(f.entries["url.trim"] == .value(.string("a\"b")))
        #expect(f.entries["tabs.warn"] == .value(.bool(false)))
    }

    @Test func addingAppendsEvenWithoutAFinalNewline() {
        var f = SettingsFile(text: "user_pref(\"a\", 1);", role: .override)
        f.set("b", to: .firefoxDefault)
        #expect(f.text == "user_pref(\"a\", 1);\nfirefox_default(\"b\");\n")
        f.set("b", to: .value(.bool(true)))
        #expect(f.text == "user_pref(\"a\", 1);\nuser_pref(\"b\", true);\n")
    }

    @Test func removingTakesTheLineButNotItsNeighbours() {
        var f = SettingsFile(text: Self.sample, role: .master)
        f.remove("ui.density")
        #expect(f.text.contains("/* look */\n  user_pref(\"tabs.warn\""))
        f.remove("tabs.warn")
        #expect(f.entries == ["url.trim": .value(.bool(true))])
        #expect(f.text.hasPrefix("// My settings 🦊"))
        #expect(f.text.contains("# end"))
        #expect(f.errors.isEmpty)
    }

    @Test func removingClearsDuplicates() {
        var f = SettingsFile(text: "user_pref(\"a\", 1);\nuser_pref(\"b\", 1);\nuser_pref(\"a\", 2);\n", role: .master)
        f.remove("a")
        #expect(f.text == "user_pref(\"b\", 1);\n")
    }

    @Test func literalsSurviveARoundTrip() {
        for v: PrefValue in [.string("a\\b\"c'\n\r\u{1}é🦊"), .int(.min), .int(.max), .bool(false), .string("")] {
            #expect(PrefParser.parse("user_pref(\"x\", \(v.literal));").values["x"] == v)
        }
    }
}
