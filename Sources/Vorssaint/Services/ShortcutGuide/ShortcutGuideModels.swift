// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Foundation

struct ShortcutGuideModifiers: OptionSet, Hashable, Sendable {
    let rawValue: Int
    static let command = ShortcutGuideModifiers(rawValue: 1 << 0)
    static let option = ShortcutGuideModifiers(rawValue: 1 << 1)
    static let control = ShortcutGuideModifiers(rawValue: 1 << 2)
    static let shift = ShortcutGuideModifiers(rawValue: 1 << 3)
    static let triggerMask: ShortcutGuideModifiers = [.command, .option, .control]

    init(rawValue: Int) { self.rawValue = rawValue }

    init(_ flags: NSEvent.ModifierFlags) {
        var set: ShortcutGuideModifiers = []
        let clean = flags.intersection(.deviceIndependentFlagsMask)
        if clean.contains(.command) { set.insert(.command) }
        if clean.contains(.option) { set.insert(.option) }
        if clean.contains(.control) { set.insert(.control) }
        if clean.contains(.shift) { set.insert(.shift) }
        self = set
    }

    init(axModifiers: Int) {
        var set: ShortcutGuideModifiers = []
        if axModifiers & 1 != 0 { set.insert(.shift) }
        if axModifiers & 2 != 0 { set.insert(.option) }
        if axModifiers & 4 != 0 { set.insert(.control) }
        if axModifiers & 8 == 0 { set.insert(.command) }
        self = set
    }

    var hasTrigger: Bool { !intersection(.triggerMask).isEmpty }

    var displayGlyphs: [String] {
        var glyphs: [String] = []
        if contains(.control) { glyphs.append("⌃") }
        if contains(.option) { glyphs.append("⌥") }
        if contains(.shift) { glyphs.append("⇧") }
        if contains(.command) { glyphs.append("⌘") }
        return glyphs
    }
    var displayString: String { displayGlyphs.joined() }
    var canonical: String {
        var parts: [String] = []
        if contains(.command) { parts.append("cmd") }
        if contains(.shift) { parts.append("shift") }
        if contains(.option) { parts.append("opt") }
        if contains(.control) { parts.append("ctrl") }
        return parts.joined(separator: "+")
    }

    static let allTriggerCombinations: [ShortcutGuideModifiers] = {
        var result: [ShortcutGuideModifiers] = []
        for bits in 1...7 {
            var base: ShortcutGuideModifiers = []
            if bits & 1 != 0 { base.insert(.command) }
            if bits & 2 != 0 { base.insert(.option) }
            if bits & 4 != 0 { base.insert(.control) }
            result.append(base)
            result.append(base.union(.shift))
        }
        return result
    }()

    /// Display order for the overview: combinations that include Command
    /// first, then the remaining single-modifier families, with Shift
    /// variants right after their base.
    static let overviewOrder: [ShortcutGuideModifiers] = [
        [.command], [.command, .shift],
        [.command, .option], [.command, .option, .shift],
        [.command, .control], [.command, .control, .shift],
        [.command, .option, .control], [.command, .option, .control, .shift],
        [.option], [.option, .shift],
        [.control], [.control, .shift],
        [.control, .option], [.control, .option, .shift]
    ]
}

enum ShortcutGuideSource: String, Hashable, Sendable {
    case menu
    case appPack
    case universal
    func label(_ strings: ShortcutGuideStrings) -> String {
        switch self {
        case .menu: return strings.sourceMenu
        case .appPack: return strings.sourceApp
        case .universal: return strings.sourceUniversal
        }
    }
}

struct ShortcutGuideRule: Hashable, Sendable {
    let modifiers: ShortcutGuideModifiers
    let keyLabel: String
    let title: String
    let path: String
    let source: ShortcutGuideSource
    let textOnly: Bool
    let priority: Double
    let bundleId: String
    /// False for a menu command that the app currently reports as disabled.
    /// The binding is still real, so the guide lists it separately instead of
    /// dropping it whenever the context hides the command.
    var isAvailable: Bool = true
    /// True for commands that need the Fn/Globe modifier (macOS window tiling
    /// reports it through an AppKit-private bit). Fn is shown as its own
    /// keycap and kept out of the chord key, so fn⌃← and ⌃← stay distinct.
    var requiresFunction: Bool = false
    var chordKey: String {
        "\(requiresFunction ? "fn+" : "")\(modifiers.canonical)|\(keyLabel.uppercased())"
    }
}

struct ShortcutGuideItem: Identifiable, Hashable {
    let id: String
    let modifiers: ShortcutGuideModifiers
    let keyLabel: String
    let title: String
    let detail: String
    let source: ShortcutGuideSource
    let isAvailable: Bool
    let requiresFunction: Bool
    var keys: [String] {
        (requiresFunction ? ["fn"] : []) + modifiers.displayGlyphs + [keyLabel]
    }
}

struct ShortcutGuideSuggestion: Identifiable, Hashable {
    let label: String
    let count: Int
    var id: String { label }
}

/// One modifier combination inside the all-combinations overview. `isHeld`
/// marks the combination the person is holding right now; it is moved to the
/// top of the sheet and tagged so adding Shift keeps the context visible.
struct ShortcutGuideGroup: Identifiable, Hashable {
    let modifiers: ShortcutGuideModifiers
    let items: [ShortcutGuideItem]
    let isHeld: Bool
    var id: String { modifiers.canonical }
}

enum ShortcutGuideContextKind: Sendable {
    case textInput
    case currentPage
    case unknown
    case preview

    func label(_ strings: ShortcutGuideStrings) -> String {
        switch self {
        case .textInput: return strings.contextTextInput
        case .currentPage: return strings.contextCurrentPage
        case .unknown: return strings.contextUnknown
        case .preview: return strings.previewContext
        }
    }
}

struct ShortcutGuidePresentation {
    let appName: String
    let bundleId: String?
    let languageCode: String
    let contextKind: ShortcutGuideContextKind
    let modifiers: ShortcutGuideModifiers
    /// In overview mode every combination's items are flattened here (used
    /// for totals and the unavailable count); otherwise it is the held one.
    let items: [ShortcutGuideItem]
    /// Non-empty only in overview mode, grouped by modifier combination.
    let groups: [ShortcutGuideGroup]
    let isOverview: Bool
    let menuVerifiedCount: Int
    let appRuleCount: Int
    let universalCount: Int
    let isLoadingMenu: Bool
    let suggestions: [ShortcutGuideSuggestion]
    let appIcon: NSImage?
    let hiddenCount: Int

    var unavailableCount: Int { items.filter { !$0.isAvailable }.count }
    var visibleAvailableCount: Int { items.count - unavailableCount }

    var renderKey: String {
        let itemKey = items.map { "\($0.id)#\($0.title)#\($0.detail)#\($0.source.rawValue)#\($0.isAvailable)#\($0.keys.joined())" }
            .joined(separator: "|")
        let groupKey = groups.map { "\($0.modifiers.canonical):\($0.isHeld ? "held" : "-"):\($0.items.count)" }
            .joined(separator: ",")
        let suggestionKey = suggestions.map { "\($0.label):\($0.count)" }.joined(separator: ",")
        return [
            appName, bundleId ?? "", languageCode, "\(contextKind)", modifiers.canonical,
            isOverview ? "overview" : "exact", groupKey,
            "\(menuVerifiedCount)/\(appRuleCount)/\(universalCount)", isLoadingMenu ? "loading" : "ready",
            "\(hiddenCount)", suggestionKey, itemKey
        ].joined(separator: "§")
    }
}

struct ShortcutGuideContext: Sendable {
    let isTextInput: Bool
    let isSecure: Bool
    let role: String?
    static let unknown = ShortcutGuideContext(isTextInput: false, isSecure: false, role: nil)
    var kind: ShortcutGuideContextKind {
        if isTextInput { return .textInput }
        return role == nil ? .unknown : .currentPage
    }
}

enum ShortcutGuideKeyResolver {
    private static let virtualKeyLabels: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "Tab", kVK_Space: "Space", kVK_Delete: "⌫",
        kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_Help: "?⃝",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"
    ]
    private static let glyphLabels: [Int: String] = [
        0x02: "Tab", 0x04: "↩", 0x09: "Space", 0x0A: "⌦", 0x0B: "↩", 0x17: "⌫",
        0x1B: "⎋", 0x62: "⇞", 0x64: "←", 0x65: "→", 0x67: "?⃝", 0x68: "↑", 0x6A: "↓", 0x6B: "⇟"
    ]

    static func label(char: String?, virtualKey: Int?, glyph: Int?) -> String? {
        if let char, let printable = printableLabel(from: char) { return printable }
        if let virtualKey, let label = virtualKeyLabels[virtualKey] { return label }
        if let glyph, let label = glyphLabels[glyph] { return label }
        if let char, !char.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return char.uppercased() }
        return nil
    }

    private static func printableLabel(from char: String) -> String? {
        guard !char.isEmpty else { return nil }
        if char == " " { return "Space" }
        guard let scalar = char.unicodeScalars.first else { return nil }
        if CharacterSet.controlCharacters.contains(scalar) { return nil }
        if char.count == 1, scalar.properties.isAlphabetic { return char.uppercased() }
        return char
    }
}

enum ShortcutGuidePriorities {
    static func menuPriority(for title: String) -> Double {
        var score = 2.0
        let t = title.lowercased()
        let boosts: [(String, Double)] = [
            ("拷贝", 3.2), ("复制", 3.2), ("copy", 3.2), ("粘贴", 2.9), ("paste", 2.9),
            ("撤销", 2.7), ("undo", 2.7), ("全选", 2.4), ("select all", 2.4),
            ("查找", 2.2), ("find", 2.2), ("剪切", 2.0), ("cut", 2.0),
            ("保存", 1.7), ("save", 1.7), ("新建", 1.5), ("new", 1.5),
            ("重做", 1.5), ("redo", 1.5), ("关闭", 1.2), ("close", 1.2),
            ("刷新", 1.1), ("reload", 1.1)
        ]
        for (pattern, boost) in boosts where t.contains(pattern) {
            score += boost
            break
        }
        return score
    }
}
