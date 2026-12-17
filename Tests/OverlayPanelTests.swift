// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// AppKit describes a non-activating panel as a system dialog, which tiling
/// window managers track and list on whichever space is current. The shared
/// panel class is compiled here and created deferred, so no window is shown;
/// each floating surface's own file is read for the class it builds.
enum OverlayPanelTests {
    static func run(_ suite: TestSuite) {
        // The Clipboard History window keeps a title bar strip to drag it by.
        for style: NSWindow.StyleMask in [[.borderless, .nonactivatingPanel],
                                          [.titled, .closable, .fullSizeContentView, .nonactivatingPanel]] {
            let overlay = OverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40),
                                       styleMask: style, backing: .buffered, defer: true)
            suite.expect(overlay.accessibilitySubrole() == .unknown,
                         "a floating overlay describes itself as an undescribed window, so window managers skip it")
            suite.expect(overlay.accessibilityRole() == .window && overlay.isAccessibilityElement(),
                         "a floating overlay stays an accessible window for assistive technology")
        }

        // HUDs, previews, pickers and the menu's positioning helper: none is a
        // document window, and each floats over other apps' windows.
        let surfaces = [
            "Sources/MacKit/App/AppDelegate.swift",
            "Sources/MacKit/UI/PermissionGuideOverlay.swift",
            "Sources/MacKit/UI/QuitProtection/QuitProtectionHUD.swift",
            "Sources/MacKit/Services/QuickTools/QuickToolHUD.swift",
            "Sources/MacKit/Services/QuickTools/CaptureRegionGuide.swift",
            "Sources/MacKit/Services/QuickTools/QuickLauncherService.swift",
            "Sources/MacKit/Services/QuickTools/CameraPreviewService.swift",
            "Sources/MacKit/Services/QuickTools/RecentCaptureService.swift",
            "Sources/MacKit/Services/QuickTools/ScreenshotSelectionController.swift",
            "Sources/MacKit/Services/QuickTools/ScreenshotQuickPreviewController.swift",
            "Sources/MacKit/Services/QuickTools/ScreenshotPinController.swift",
            "Sources/MacKit/Services/QuickTools/QRResultController.swift",
            "Sources/MacKit/Services/QuickTools/ScratchpadService.swift",
            "Sources/MacKit/Services/Snippets/SnippetLibraryService.swift",
            "Sources/MacKit/Services/Clipboard/ClipboardHistoryService.swift",
            "Sources/MacKit/Services/CommandBar/CommandBarService.swift",
            "Sources/MacKit/Services/Switcher/AppSwitcher.swift",
            "Sources/MacKit/Services/RadialMenu/RadialMenuService.swift",
            "Sources/MacKit/Services/RadialMenu/RadialNowPlayingService.swift",
            "Sources/MacKit/Services/DockPreview/DockPreviewService.swift",
            "Sources/MacKit/Services/WindowLayout/WindowLayoutService.swift",
            "Sources/MacKit/Services/DiskImageInstaller/DiskImageInstallerService.swift",
            "Sources/MacKit/Services/Finder/FinderCutPaste.swift",
            "Sources/MacKit/Services/Display/BrightnessOSD.swift",
            "Sources/MacKit/Services/CleaningMode/CleaningModeManager.swift",
            "Sources/MacKit/Services/Recorder/RecorderIndicator.swift",
        ]
        for path in surfaces {
            let source = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            suite.expect(source.range(of: #"\bOverlayPanel\(contentRect|:\s*OverlayPanel\b"#,
                                      options: .regularExpression) != nil
                         && !source.contains("NSPanel(contentRect")
                         && source.range(of: #"class \w+:\s*NSPanel\b"#, options: .regularExpression) == nil,
                         "\(path) builds its floating panels as overlays, which window managers do not list")
        }
    }
}
