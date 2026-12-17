// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Shared by the app and the Finder extension (the extension cannot load L10n).
struct FinderQuickActionsStrings {
    let title: String
    let description: String
    let enableTerminal: String
    let enableCopyPath: String
    let openCurrentFolderTerminal: String
    let openFolderTerminalFormat: String
    let openEnclosingFolderTerminal: String
    let openInTerminalMenu: String
    let copyCurrentFolderPath: String
    let copyItemPathFormat: String
    let copyItemsPathFormat: String
    let terminalFailed: String

    static func localized(_ code: String) -> Self {
        let normalized = code == "zh-HK" ? "zh-TW" : code
        return table[normalized] ?? table["en-US"]!
    }

    private static let table: [String: Self] = [
        "en-US": .init(
            title: "Finder quick actions",
            description: "Add independent actions to the Finder context menu using Vorssaint’s shared Finder extension. Works on files, folders and window backgrounds; no file is modified.",
            enableTerminal: "Show “Open in Terminal”",
            enableCopyPath: "Show “Copy Absolute Path”",
            openCurrentFolderTerminal: "Open Current Folder in Terminal",
            openFolderTerminalFormat: "Open “%@” in Terminal",
            openEnclosingFolderTerminal: "Open Enclosing Folder in Terminal",
            openInTerminalMenu: "Open in Terminal",
            copyCurrentFolderPath: "Copy Current Folder Path",
            copyItemPathFormat: "Copy Absolute Path of “%@”",
            copyItemsPathFormat: "Copy Absolute Paths of %d Items",
            terminalFailed: "Could not open Terminal at this folder."
        ),
        "zh-Hans": .init(
            title: "Finder 右键快捷操作",
            description: "通过 Vorssaint 共享的访达扩展，在右键菜单中加入独立操作。适用于文件、文件夹和窗口空白处；不会改动任何文件。",
            enableTerminal: "显示“在终端中打开”",
            enableCopyPath: "显示“复制绝对路径”",
            openCurrentFolderTerminal: "在终端中打开当前文件夹",
            openFolderTerminalFormat: "在终端中打开“%@”",
            openEnclosingFolderTerminal: "在终端中打开所在文件夹",
            openInTerminalMenu: "在终端中打开",
            copyCurrentFolderPath: "复制当前文件夹路径",
            copyItemPathFormat: "复制“%@”的绝对路径",
            copyItemsPathFormat: "复制 %d 个项目的绝对路径",
            terminalFailed: "无法在该文件夹打开终端。"
        ),
        "zh-TW": .init(
            title: "Finder 右鍵快速操作",
            description: "透過 Vorssaint 共用的 Finder 延伸功能，在右鍵選單中加入獨立操作。適用於檔案、檔案夾和視窗空白處；不會改動任何檔案。",
            enableTerminal: "顯示「在終端機中開啟」",
            enableCopyPath: "顯示「複製絕對路徑」",
            openCurrentFolderTerminal: "在終端機中開啟目前檔案夾",
            openFolderTerminalFormat: "在終端機中開啟「%@」",
            openEnclosingFolderTerminal: "在終端機中開啟所在的檔案夾",
            openInTerminalMenu: "在終端機中開啟",
            copyCurrentFolderPath: "複製目前檔案夾路徑",
            copyItemPathFormat: "複製「%@」的絕對路徑",
            copyItemsPathFormat: "複製 %d 個項目的絕對路徑",
            terminalFailed: "無法在該檔案夾開啟終端機。"
        )
    ]
}
