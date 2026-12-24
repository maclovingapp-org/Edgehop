import EdgehopCore
import EdgehopProtocol
import CoreGraphics
import Foundation
import Testing

/// Tests against macOS itself: its real keyboard layouts and the app's storage rules.
@MainActor
@Suite("Keyboard layouts from macOS")
struct LayoutReaderTests {
    @Test func usLayout() throws {
        let us = try #require(KeyboardLayoutReader.table(forSourceID: "com.apple.keylayout.US"))
        #expect(us.translate(keyCode: 0, shift: false, option: false, capsLock: false) == .character("a"))
        #expect(us.keystroke(for: "@") == LayoutKeystroke(keyCode: 19, shift: true))
        #expect(us.translate(keyCode: 14, shift: false, option: true, capsLock: false) == .deadKey(spacing: "´"))
        #expect(us.keystroke(for: "©") == LayoutKeystroke(keyCode: 5, option: true))
    }

    @Test func germanLayoutSendsWhatItsKeysType() throws {
        let de = try #require(KeyboardLayoutReader.table(forSourceID: "com.apple.keylayout.German"))
        // Z and Y swap places; "@" is Option-L.
        #expect(de.translate(keyCode: 6, shift: false, option: false, capsLock: false) == .character("y"))
        #expect(de.keystroke(for: "@") == LayoutKeystroke(keyCode: 37, option: true))
        var out = OutgoingKeyMapper(options: KeyboardOptions(optionKeys: .typesCharacters), layout: de)
        #expect(out.keyEvent(keyCode: 37, down: true, modifiers: .leftOption) == [.keyDown(id: KeyID(0x40), modifiers: .altGr, button: 38)])
        var inc = IncomingKeyMapper(options: KeyboardOptions(), layout: de)
        #expect(inc.keyDown(KeyID(0x40), mask: .altGr, button: 1) == [.key(keyCode: 37, down: true, modifiers: .leftOption, text: nil)])
    }

    @Test func frenchLayoutTypesDigitsWithShift() throws {
        guard let fr = KeyboardLayoutReader.table(forSourceID: "com.apple.keylayout.French") else { return }
        // AZERTY: "a" is where Q is on a US keyboard, and digits need Shift.
        #expect(fr.keystroke(for: "a")?.keyCode == 12)
        #expect(fr.keystroke(for: "1")?.shift == true)
    }
}

@Suite("Storage")
struct StorageTests {
    func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("EdgehopTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func roundTrip() {
        let s = Storage(directory: tempDir())
        var settings = AppSettings()
        settings.screenName = "Test-Mac"
        s.save(settings, file: "settings.json")
        #expect(s.load(AppSettings.self, file: "settings.json", currentVersion: AppSettings.currentVersion)?.screenName == "Test-Mac")
    }

    @Test func olderSettingsWithMissingKeysStillLoad() throws {
        let dir = tempDir()
        try Data(#"{"version": 1, "role": "secondary", "serverAddress": "10.0.0.5"}"#.utf8).write(to: dir.appendingPathComponent("settings.json"))
        let s = Storage(directory: dir)
        let loaded = s.load(AppSettings.self, file: "settings.json", currentVersion: AppSettings.currentVersion)
        #expect(loaded?.role == .secondary && loaded?.serverAddress == "10.0.0.5" && loaded?.port == 24800)
        #expect(s.problems.isEmpty)
    }

    @Test func damagedFileIsSetAsideAndReported() throws {
        let dir = tempDir()
        try Data("{ not json".utf8).write(to: dir.appendingPathComponent("layout.json"))
        let s = Storage(directory: dir)
        #expect(s.load(DeskLayout.self, file: "layout.json", currentVersion: 1) == nil)
        guard case .damaged(_, let aside)? = s.problems.first else { Issue.record("not reported"); return }
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent(aside).path))
    }

    @Test func newerFileIsNeverOverwritten() throws {
        let dir = tempDir()
        let url = dir.appendingPathComponent("settings.json")
        let original = Data(#"{"version": 99, "role": "main"}"#.utf8)
        try original.write(to: url)
        let s = Storage(directory: dir)
        #expect(s.load(AppSettings.self, file: "settings.json", currentVersion: AppSettings.currentVersion) == nil)
        s.save(AppSettings(), file: "settings.json")
        #expect(try Data(contentsOf: url) == original)
        #expect(s.problems == [.newerVersion(file: "settings.json")])
    }
}

@Suite("Small rules")
struct RuleTests {
    @Test func screenNamesAreDeskflowSafe() {
        #expect(AppSettings.sanitize("Alex’s MacBook Pro") == "Alex-s-MacBook-Pro")
        #expect(AppSettings.sanitize("Mac Studio (2)") == "Mac-Studio-2")
        #expect(AppSettings.sanitize("Café") == "Cafe")
    }

    @Test func modifierFlagsRoundTrip() {
        let m: MacModifiers = [.rightOption, .leftCommand, .leftShift, .capsLock]
        #expect(MacModifiers(cgFlags: m.cgFlags) == m)
    }

    @Test func strayDeviceBitsAreIgnored() {
        // A low left/right bit without its modifier flag means nothing.
        #expect(MacModifiers(cgFlags: CGEventFlags(rawValue: 0x101)) == [])
        #expect(MacModifiers(cgFlags: CGEventFlags(rawValue: 0x40101)) == .leftControl)
        #expect(MacModifiers(cgFlags: CGEventFlags(rawValue: 0x40100)) == .leftControl)
        #expect(MacModifiers(cgFlags: CGEventFlags(rawValue: 0x80140)) == .rightOption)
    }

    @Test func absurdMouseButtonsAreNotButtons() {
        // Button 0 used to underflow and crash; nothing is posted here.
        #expect(!Injector.isButton(0) && !Injector.isButton(33) && !Injector.isButton(255))
        #expect((1...32).allSatisfy { Injector.isButton($0) })
        #expect((UInt8.min...UInt8.max).map(Injector.cgButton).min() == -1)
        #expect(Injector.cgButton(1) == 0 && Injector.cgButton(3) == 1 && Injector.cgButton(2) == 2 && Injector.cgButton(4) == 3)
    }

    @Test func parkingStaysClearOfTheEdge() {
        #expect(MainEngine.parkPoint(CGPoint(x: 1511, y: 400), side: .right) == CGPoint(x: 1471, y: 400))
        #expect(MainEngine.parkPoint(CGPoint(x: 700, y: 981), side: .bottom) == CGPoint(x: 700, y: 941))
    }
}
