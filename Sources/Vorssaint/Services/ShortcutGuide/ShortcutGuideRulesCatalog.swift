// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Context-aware offline rules. They are labelled "General" in the sheet;
/// live menu items always win when both describe the same chord. The catalog
/// holds macOS system shortcuts, AppKit menu conventions, text-field bindings
/// and per-app common shortcuts (see `ShortcutGuideAppPacks`).
final class ShortcutGuideRulesCatalog {
    static let shared = ShortcutGuideRulesCatalog()
    private let zhRules: [ShortcutGuideRule]
    private let enRules: [ShortcutGuideRule]
    private let zhAppPacks: [String: [ShortcutGuideRule]]
    private let enAppPacks: [String: [ShortcutGuideRule]]

    private init() {
        zhRules = Self.makeRules(english: false)
        enRules = Self.makeRules(english: true)
        zhAppPacks = ShortcutGuideAppPacks.make(english: false)
        enAppPacks = ShortcutGuideAppPacks.make(english: true)
    }

    func rules(isTextInput: Bool, bundleId: String? = nil, languageCode: String) -> [ShortcutGuideRule] {
        let english = !languageCode.lowercased().hasPrefix("zh")
        let base = english ? enRules : zhRules
        var result = base.filter { !$0.textOnly || isTextInput }
        if let bundleId, let pack = (english ? enAppPacks : zhAppPacks)[bundleId] {
            result += pack.filter { !$0.textOnly || isTextInput }
        }
        return result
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

    private static func makeRules(english: Bool) -> [ShortcutGuideRule] {
        var b = ShortcutGuideRuleBuilder(english: english)
        let system = ("系统通用", "System")
        let multiple = ("多输入源时", "Multiple input sources")
        let common = ("常见约定", "Common")
        let text = ("文本框通用", "Text")
        let emacs = ("Emacs 文本键位", "Emacs text")

        // MARK: macOS system-wide shortcuts

        b.add(mods(cmd: true), "Space", "聚焦搜索", "Spotlight Search", system, priority: 4.0)
        b.add(mods(cmd: true), "Tab", "切换到下一个 App", "Switch to Next App", system, priority: 3.8)
        b.add(mods(cmd: true), "`", "切换同一 App 的窗口", "Cycle Windows of Current App", system, priority: 3.2)
        b.add(mods(cmd: true), "H", "隐藏当前 App", "Hide Current App", system, priority: 3.0)
        b.add(mods(cmd: true), "Q", "退出当前 App", "Quit Current App", system, priority: 3.0)
        b.add(mods(cmd: true, shift: true), "3", "截取全屏", "Screenshot Entire Screen", system, priority: 3.0)
        b.add(mods(cmd: true, shift: true), "4", "截取所选区域", "Screenshot Selected Area", system, priority: 2.9)
        b.add(mods(cmd: true, shift: true), "5", "截屏与录屏面板", "Screenshot & Recording Options", system, priority: 2.8)
        b.add(mods(cmd: true, shift: true), "Q", "退出当前用户", "Log Out Current User", system, priority: 2.4)
        b.add(mods(cmd: true, shift: true), "/", "打开菜单搜索", "Search Help Menus", system, priority: 2.6)
        b.add(mods(cmd: true, opt: true), "⎋", "强制退出", "Force Quit Applications", system, priority: 2.8)
        b.add(mods(cmd: true, opt: true), "D", "打开/关闭 Dock 隐藏", "Toggle Dock Hiding", system, priority: 2.5)
        b.add(mods(cmd: true, opt: true), "H", "隐藏其他 App", "Hide Other Apps", system, priority: 2.6)
        b.add(mods(cmd: true, opt: true), "M", "最小化所有窗口", "Minimize All Windows", system, priority: 2.6)
        b.add(mods(cmd: true, opt: true), "Space", "打开 Finder 搜索", "Finder Search", system, priority: 2.8)
        b.add(mods(cmd: true, ctrl: true), "F", "进入/退出全屏幕", "Toggle Full Screen", system, priority: 3.0)
        b.add(mods(cmd: true, ctrl: true), "Q", "锁定屏幕", "Lock Screen", system, priority: 2.8)
        b.add(mods(cmd: true, ctrl: true), "Space", "打开表情与符号面板", "Emoji & Symbols", system, priority: 2.4)
        b.add(mods(cmd: true, ctrl: true), "D", "查询所选词语", "Look Up Selected Word", system, priority: 2.2)
        b.add(mods(cmd: true, shift: true, ctrl: true), "3", "截取全屏到剪贴板", "Screenshot Entire Screen to Clipboard", system, priority: 2.2)
        b.add(mods(cmd: true, shift: true, ctrl: true), "4", "截取所选区域到剪贴板", "Screenshot Selection to Clipboard", system, priority: 2.2)
        b.add(mods(ctrl: true), "↑", "显示调度中心", "Mission Control", system, priority: 3.6)
        b.add(mods(ctrl: true), "↓", "显示当前 App 的所有窗口", "Show All Windows of Current App", system, priority: 3.2)
        b.add(mods(ctrl: true), "←", "切换到左侧空间", "Move One Space Left", system, priority: 3.0)
        b.add(mods(ctrl: true), "→", "切换到右侧空间", "Move One Space Right", system, priority: 3.0)
        b.add(mods(ctrl: true), "Space", "切换上一个输入法", "Select Previous Input Source", multiple, priority: 3.1)
        b.add(mods(opt: true, ctrl: true), "Space", "切换到下一个输入法", "Select Next Input Source", multiple, priority: 2.8)

        // MARK: AppKit menu conventions (live menus override with the app's own titles)

        b.add(mods(cmd: true), "N", "新建", "New", common, priority: 3.0)
        b.add(mods(cmd: true), "O", "打开", "Open", common, priority: 2.9)
        b.add(mods(cmd: true), "S", "保存", "Save", common, priority: 3.2)
        b.add(mods(cmd: true, shift: true), "S", "另存为", "Save As", common, priority: 2.6)
        b.add(mods(cmd: true), "P", "打印", "Print", common, priority: 2.4)
        b.add(mods(cmd: true, shift: true), "P", "页面设置", "Page Setup", common, priority: 2.0)
        b.add(mods(cmd: true), "W", "关闭窗口", "Close Window", common, priority: 3.4)
        b.add(mods(cmd: true, shift: true), "W", "关闭所有窗口", "Close All Windows", common, priority: 2.4)
        b.add(mods(cmd: true), "M", "最小化", "Minimize", common, priority: 2.9)
        b.add(mods(cmd: true), ",", "打开设置", "Open Settings", common, priority: 2.8)
        b.add(mods(cmd: true), "F", "查找", "Find", common, priority: 3.6)
        b.add(mods(cmd: true, opt: true), "F", "查找与替换", "Find & Replace", common, priority: 2.6)
        b.add(mods(cmd: true), "G", "查找下一个", "Find Next", common, priority: 2.8)
        b.add(mods(cmd: true, shift: true), "G", "查找上一个", "Find Previous", common, priority: 2.4)
        b.add(mods(cmd: true), "E", "使用所选内容查找", "Use Selection for Find", common, priority: 2.4)
        b.add(mods(cmd: true, opt: true), "I", "显示检查器", "Show Inspector", common, priority: 2.4)
        b.add(mods(cmd: true, opt: true), "T", "显示/隐藏工具栏", "Show/Hide Toolbar", common, priority: 2.2)

        // MARK: Text-only bindings; never shown outside a text input

        b.add(mods(cmd: true), "C", "拷贝", "Copy", text, textOnly: true, priority: 5.0)
        b.add(mods(cmd: true), "V", "粘贴", "Paste", text, textOnly: true, priority: 4.8)
        b.add(mods(cmd: true), "X", "剪切", "Cut", text, textOnly: true, priority: 4.2)
        b.add(mods(cmd: true), "Z", "撤销", "Undo", text, textOnly: true, priority: 4.5)
        b.add(mods(cmd: true), "A", "全选", "Select All", text, textOnly: true, priority: 4.3)
        b.add(mods(cmd: true, shift: true), "Z", "重做", "Redo", text, textOnly: true, priority: 3.8)
        b.add(mods(cmd: true), "←", "光标到行首", "Move to Beginning of Line", text, textOnly: true, priority: 3.8)
        b.add(mods(cmd: true), "→", "光标到行尾", "Move to End of Line", text, textOnly: true, priority: 3.8)
        b.add(mods(cmd: true), "↑", "光标到文稿开头", "Move to Beginning of Document", text, textOnly: true, priority: 3.2)
        b.add(mods(cmd: true), "↓", "光标到文稿末尾", "Move to End of Document", text, textOnly: true, priority: 3.2)
        b.add(mods(cmd: true), "⌫", "删除到行首", "Delete to Beginning of Line", text, textOnly: true, priority: 3.6)
        b.add(mods(cmd: true), "⌦", "删除到行尾", "Delete to End of Line", text, textOnly: true, priority: 3.2)
        b.add(mods(opt: true), "←", "光标向左移动一个词", "Move Back One Word", text, textOnly: true, priority: 3.8)
        b.add(mods(opt: true), "→", "光标向右移动一个词", "Move Forward One Word", text, textOnly: true, priority: 3.8)
        b.add(mods(opt: true), "↑", "光标移到段落开头", "Move to Beginning of Paragraph", text, textOnly: true, priority: 3.2)
        b.add(mods(opt: true), "↓", "光标移到段落末尾", "Move to End of Paragraph", text, textOnly: true, priority: 3.2)
        b.add(mods(opt: true), "⌫", "删除光标前一个词", "Delete Word Backward", text, textOnly: true, priority: 4.3)
        b.add(mods(opt: true), "⌦", "删除光标后一个词", "Delete Word Forward", text, textOnly: true, priority: 3.8)

        let cmdShift: [(String, String, String)] = [
            ("←", "选择到行首", "Select to Beginning of Line"),
            ("→", "选择到行尾", "Select to End of Line"),
            ("↑", "选择到文稿开头", "Select to Beginning of Document"),
            ("↓", "选择到文稿末尾", "Select to End of Document")
        ]
        for (key, zh, en) in cmdShift {
            b.add(mods(cmd: true, shift: true), key, zh, en, text, textOnly: true, priority: 3.2)
        }
        let optShift: [(String, String, String)] = [
            ("←", "向左扩展选择一个词", "Extend Selection One Word Backward"),
            ("→", "向右扩展选择一个词", "Extend Selection One Word Forward"),
            ("↑", "选择到段落开头", "Select to Beginning of Paragraph"),
            ("↓", "选择到段落末尾", "Select to End of Paragraph")
        ]
        for (key, zh, en) in optShift {
            b.add(mods(shift: true, opt: true), key, zh, en, text, textOnly: true, priority: 3.0)
        }

        // Rich-text editing conventions.
        b.add(mods(cmd: true), "B", "粗体", "Bold", text, textOnly: true, priority: 2.8)
        b.add(mods(cmd: true), "I", "斜体", "Italic", text, textOnly: true, priority: 2.8)
        b.add(mods(cmd: true), "U", "下划线", "Underline", text, textOnly: true, priority: 2.8)
        b.add(mods(cmd: true, opt: true), "C", "拷贝样式", "Copy Style", text, textOnly: true, priority: 2.8)
        b.add(mods(cmd: true, opt: true), "V", "粘贴样式", "Paste Style", text, textOnly: true, priority: 2.8)
        b.add(mods(cmd: true, shift: true), "V", "粘贴并匹配样式", "Paste and Match Style", text, textOnly: true, priority: 2.6)

        // MARK: Cocoa's default Emacs text bindings

        let emacsRules: [(String, String, String, Double)] = [
            ("A", "光标到行首", "Move to Beginning of Line", 2.8),
            ("E", "光标到行尾", "Move to End of Line", 2.8),
            ("B", "光标后退一个字符", "Move Back One Character", 2.4),
            ("F", "光标前进一个字符", "Move Forward One Character", 2.4),
            ("N", "光标下移一行", "Move Down One Line", 2.4),
            ("P", "光标上移一行", "Move Up One Line", 2.4),
            ("D", "删除光标后一个字符", "Delete Character Forward", 2.6),
            ("H", "删除光标前一个字符", "Delete Character Backward", 2.6),
            ("K", "删除到行尾", "Delete to End of Line", 2.8),
            ("Y", "粘贴最近删除的文本", "Yank Most Recently Deleted Text", 2.5),
            ("T", "交换光标两侧字符", "Transpose Characters", 2.2),
            ("L", "将光标所在行居中", "Center Line in View", 2.2)
        ]
        for (key, zh, en, priority) in emacsRules {
            b.add(mods(ctrl: true), key, zh, en, emacs, textOnly: true, priority: priority)
        }
        return b.rules
    }
}

/// Builds a rule in the requested language, so one source line carries both
/// the Chinese and English title. `group` is the two-language path pair; most
/// callers pass the constants declared in `makeRules`.
struct ShortcutGuideRuleBuilder {
    let english: Bool
    var rules: [ShortcutGuideRule] = []

    init(english: Bool) { self.english = english }

    mutating func add(_ m: ShortcutGuideModifiers, _ key: String, _ zh: String, _ en: String,
                      _ path: (String, String), textOnly: Bool = false,
                      source: ShortcutGuideSource = .universal, bundleId: String = "system",
                      priority: Double) {
        rules.append(ShortcutGuideRule(
            modifiers: m, keyLabel: key,
            title: english ? en : zh,
            path: english ? path.1 : path.0,
            source: source, textOnly: textOnly, priority: priority, bundleId: bundleId
        ))
    }
}
