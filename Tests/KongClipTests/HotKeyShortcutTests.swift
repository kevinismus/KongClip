import Foundation
import Testing
@testable import KongClipCore

struct HotKeyShortcutTests {
    typealias S = HotKeyShortcut

    @Test func defaultIsControlOptionV() {
        #expect(S.defaultShortcut.keyCode == 9)
        #expect(S.defaultShortcut.carbonModifiers == S.controlMask | S.optionMask)
        #expect(S.defaultShortcut.displayString == "⌃⌥V")
        #expect(S.defaultShortcut.isValid)
    }

    @Test(arguments: [
        (S(keyCode: 9, carbonModifiers: S.commandMask | S.shiftMask), "⇧⌘V"),
        (S(keyCode: 49, carbonModifiers: S.controlMask | S.optionMask | S.shiftMask | S.commandMask), "⌃⌥⇧⌘Space"),
        (S(keyCode: 18, carbonModifiers: S.optionMask), "⌥1"),
        (S(keyCode: 36, carbonModifiers: S.controlMask), "⌃Return"),
        (S(keyCode: 48, carbonModifiers: S.optionMask), "⌥Tab"),
        (S(keyCode: 126, carbonModifiers: S.controlMask | S.commandMask), "⌃⌘↑"),
        (S(keyCode: 96, carbonModifiers: S.optionMask), "⌥F5"),
        (S(keyCode: 43, carbonModifiers: S.commandMask | S.optionMask), "⌥⌘,"),
        (S(keyCode: 200, carbonModifiers: S.controlMask), "⌃Key 200")
    ])
    func displayStrings(_ shortcut: S, _ expected: String) {
        #expect(shortcut.displayString == expected)
    }

    @Test func dropsUnsupportedModifierBits() {
        #expect(S(keyCode: 9, carbonModifiers: S.controlMask | 0x1).carbonModifiers == S.controlMask)
    }

    @Test(arguments: [
        S(keyCode: 9, carbonModifiers: 0),
        S(keyCode: 9, carbonModifiers: S.shiftMask),
        S(keyCode: 56, carbonModifiers: S.controlMask),
        S(keyCode: 12, carbonModifiers: S.commandMask),
        S(keyCode: 12, carbonModifiers: S.commandMask | S.shiftMask),
        S(keyCode: 13, carbonModifiers: S.commandMask),
        S(keyCode: 4, carbonModifiers: S.commandMask),
        S(keyCode: 48, carbonModifiers: S.commandMask),
        S(keyCode: 49, carbonModifiers: S.commandMask),
        S(keyCode: 9, carbonModifiers: S.commandMask),
        S(keyCode: 35, carbonModifiers: S.commandMask),
        S(keyCode: 18, carbonModifiers: S.commandMask),
        S(keyCode: 43, carbonModifiers: S.commandMask),
        S(keyCode: 51, carbonModifiers: S.commandMask)
    ])
    func rejectsInvalidOrReserved(_ shortcut: S) {
        #expect(!shortcut.isValid)
        #expect(shortcut.validationError != nil)
    }

    @Test(arguments: [
        S(keyCode: 49, carbonModifiers: S.optionMask),
        S(keyCode: 12, carbonModifiers: S.commandMask | S.optionMask),
        S(keyCode: 9, carbonModifiers: S.commandMask | S.shiftMask)
    ])
    func acceptsOrdinaryChords(_ shortcut: S) {
        #expect(shortcut.isValid)
    }

    @Test func codableRoundTrip() throws {
        let shortcut = S(keyCode: 49, carbonModifiers: S.optionMask)
        let decoded = try JSONDecoder().decode(S.self, from: JSONEncoder().encode(shortcut))
        #expect(decoded == shortcut)
    }
}

@MainActor
struct HotKeyRegistrationControllerTests {
    typealias S = HotKeyShortcut

    @Test func recordOptionCmdVThenResetKeepsRegistrationActive() {
        var nextToken = 1
        var liveTokens: [Int: S] = [:]
        var activeHistory: [S?] = []

        let controller = HotKeyRegistrationController<Int>(
            register: { shortcut in
                let token = nextToken
                nextToken += 1
                liveTokens[token] = shortcut
                return token
            },
            unregister: { token in
                liveTokens.removeValue(forKey: token)
            }
        )
        controller.onActiveShortcutChange = { activeHistory.append($0) }

        #expect(controller.register(shortcut: .defaultShortcut))
        #expect(controller.activeShortcut == .defaultShortcut)
        #expect(liveTokens.count == 1)

        // Simulate clicking "Record Shortcut" -> pressing ⌥⌘V -> clicking "Reset".
        let optCmdV = S(keyCode: 9, carbonModifiers: S.optionMask | S.commandMask)
        controller.suspend()
        #expect(controller.isSuspended)
        #expect(controller.activeShortcut == nil)
        #expect(liveTokens.isEmpty)

        #expect(controller.register(shortcut: optCmdV))
        #expect(!controller.isSuspended)
        #expect(controller.activeShortcut == optCmdV)
        #expect(Array(liveTokens.values) == [optCmdV])

        #expect(controller.register(shortcut: .defaultShortcut))
        #expect(!controller.isSuspended)
        #expect(controller.activeShortcut == .defaultShortcut)
        #expect(Array(liveTokens.values) == [.defaultShortcut])
        #expect(activeHistory.last == .defaultShortcut)
    }

    @Test func reRegisteringSameShortcutWhileSuspendedReactivatesIt() {
        var nextToken = 1
        var liveTokens: [Int: S] = [:]
        let controller = HotKeyRegistrationController<Int>(
            register: { shortcut in
                let token = nextToken
                nextToken += 1
                liveTokens[token] = shortcut
                return token
            },
            unregister: { liveTokens.removeValue(forKey: $0) }
        )

        #expect(controller.register(shortcut: .defaultShortcut))
        controller.suspend()
        #expect(liveTokens.isEmpty)

        #expect(controller.register(shortcut: .defaultShortcut))
        #expect(!controller.isSuspended)
        #expect(controller.activeShortcut == .defaultShortcut)
        #expect(Array(liveTokens.values) == [.defaultShortcut])
    }

    @Test func failedRegisterWhileSuspendedAllowsResumeToRestorePriorShortcut() {
        let conflicting = S(keyCode: 9, carbonModifiers: S.optionMask | S.commandMask)
        var nextToken = 1
        var liveTokens: [Int: S] = [:]
        let controller = HotKeyRegistrationController<Int>(
            register: { shortcut in
                guard shortcut != conflicting else { return nil }
                let token = nextToken
                nextToken += 1
                liveTokens[token] = shortcut
                return token
            },
            unregister: { liveTokens.removeValue(forKey: $0) }
        )

        #expect(controller.register(shortcut: .defaultShortcut))
        controller.suspend()
        #expect(!controller.register(shortcut: conflicting))
        #expect(controller.isSuspended)
        #expect(controller.activeShortcut == nil)

        #expect(controller.resume())
        #expect(!controller.isSuspended)
        #expect(controller.activeShortcut == .defaultShortcut)
        #expect(Array(liveTokens.values) == [.defaultShortcut])
    }
}
