// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Reads only the focused control's role/subrole. Text values are never read.
/// Secure event input and secure fields suppress the guide completely.
enum ShortcutGuideContextDetector {
    private static let textRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox", "AXText"
    ]

    static func detect(for app: NSRunningApplication) -> ShortcutGuideContext {
        if IsSecureEventInputEnabled() {
            return ShortcutGuideContext(isTextInput: false, isSecure: true, role: nil)
        }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.06)
        guard let focused = element(appElement, kAXFocusedUIElementAttribute as CFString) else { return .unknown }
        let role = string(focused, kAXRoleAttribute as CFString)
        let subrole = string(focused, kAXSubroleAttribute as CFString)
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" {
            return ShortcutGuideContext(isTextInput: false, isSecure: true, role: role)
        }
        return ShortcutGuideContext(isTextInput: role.map { textRoles.contains($0) } ?? false,
                                    isSecure: false, role: role)
    }

    private static func element(_ element: AXUIElement, _ attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func string(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success, let value else { return nil }
        if let text = value as? String { return text }
        if let text = value as? NSString { return text as String }
        return nil
    }
}

/// Listen-only flags/key monitor. The local monitor returns the original
/// event untouched; the global monitor only observes.
@MainActor
final class ShortcutGuideMonitor {
    var onModifiersChanged: ((ShortcutGuideModifiers) -> Void)?
    var onNonModifierKeyDown: (() -> Void)?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private(set) var isRunning = false
    private let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]

    func start() {
        guard !isRunning else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.route(event)
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.route(event)
        }
        isRunning = true
    }

    func stop() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor); self.globalMonitor = nil }
        isRunning = false
    }

    private func route(_ event: NSEvent) {
        let type = event.type
        let modifiers = ShortcutGuideModifiers(event.modifierFlags)
        Task { @MainActor [weak self] in
            switch type {
            case .flagsChanged: self?.onModifiersChanged?(modifiers)
            case .keyDown: self?.onNonModifierKeyDown?()
            default: break
            }
        }
    }
}
