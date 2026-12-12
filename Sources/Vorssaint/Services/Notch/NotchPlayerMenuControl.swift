// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import Foundation

/// Starts a player through its own Play menu. This is the fallback that works
/// for players with no AppleScript playback command, NetEase Cloud Music among
/// them, once Accessibility has been granted to Vorssaint.
enum NotchPlayerMenuControl {
    private static let playTitles: Set<String> = [
        "播放", "Play", "播放/暂停", "Play/Pause", "开始播放", "Resume", "继续播放"
    ]
    private static let controlMenus = ["控制", "control", "playback", "播放", "音乐", "music"]

    static func pressPlay(pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        let application = AXUIElementCreateApplication(pid)
        guard let bar = element(attribute(application, kAXMenuBarAttribute)) else { return false }
        let barItems = elements(attribute(bar, kAXChildrenAttribute))
        let preferred = barItems.filter { item in
            let title = (attribute(item, kAXTitleAttribute) as? String ?? "").lowercased()
            return controlMenus.contains { title.contains($0) }
        }
        for item in preferred where pressPlay(in: item) { return true }
        for item in barItems where pressPlay(in: item) { return true }
        return false
    }

    private static func pressPlay(in menuBarItem: AXUIElement) -> Bool {
        guard let menu = elements(attribute(menuBarItem, kAXChildrenAttribute)).first else { return false }
        let items = elements(attribute(menu, kAXChildrenAttribute))
        for item in items {
            guard let title = attribute(item, kAXTitleAttribute) as? String,
                  playTitles.contains(title) else { continue }
            // A menu of its own is a container, not the command itself.
            guard elements(attribute(item, kAXChildrenAttribute)).isEmpty else { continue }
            if let enabled = attribute(item, kAXEnabledAttribute) as? Bool, !enabled { continue }
            if AXUIElementPerformAction(item, kAXPressAction as CFString) == .success { return true }
        }
        return false
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func element(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private static func elements(_ value: CFTypeRef?) -> [AXUIElement] {
        guard let list = value as? [AnyObject] else { return [] }
        return list.compactMap { item in
            guard CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
            return unsafeBitCast(item, to: AXUIElement.self)
        }
    }
}
