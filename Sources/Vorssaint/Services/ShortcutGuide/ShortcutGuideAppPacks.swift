// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Common shortcuts for the apps people use most, used as a labelled
/// fallback next to the live menu. They are shown as "App" in the sheet, so a
/// missing or version-specific menu never hides the everyday bindings — and a
/// live menu item always wins when the two disagree.
enum ShortcutGuideAppPacks {
    static let browserBundleIds: [String] = [
        "com.google.Chrome", "com.apple.Safari", "com.microsoft.edgemac",
        "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
        "company.thebrowser.Browser"
    ]
    static let terminalBundleIds: [String] = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty", "com.mitchellh.ghostty"
    ]

    static func make(english: Bool) -> [String: [ShortcutGuideRule]] {
        var result: [String: [ShortcutGuideRule]] = [:]
        result["com.apple.finder"] = finder(english: english)
        let browserRules = browsers(english: english)
        for id in browserBundleIds {
            result[id] = browserRules.map { reapplied($0, bundleId: id) }
        }
        let terminalRules = terminal(english: english)
        for id in terminalBundleIds {
            result[id] = terminalRules.map { reapplied($0, bundleId: id) }
        }
        return result
    }

    private static func reapplied(_ rule: ShortcutGuideRule, bundleId: String) -> ShortcutGuideRule {
        ShortcutGuideRule(modifiers: rule.modifiers, keyLabel: rule.keyLabel, title: rule.title,
                          path: rule.path, source: rule.source, textOnly: rule.textOnly,
                          priority: rule.priority, bundleId: bundleId, isAvailable: rule.isAvailable,
                          requiresFunction: rule.requiresFunction)
    }

    private static func mods(cmd: Bool = false, shift: Bool = false, opt: Bool = false,
                             ctrl: Bool = false) -> ShortcutGuideModifiers {
        var set: ShortcutGuideModifiers = []
        if cmd { set.insert(.command) }
        if shift { set.insert(.shift) }
        if opt { set.insert(.option) }
        if ctrl { set.insert(.control) }
        return set
    }

    // MARK: Finder

    private static func finder(english: Bool) -> [ShortcutGuideRule] {
        var b = ShortcutGuideRuleBuilder(english: english)
        let p = ("访达常见", "Finder common")
        let id = "com.apple.finder"
        func add(_ m: ShortcutGuideModifiers, _ key: String, _ zh: String, _ en: String, _ priority: Double) {
            b.add(m, key, zh, en, p, source: .appPack, bundleId: id, priority: priority)
        }
        add(mods(cmd: true), "N", "新建访达窗口", "New Finder Window", 3.2)
        add(mods(cmd: true, shift: true), "N", "新建文件夹", "New Folder", 4.0)
        add(mods(cmd: true), "T", "新建标签页", "New Tab", 3.6)
        add(mods(cmd: true), "W", "关闭标签页", "Close Tab", 3.2)
        add(mods(cmd: true, shift: true), "W", "关闭窗口", "Close Window", 3.0)
        add(mods(cmd: true, opt: true), "W", "全部关闭", "Close All", 2.4)
        add(mods(cmd: true), "I", "显示简介", "Get Info", 3.6)
        add(mods(cmd: true, opt: true), "I", "显示检查器", "Show Inspector", 2.6)
        add(mods(cmd: true), "D", "复制", "Duplicate", 3.4)
        add(mods(cmd: true), "L", "制作替身", "Make Alias", 2.4)
        add(mods(cmd: true), "Y", "快速查看", "Quick Look", 3.8)
        add(mods(cmd: true), "⌫", "移到废纸篓", "Move to Trash", 4.2)
        add(mods(cmd: true, shift: true), "⌫", "清倒废纸篓", "Empty Trash", 2.6)
        add(mods(cmd: true), "F", "搜索", "Search", 3.6)
        add(mods(cmd: true, shift: true), "G", "前往文件夹", "Go to Folder", 3.8)
        add(mods(cmd: true), "K", "连接服务器", "Connect to Server", 2.4)
        add(mods(cmd: true, shift: true), "H", "个人文件夹", "Home Folder", 2.6)
        add(mods(cmd: true, shift: true), "D", "桌面", "Desktop", 2.6)
        add(mods(cmd: true, shift: true), "O", "文稿", "Documents", 2.6)
        add(mods(cmd: true, opt: true), "L", "下载", "Downloads", 2.6)
        add(mods(cmd: true, shift: true), "A", "应用程序", "Applications", 2.6)
        add(mods(cmd: true, shift: true), "U", "实用工具", "Utilities", 2.2)
        add(mods(cmd: true, shift: true), "I", "iCloud 云盘", "iCloud Drive", 2.2)
        add(mods(cmd: true, shift: true), "C", "电脑", "Computer", 2.2)
        add(mods(cmd: true, shift: true), "K", "网络", "Network", 2.0)
        add(mods(cmd: true, shift: true), "R", "隔空投送", "AirDrop", 2.0)
        add(mods(cmd: true), "1", "图标视图", "Icon View", 2.8)
        add(mods(cmd: true), "2", "列表视图", "List View", 2.8)
        add(mods(cmd: true), "3", "分栏视图", "Column View", 2.8)
        add(mods(cmd: true), "4", "画廊视图", "Gallery View", 2.8)
        add(mods(cmd: true), "J", "查看显示选项", "Show View Options", 2.2)
        add(mods(cmd: true, shift: true), ".", "显示/隐藏隐藏文件", "Toggle Hidden Files", 2.4)
        add(mods(cmd: true), "[", "后退", "Back", 3.2)
        add(mods(cmd: true), "]", "前进", "Forward", 3.2)
        add(mods(cmd: true), "↑", "打开上一级文件夹", "Enclosing Folder", 3.4)
        add(mods(cmd: true), "↓", "打开所选项目", "Open Selected Item", 3.0)
        add(mods(cmd: true, opt: true), "C", "拷贝路径名称", "Copy as Pathname", 2.6)
        add(mods(cmd: true, opt: true), "V", "将项目移到这里", "Move Items Here", 2.6)
        add(mods(cmd: true), "E", "推出", "Eject", 2.2)
        add(mods(cmd: true), "Z", "撤销", "Undo", 3.2)
        add(mods(cmd: true, shift: true), "Z", "重做", "Redo", 2.8)
        add(mods(cmd: true), "A", "全选", "Select All", 3.2)
        add(mods(cmd: true), "C", "拷贝", "Copy", 3.8)
        add(mods(cmd: true), "V", "粘贴", "Paste", 3.6)
        add(mods(cmd: true), "O", "打开", "Open", 3.0)
        add(mods(cmd: true), "M", "最小化", "Minimize", 2.6)
        add(mods(cmd: true), "H", "隐藏访达", "Hide Finder", 2.4)
        add(mods(cmd: true), "P", "打印", "Print", 2.2)
        return b.rules
    }

    // MARK: Browsers (Chromium family, Safari, Edge, Brave, Opera, Vivaldi, Arc)

    private static func browsers(english: Bool) -> [ShortcutGuideRule] {
        var b = ShortcutGuideRuleBuilder(english: english)
        let p = ("浏览器常见", "Browser common")
        let id = "browser"
        func add(_ m: ShortcutGuideModifiers, _ key: String, _ zh: String, _ en: String, _ priority: Double) {
            b.add(m, key, zh, en, p, source: .appPack, bundleId: id, priority: priority)
        }
        add(mods(cmd: true), "L", "聚焦地址栏", "Focus Address Bar", 4.5)
        add(mods(cmd: true), "T", "新建标签页", "New Tab", 4.3)
        add(mods(cmd: true), "W", "关闭标签页", "Close Tab", 3.8)
        add(mods(cmd: true, shift: true), "W", "关闭窗口", "Close Window", 3.2)
        add(mods(cmd: true), "N", "新建窗口", "New Window", 3.6)
        add(mods(cmd: true, shift: true), "N", "新建无痕窗口", "New Private Window", 2.8)
        add(mods(cmd: true), "R", "重新加载页面", "Reload Page", 4.2)
        add(mods(cmd: true), "D", "添加书签", "Bookmark This Page", 3.4)
        add(mods(cmd: true, opt: true), "B", "打开书签管理器", "Bookmark Manager", 2.6)
        add(mods(cmd: true, shift: true), "B", "显示/隐藏书签栏", "Show/Hide Bookmarks Bar", 2.6)
        add(mods(cmd: true), "Y", "打开历史记录", "History", 2.8)
        add(mods(cmd: true), "F", "在页面中查找", "Find in Page", 3.8)
        add(mods(cmd: true), "G", "查找下一个", "Find Next", 3.0)
        add(mods(cmd: true), "E", "使用所选内容查找", "Use Selection for Find", 2.8)
        add(mods(cmd: true), "+", "放大页面", "Zoom In", 3.4)
        add(mods(cmd: true), "-", "缩小页面", "Zoom Out", 3.4)
        add(mods(cmd: true), "0", "实际大小", "Actual Size", 3.0)
        add(mods(cmd: true), "[", "后退", "Back", 3.8)
        add(mods(cmd: true), "]", "前进", "Forward", 3.8)
        for index in 1...9 {
            add(mods(cmd: true), "\(index)", "切换到第 \(index) 个标签页", "Switch to Tab \(index)", 2.4)
        }
        add(mods(ctrl: true), "Tab", "下一个标签页", "Next Tab", 3.4)
        add(mods(shift: true, ctrl: true), "Tab", "上一个标签页", "Previous Tab", 3.4)
        add(mods(cmd: true, shift: true), "[", "上一个标签页", "Previous Tab", 2.6)
        add(mods(cmd: true, shift: true), "]", "下一个标签页", "Next Tab", 2.6)
        add(mods(cmd: true, opt: true), "U", "查看页面源代码", "View Page Source", 2.4)
        add(mods(cmd: true, opt: true), "I", "打开网页检查器", "Open Web Inspector", 2.6)
        add(mods(cmd: true), "P", "打印", "Print", 2.6)
        add(mods(cmd: true), "S", "保存网页", "Save Page", 2.6)
        add(mods(cmd: true), "O", "打开文件", "Open File", 2.4)
        add(mods(cmd: true), ",", "打开设置", "Open Settings", 2.4)
        return b.rules
    }

    // MARK: Terminals

    private static func terminal(english: Bool) -> [ShortcutGuideRule] {
        var b = ShortcutGuideRuleBuilder(english: english)
        let p = ("终端常见", "Terminal common")
        let id = "terminal"
        func add(_ m: ShortcutGuideModifiers, _ key: String, _ zh: String, _ en: String, _ priority: Double) {
            b.add(m, key, zh, en, p, source: .appPack, bundleId: id, priority: priority)
        }
        add(mods(cmd: true), "N", "新建窗口", "New Window", 3.6)
        add(mods(cmd: true), "T", "新建标签页", "New Tab", 4.0)
        add(mods(cmd: true), "W", "关闭标签页", "Close Tab", 3.8)
        add(mods(cmd: true, shift: true), "W", "关闭窗口", "Close Window", 3.2)
        add(mods(cmd: true), "K", "清屏", "Clear Screen", 3.8)
        add(mods(cmd: true), "+", "放大字体", "Increase Font Size", 3.2)
        add(mods(cmd: true), "-", "缩小字体", "Decrease Font Size", 3.2)
        add(mods(cmd: true), "0", "恢复默认字体大小", "Default Font Size", 2.8)
        add(mods(cmd: true), "F", "查找", "Find", 3.6)
        add(mods(cmd: true), "G", "查找下一个", "Find Next", 3.0)
        add(mods(cmd: true, shift: true), "G", "查找上一个", "Find Previous", 3.0)
        add(mods(cmd: true), "E", "使用所选内容查找", "Use Selection for Find", 2.6)
        add(mods(cmd: true), "I", "显示检查器", "Show Inspector", 2.4)
        return b.rules
    }
}
