// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct ShortcutGuideStrings {
    let title: String
    let description: String
    let enable: String
    let holdDelayFormat: String
    let overviewToggle: String
    let overviewCaption: String
    let findHint: String
    let caption: String
    let privacyNote: String
    let previewButton: String
    let holding: String
    let loadingMenus: String
    let menuVerifiedFormat: String
    let appRulesFormat: String
    let universalRulesFormat: String
    let hintDismissKey: String
    let hintDismissEmpty: String
    let hintLoading: String
    let loadingAppMenus: String
    let emptyTitle: String
    let emptyDetailFormat: String
    let emptySuggestionLead: String
    let emptyNoSuggestion: String
    let footerExactFormat: String
    let overviewFooterFormat: String
    let overviewHint: String
    let groupsLead: String
    let heldTag: String
    let groupEmpty: String
    let footerRight: String
    let overflowFormat: String
    let sourceMenu: String
    let sourceApp: String
    let sourceUniversal: String
    let unavailableTag: String
    let unavailableNoteFormat: String
    let otherCombosLead: String
    let contextTextInput: String
    let contextCurrentPage: String
    let contextUnknown: String
    let suggestionCountFormat: String
    let previewAppName: String
    let previewContext: String

    static func localized(_ code: String) -> Self {
        let normalized = code == "zh-HK" ? "zh-TW" : code
        return table[normalized] ?? table["en-US"]!
    }

    private static let table: [String: Self] = [
        "en-US": .init(
            title: "Shortcut guide",
            description: "Hold Command, Option, or Control to see shortcuts for the current app and text field. In overview mode every combination is listed in one sheet, grouped and scrollable; turn it off for the exact combination only. Temporarily unavailable menu items stay listed and marked.",
            enable: "Enable Shortcut guide",
            holdDelayFormat: "Show after holding %d ms",
            overviewToggle: "Overview mode — list every combination at once",
            overviewCaption: "On: holding a modifier opens one sheet with every combination the app has, grouped; the held combination comes first. Scroll to see the rest. Off: only the held combination is shown.",
            findHint: "Find this page any time: Settings → Keyboard Shortcuts → Shortcut guide, or search “shortcut guide” in Settings or the Command Bar.",
            caption: "Press and hold ⌘, ⌥, or ⌃ inside this window to try it, or open the preview. The sheet does not take focus or intercept keys.",
            privacyNote: "Reads menu shortcuts (including items that are currently unavailable), the focused control’s role, and built-in general/app rules. It never reads text, uses no network, and does not intercept input.",
            previewButton: "Preview sheet",
            holding: "Holding",
            loadingMenus: "Reading menus…",
            menuVerifiedFormat: "Menu verified: %d",
            appRulesFormat: "App rules: %d",
            universalRulesFormat: "General rules: %d",
            hintDismissKey: "Release to hide · press a key to run it",
            hintDismissEmpty: "Release to hide · try another combination",
            hintLoading: "Release to hide · updating",
            loadingAppMenus: "Reading the current app’s menus…",
            emptyTitle: "No shortcuts found for this combination",
            emptyDetailFormat: "Nothing is listed for “%@”.",
            emptySuggestionLead: "Try one of these:",
            emptyNoSuggestion: "Release and try another combination.",
            footerExactFormat: "Exact match “%@” · %d shortcuts",
            overviewFooterFormat: "All combinations · %d groups · %d shortcuts",
            overviewHint: "Release to hide · scroll to see more · press a key to run it",
            groupsLead: "Combos",
            heldTag: "Held now",
            groupEmpty: "No shortcuts bound to this combination",
            footerRight: "No input intercepted",
            overflowFormat: "· %d more off screen",
            sourceMenu: "Menu",
            sourceApp: "App",
            sourceUniversal: "General",
            unavailableTag: "Unavailable",
            unavailableNoteFormat: "· %d unavailable right now",
            otherCombosLead: "Other combos",
            contextTextInput: "Text field",
            contextCurrentPage: "Current page",
            contextUnknown: "Focus unknown",
            suggestionCountFormat: "%d",
            previewAppName: "Vorssaint",
            previewContext: "Preview · text field"
        ),
        "zh-Hans": .init(
            title: "快捷键速查",
            description: "按住 Command、Option 或 Control，查看当前 App 与文本框的快捷键。总览模式下会把该 App 的全部组合分组列在一张可滚动的面板里；关闭后只显示当前按住的组合。暂不可用的菜单项仍会保留并标注。",
            enable: "启用快捷键速查",
            holdDelayFormat: "停按 %d 毫秒后展开",
            overviewToggle: "总览模式：一次列出全部组合",
            overviewCaption: "开启后，按住 ⌘ / ⌥ / ⌃ 会把当前 App 的所有快捷键组合分组列全，正在按住的组合排在最前；用滚轮查看下面的内容。关闭则只显示当前按住的组合。",
            findHint: "以后想调整：Vorssaint 设置 → 键盘快捷键 → 快捷键速查，或在设置搜索 / 命令栏里搜索「快捷键速查」直接跳到这一节。",
            caption: "在此窗口按住 ⌘、⌥ 或 ⌃ 约 0.3 秒即可试用，也可以打开预览。提示层不会抢走焦点，也不会拦截按键。",
            privacyNote: "读取菜单快捷键（含当前暂不可用的菜单项）、焦点控件类型以及内置通用/应用规则；不读取文本，不联网，不拦截输入。",
            previewButton: "预览提示面板",
            holding: "正在按住",
            loadingMenus: "正在读取菜单…",
            menuVerifiedFormat: "菜单已验证 %d 项",
            appRulesFormat: "应用常见 %d 项",
            universalRulesFormat: "通用规则 %d 项",
            hintDismissKey: "松开隐藏 · 按任意键执行并关闭",
            hintDismissEmpty: "松开隐藏 · 换一个组合再试",
            hintLoading: "松开隐藏 · 正在更新",
            loadingAppMenus: "正在读取当前 App 的菜单…",
            emptyTitle: "当前组合没有发现可用快捷键",
            emptyDetailFormat: "按住「%@」没有匹配项。",
            emptySuggestionLead: "可以换成这些组合：",
            emptyNoSuggestion: "松开后换一个组合再试。",
            footerExactFormat: "精确匹配「%@」· %d 项一次列全",
            overviewFooterFormat: "全部组合 · %d 组 · %d 项",
            overviewHint: "松开隐藏 · 滚轮查看其余内容 · 按任意键执行并关闭",
            groupsLead: "组合",
            heldTag: "当前按住",
            groupEmpty: "该组合没有绑定快捷键",
            footerRight: "不拦截输入 · 不改变焦点",
            overflowFormat: "· 另有 %d 项超出屏幕",
            sourceMenu: "菜单",
            sourceApp: "应用",
            sourceUniversal: "通用",
            unavailableTag: "不可用",
            unavailableNoteFormat: "· 其中 %d 项当前不可用",
            otherCombosLead: "其他组合",
            contextTextInput: "文本框内",
            contextCurrentPage: "当前页面",
            contextUnknown: "未识别焦点",
            suggestionCountFormat: "%d 项",
            previewAppName: "Vorssaint",
            previewContext: "预览 · 文本框内"
        ),
        "zh-TW": .init(
            title: "快速鍵速查",
            description: "按住 Command、Option 或 Control，查看目前 App 與文字欄位的快速鍵。總覽模式會把該 App 的全部組合分組列在一張可捲動的面板裡；關閉後只顯示目前按住的組合。暫不可用的選單項目仍會保留並標註。",
            enable: "啟用快速鍵速查",
            holdDelayFormat: "停按 %d 毫秒後展開",
            overviewToggle: "總覽模式：一次列出全部組合",
            overviewCaption: "開啟後，按住 ⌘ / ⌥ / ⌃ 會把目前 App 的所有快速鍵組合分組列全，正在按住的組合排在最前；用滾輪查看下面的內容。關閉則只顯示目前按住的組合。",
            findHint: "之後想調整：Vorssaint 設定 → 鍵盤快速鍵 → 快速鍵速查，或在設定搜尋 / 命令列裡搜尋「快速鍵速查」直接跳到這一節。",
            caption: "在此視窗按住 ⌘、⌥ 或 ⌃ 約 0.3 秒即可試用，也可以開啟預覽。提示層不會搶走焦點，也不會攔截按鍵。",
            privacyNote: "讀取選單快速鍵（含目前暫不可用的選單項目）、焦點控制項類型與內建通用/應用規則；不讀取文字，不連網，不攔截輸入。",
            previewButton: "預覽提示面板",
            holding: "正在按住",
            loadingMenus: "正在讀取選單…",
            menuVerifiedFormat: "選單已驗證 %d 項",
            appRulesFormat: "應用常見 %d 項",
            universalRulesFormat: "通用規則 %d 項",
            hintDismissKey: "鬆開隱藏 · 按任意鍵執行並關閉",
            hintDismissEmpty: "鬆開隱藏 · 換一個組合再試",
            hintLoading: "鬆開隱藏 · 正在更新",
            loadingAppMenus: "正在讀取目前 App 的選單…",
            emptyTitle: "目前組合沒有發現可用快速鍵",
            emptyDetailFormat: "按住「%@」沒有符合項目。",
            emptySuggestionLead: "可以換成這些組合：",
            emptyNoSuggestion: "鬆開後換一個組合再試。",
            footerExactFormat: "精確符合「%@」· %d 項一次列出",
            overviewFooterFormat: "全部組合 · %d 組 · %d 項",
            overviewHint: "鬆開隱藏 · 滾輪查看其餘內容 · 按任意鍵執行並關閉",
            groupsLead: "組合",
            heldTag: "目前按住",
            groupEmpty: "此組合沒有綁定快速鍵",
            footerRight: "不攔截輸入 · 不改變焦點",
            overflowFormat: "· 另有 %d 項超出畫面",
            sourceMenu: "選單",
            sourceApp: "應用",
            sourceUniversal: "通用",
            unavailableTag: "不可用",
            unavailableNoteFormat: "· 其中 %d 項目前不可用",
            otherCombosLead: "其他組合",
            contextTextInput: "文字欄位內",
            contextCurrentPage: "目前頁面",
            contextUnknown: "未識別焦點",
            suggestionCountFormat: "%d 項",
            previewAppName: "Vorssaint",
            previewContext: "預覽 · 文字欄位內"
        ),
    ]
}
