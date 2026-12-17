// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Foundation

struct ShortcutGuideMenuRefreshResult: Sendable {
    let cacheKey: String
    let bundleId: String?
    let items: [ShortcutGuideRule]
}

/// Reads the frontmost app's AX menu bar off the main thread and keeps a small
/// cache keyed by bundle ID, app version and UI language.
final class ShortcutGuideMenuIndex {
    static let shared = ShortcutGuideMenuIndex()
    private struct Cached { let items: [ShortcutGuideRule]; let createdAt: Date }

    private let queue = DispatchQueue(label: "com.dphonor.mackit.shortcut-guide.menu-index", qos: .userInitiated)
    private let lock = NSLock()
    private var cache: [String: Cached] = [:]
    private init() {}

    static func cacheKey(for app: NSRunningApplication, languageCode: String) -> String {
        let bundleId = app.bundleIdentifier ?? "pid-\(app.processIdentifier)"
        let version: String
        if let url = app.bundleURL, let bundle = Bundle(url: url) {
            let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            version = "\(short).\(build)"
        } else { version = "unversioned" }
        return "\(bundleId)|\(version)|\(languageCode)"
    }

    func cachedRules(for app: NSRunningApplication, languageCode: String) -> [ShortcutGuideRule]? {
        let key = Self.cacheKey(for: app, languageCode: languageCode)
        lock.lock(); defer { lock.unlock() }
        return cache[key]?.items
    }

    func refresh(for app: NSRunningApplication, languageCode: String, maxAge: TimeInterval = 5,
                 completion: @escaping (ShortcutGuideMenuRefreshResult) -> Void) {
        let key = Self.cacheKey(for: app, languageCode: languageCode)
        let bundleId = app.bundleIdentifier
        let pid = app.processIdentifier

        lock.lock()
        if let cached = cache[key], Date().timeIntervalSince(cached.createdAt) < maxAge {
            lock.unlock()
            let result = ShortcutGuideMenuRefreshResult(cacheKey: key, bundleId: bundleId, items: cached.items)
            DispatchQueue.main.async { completion(result) }
            return
        }
        lock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            if let cached = self.cache[key], Date().timeIntervalSince(cached.createdAt) < 1.5 {
                self.lock.unlock()
                let result = ShortcutGuideMenuRefreshResult(cacheKey: key, bundleId: bundleId, items: cached.items)
                DispatchQueue.main.async { completion(result) }
                return
            }
            self.lock.unlock()

            let rules = ShortcutGuideAXMenuEnumerator.enumerate(pid: pid, bundleId: bundleId ?? "pid-\(pid)")
            self.lock.lock()
            self.cache[key] = Cached(items: rules, createdAt: Date())
            if self.cache.count > 24,
               let oldest = self.cache.min(by: { $0.value.createdAt < $1.value.createdAt })?.key,
               oldest != key {
                self.cache.removeValue(forKey: oldest)
            }
            self.lock.unlock()
            let result = ShortcutGuideMenuRefreshResult(cacheKey: key, bundleId: bundleId, items: rules)
            DispatchQueue.main.async { completion(result) }
        }
    }

    func invalidateAll() {
        lock.lock(); cache.removeAll(); lock.unlock()
    }
}

/// Depth-limited AX traversal. Every menu item that carries a shortcut is
/// returned, including items the app currently reports as disabled: those
/// still describe real bindings (Copy while nothing is selected) and are
/// marked `isAvailable == false` instead of disappearing from the sheet.
/// macOS window tiling reports the Fn modifier through a private bit (16);
/// it becomes a "fn" keycap so fn⌃← never poses as the plain ⌃← space switch.
enum ShortcutGuideAXMenuEnumerator {
    private static let maxDepth = 10
    private static let maxNodes = 4000
    private static let knownModifierBits = 0b1111
    private static let functionBit = 0b1_0000

    static func enumerate(pid: pid_t, bundleId: String) -> [ShortcutGuideRule] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let menuBar = element(app, kAXMenuBarAttribute as CFString) else { return [] }
        var remaining = maxNodes
        var rules: [ShortcutGuideRule] = []
        for top in children(of: menuBar) {
            guard remaining > 0 else { break }
            // The Apple menu (localised as "Apple" / "苹果" / "") is included:
            // Force Quit, Lock Screen and Log Out live there and carry real
            // bindings that the aggregator collapses with the general rules.
            collect(from: top, path: [], depth: 0, remaining: &remaining, bundleId: bundleId, into: &rules)
        }
        return rules
    }

    private static func collect(from element: AXUIElement, path: [String], depth: Int,
                                remaining: inout Int, bundleId: String,
                                into rules: inout [ShortcutGuideRule]) {
        guard depth <= maxDepth, remaining > 0 else { return }
        for child in children(of: element) {
            guard remaining > 0 else { return }
            remaining -= 1
            guard let role = string(child, kAXRoleAttribute as CFString) else { continue }
            switch role {
            case "AXMenuItem", "AXMenuBarItem":
                let title = string(child, kAXTitleAttribute as CFString) ?? ""
                if role == "AXMenuItem", !title.isEmpty,
                   let shortcut = shortcutData(for: child) {
                    let enabled = bool(child, kAXEnabledAttribute as CFString) ?? true
                    let menuPath = (path + [title]).joined(separator: " › ")
                    rules.append(ShortcutGuideRule(
                        modifiers: shortcut.modifiers, keyLabel: shortcut.key, title: title,
                        path: menuPath, source: .menu, textOnly: false,
                        priority: ShortcutGuidePriorities.menuPriority(for: title), bundleId: bundleId,
                        isAvailable: enabled, requiresFunction: shortcut.requiresFunction
                    ))
                }
                let next = title.isEmpty ? path : path + [title]
                collect(from: child, path: next, depth: depth + 1, remaining: &remaining,
                        bundleId: bundleId, into: &rules)
            case "AXMenu", "AXMenuBar":
                collect(from: child, path: path, depth: depth + 1, remaining: &remaining,
                        bundleId: bundleId, into: &rules)
            default:
                continue
            }
        }
    }

    private static func shortcutData(for element: AXUIElement)
        -> (modifiers: ShortcutGuideModifiers, key: String, requiresFunction: Bool)? {
        let bits = int(element, kAXMenuItemCmdModifiersAttribute as CFString) ?? 0
        guard bits & ~(knownModifierBits | functionBit) == 0 else { return nil }
        let requiresFunction = bits & functionBit != 0
        let modifiers = ShortcutGuideModifiers(axModifiers: bits & knownModifierBits)
        guard modifiers.hasTrigger else { return nil }
        // Fn appears on the window-tiling commands (⌃ with Shift/Options).
        // A Fn+⌘ item is not a public binding macOS defines; skip it rather
        // than guessing what a private combination means.
        guard !(requiresFunction && modifiers.contains(.command)) else { return nil }
        let char = string(element, kAXMenuItemCmdCharAttribute as CFString)
        let virtualKey = int(element, kAXMenuItemCmdVirtualKeyAttribute as CFString)
        let glyph = int(element, kAXMenuItemCmdGlyphAttribute as CFString)
        guard let key = ShortcutGuideKeyResolver.label(char: char, virtualKey: virtualKey, glyph: glyph) else {
            return nil
        }
        return (modifiers, key, requiresFunction)
    }
    private static func element(_ element: AXUIElement, _ attribute: CFString) -> AXUIElement? {
        guard let value = copy(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        guard let value = copy(element, kAXChildrenAttribute as CFString) else { return [] }
        return (value as? [AXUIElement]) ?? []
    }

    private static func string(_ element: AXUIElement, _ attribute: CFString) -> String? {
        guard let value = copy(element, attribute) else { return nil }
        if let text = value as? String { return text }
        if let text = value as? NSString { return text as String }
        return nil
    }

    private static func int(_ element: AXUIElement, _ attribute: CFString) -> Int? {
        guard let value = copy(element, attribute) else { return nil }
        return (value as? NSNumber)?.intValue
    }

    private static func bool(_ element: AXUIElement, _ attribute: CFString) -> Bool? {
        guard let value = copy(element, attribute) else { return nil }
        return (value as? NSNumber)?.boolValue
    }

    private static func copy(_ element: AXUIElement, _ attribute: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value
    }
}
