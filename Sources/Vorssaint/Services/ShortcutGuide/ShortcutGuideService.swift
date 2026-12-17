// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

/// Built-in shortcut cheat sheet. It is off until enabled in Settings and
/// requires Accessibility; nothing is monitored while disabled or untrusted.
@MainActor
final class ShortcutGuideService {
    static let shared = ShortcutGuideService()

    private let monitor = ShortcutGuideMonitor()
    private let menuIndex = ShortcutGuideMenuIndex.shared
    private let hud = ShortcutGuideHUDController()
    private var observerTokens: [NSObjectProtocol] = []
    private var didStart = false
    private var engineRunning = false
    private var permissionTimer: Timer?

    private var currentModifiers = ShortcutGuideModifiers()
    private var armTask: Task<Void, Never>?
    private var sheetVisible = false
    private var suppressUntilRelease = false
    private var previewActive = false
    private var previewTask: Task<Void, Never>?

    private init() {}

    private var enabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.shortcutGuideEnabled)
    }

    private var holdMilliseconds: Int {
        let raw = UserDefaults.standard.integer(forKey: DefaultsKey.shortcutGuideHoldMilliseconds)
        let value = UserDefaults.standard.object(forKey: DefaultsKey.shortcutGuideHoldMilliseconds) == nil ? 220 : raw
        return max(120, min(500, value))
    }

    private var overviewEnabled: Bool {
        let key = DefaultsKey.shortcutGuideOverviewEnabled
        if UserDefaults.standard.object(forKey: key) == nil { return true }
        return UserDefaults.standard.bool(forKey: key)
    }

    private var languageCode: String {
        L10n.shared.language.rawValue
    }

    // MARK: - Lifecycle

    func start() {
        guard !didStart else {
            syncWithPreferences()
            return
        }
        didStart = true
        installObservers()
        syncWithPreferences()
    }

    func stop() {
        cancelArm()
        cancelPreview()
        permissionTimer?.invalidate()
        permissionTimer = nil
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let defaultCenter = NotificationCenter.default
        for token in observerTokens {
            workspace.removeObserver(token)
            distributed.removeObserver(token)
            defaultCenter.removeObserver(token)
        }
        observerTokens.removeAll()
        monitor.stop()
        engineRunning = false
        hud.teardown()
        sheetVisible = false
        suppressUntilRelease = false
        currentModifiers = []
    }

    func syncWithPreferences() {
        let wanted = enabled
        let trusted = AXIsProcessTrusted()
        if wanted && trusted {
            stopPermissionTimer()
            if !engineRunning { startEngine() }
        } else {
            if engineRunning { stopEngine() }
            if wanted && !trusted {
                startPermissionTimer()
            } else {
                stopPermissionTimer()
            }
        }
    }

    private func startEngine() {
        guard !engineRunning else { return }
        monitor.onModifiersChanged = { [weak self] modifiers in self?.modifiersChanged(modifiers) }
        monitor.onNonModifierKeyDown = { [weak self] in self?.nonModifierKeyDown() }
        monitor.start()
        engineRunning = true
        prewarmCurrentApp()
    }

    private func stopEngine() {
        monitor.stop()
        engineRunning = false
        cancelArm()
        cancelPreview()
        hud.hide()
        sheetVisible = false
        currentModifiers = []
        suppressUntilRelease = false
    }

    private func startPermissionTimer() {
        guard permissionTimer == nil else { return }
        let timer = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.syncWithPreferences() }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    private func stopPermissionTimer() {
        permissionTimer?.invalidate()
        permissionTimer = nil
    }

    // MARK: - Observers

    private func installObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        let defaultCenter = NotificationCenter.default
        let distributed = DistributedNotificationCenter.default()
        observerTokens.append(workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in self?.applicationActivated(app) }
        })
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observerTokens.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.dismissForEnvironment() }
            })
        }
        observerTokens.append(distributed.addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.dismissForEnvironment() }
        })
        observerTokens.append(defaultCenter.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.syncWithPreferences() }
        })
    }

    private func applicationActivated(_ app: NSRunningApplication?) {
        syncWithPreferences()
        cancelArm()
        cancelPreview()
        if sheetVisible {
            hud.hide()
            sheetVisible = false
        }
        currentModifiers = []
        suppressUntilRelease = false
        if engineRunning, let app { prewarm(app) }
    }

    private func dismissForEnvironment() {
        cancelArm()
        cancelPreview()
        if sheetVisible {
            hud.hide()
            sheetVisible = false
        }
        currentModifiers = []
        suppressUntilRelease = false
    }

    // MARK: - Arming

    private func modifiersChanged(_ newModifiers: ShortcutGuideModifiers) {
        guard engineRunning else {
            currentModifiers = []
            return
        }
        if previewActive { cancelPreview() }
        guard !ShortcutCapture.isCapturing, SessionActivity.shared.isActive else {
            cancelArm()
            if sheetVisible { hud.hide(); sheetVisible = false }
            currentModifiers = []
            suppressUntilRelease = false
            return
        }

        currentModifiers = newModifiers
        guard newModifiers.hasTrigger else {
            cancelArm()
            if sheetVisible { hud.hide(); sheetVisible = false }
            suppressUntilRelease = false
            return
        }
        if suppressUntilRelease { return }
        if sheetVisible { updateVisibleSheet(); return }
        guard armTask == nil else { return }

        prewarmCurrentApp()
        let delay = holdMilliseconds
        armTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled else { return }
            self?.armFired()
        }
    }

    private func nonModifierKeyDown() {
        if previewActive {
            cancelPreview()
            return
        }
        guard currentModifiers.hasTrigger || sheetVisible || armTask != nil else { return }
        cancelArm()
        if sheetVisible { hud.hide(); sheetVisible = false }
        suppressUntilRelease = true
    }

    private func cancelArm() {
        armTask?.cancel()
        armTask = nil
    }

    private func armFired() {
        armTask = nil
        guard engineRunning, currentModifiers.hasTrigger, !suppressUntilRelease,
              !ShortcutCapture.isCapturing, SessionActivity.shared.isActive,
              let app = NSWorkspace.shared.frontmostApplication else { return }
        let context = ShortcutGuideContextDetector.detect(for: app)
        if context.isSecure {
            hud.hide()
            sheetVisible = false
            suppressUntilRelease = true
            return
        }
        let language = languageCode
        let cached = menuIndex.cachedRules(for: app, languageCode: language)
        showSheet(makePresentation(app: app, modifiers: currentModifiers, context: context,
                                   languageCode: language, menuRules: cached ?? [],
                                   isLoadingMenu: cached == nil))
        if cached == nil { prewarm(app) }
    }

    private func updateVisibleSheet() {
        guard engineRunning, currentModifiers.hasTrigger,
              let app = NSWorkspace.shared.frontmostApplication else {
            hud.hide(); sheetVisible = false; return
        }
        let context = ShortcutGuideContextDetector.detect(for: app)
        if context.isSecure {
            hud.hide(); sheetVisible = false; suppressUntilRelease = true; return
        }
        let language = languageCode
        let cached = menuIndex.cachedRules(for: app, languageCode: language)
        showSheet(makePresentation(app: app, modifiers: currentModifiers, context: context,
                                   languageCode: language, menuRules: cached ?? [],
                                   isLoadingMenu: cached == nil))
        if cached == nil { prewarm(app) }
    }

    private func showSheet(_ presentation: ShortcutGuidePresentation) {
        hud.show(presentation)
        sheetVisible = true
    }

    // MARK: - Preview

    func showPreview() {
        cancelArm()
        cancelPreview()
        if sheetVisible { hud.hide(); sheetVisible = false }
        let language = languageCode
        let s = ShortcutGuideStrings.localized(language)
        let app = NSWorkspace.shared.frontmostApplication
        let cached = app.flatMap { menuIndex.cachedRules(for: $0, languageCode: language) } ?? []
        let universal = ShortcutGuideRulesCatalog.shared.rules(isTextInput: true, languageCode: language)
        let overview = overviewEnabled
        let groups: [ShortcutGuideGroup]
        let items: [ShortcutGuideItem]
        if overview {
            groups = ShortcutGuideCatalogAggregator.groups(menuRules: cached, universalRules: universal,
                                                           held: [.command])
            items = groups.flatMap(\.items)
        } else {
            groups = []
            items = ShortcutGuideCatalogAggregator.items(for: [.command], menuRules: cached,
                                                         universalRules: universal)
        }
        let menuCount = items.filter { $0.source == .menu }.count
        let appCount = items.filter { $0.source == .appPack }.count
        let suggestions = overview ? [] : ShortcutGuideCatalogAggregator.suggestions(
            excluding: [.command], menuRules: cached, universalRules: universal, limit: 4)
        let presentation = ShortcutGuidePresentation(
            appName: s.previewAppName,
            bundleId: nil,
            languageCode: language,
            contextKind: .preview,
            modifiers: [.command],
            items: items,
            groups: groups,
            isOverview: overview,
            menuVerifiedCount: menuCount,
            appRuleCount: appCount,
            universalCount: items.count - menuCount - appCount,
            isLoadingMenu: false,
            suggestions: suggestions,
            appIcon: NSApp.applicationIconImage,
            hiddenCount: 0
        )
        hud.show(presentation)
        previewActive = true
        previewTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled else { return }
            self?.finishPreview()
        }
    }

    private func finishPreview() {
        previewTask = nil
        guard previewActive else { return }
        previewActive = false
        if !sheetVisible { hud.hide() }
    }

    private func cancelPreview() {
        previewTask?.cancel()
        previewTask = nil
        guard previewActive else { return }
        previewActive = false
        if !sheetVisible { hud.hide() }
    }
    // MARK: - Menu prefetch

    private func prewarmCurrentApp() {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        prewarm(app)
    }

    private func prewarm(_ app: NSRunningApplication) {
        let language = languageCode
        menuIndex.refresh(for: app, languageCode: language, maxAge: 2) { [weak self] result in
            Task { @MainActor [weak self] in
                self?.handleMenuRefresh(result, language: language)
            }
        }
    }

    private func handleMenuRefresh(_ result: ShortcutGuideMenuRefreshResult, language: String) {
        guard engineRunning, sheetVisible, currentModifiers.hasTrigger,
              language == languageCode,
              let front = NSWorkspace.shared.frontmostApplication else { return }
        if let frontBundle = front.bundleIdentifier, let resultBundle = result.bundleId,
           frontBundle != resultBundle { return }
        let context = ShortcutGuideContextDetector.detect(for: front)
        if context.isSecure {
            hud.hide()
            sheetVisible = false
            suppressUntilRelease = true
            return
        }
        showSheet(makePresentation(app: front, modifiers: currentModifiers, context: context,
                                   languageCode: language, menuRules: result.items,
                                   isLoadingMenu: false))
    }

    private func makePresentation(app: NSRunningApplication,
                                  modifiers: ShortcutGuideModifiers,
                                  context: ShortcutGuideContext,
                                  languageCode: String,
                                  menuRules: [ShortcutGuideRule],
                                  isLoadingMenu: Bool) -> ShortcutGuidePresentation {
        let universal = ShortcutGuideRulesCatalog.shared.rules(isTextInput: context.isTextInput,
                                                               bundleId: app.bundleIdentifier,
                                                               languageCode: languageCode)
        let overview = overviewEnabled
        let groups: [ShortcutGuideGroup]
        let items: [ShortcutGuideItem]
        if overview {
            groups = ShortcutGuideCatalogAggregator.groups(menuRules: menuRules, universalRules: universal,
                                                           held: modifiers)
            items = groups.flatMap(\.items)
        } else {
            groups = []
            items = ShortcutGuideCatalogAggregator.items(for: modifiers, menuRules: menuRules,
                                                         universalRules: universal)
        }
        // Exact mode keeps other combinations visible even when the current
        // one has results; overview mode lists them all, so no chips there.
        let suggestions = overview ? [] : ShortcutGuideCatalogAggregator.suggestions(
            excluding: modifiers, menuRules: menuRules, universalRules: universal, limit: 4)
        let menuCount = items.filter { $0.source == .menu }.count
        let appCount = items.filter { $0.source == .appPack }.count
        return ShortcutGuidePresentation(
            appName: app.localizedName ?? "App",
            bundleId: app.bundleIdentifier,
            languageCode: languageCode,
            contextKind: context.kind,
            modifiers: modifiers,
            items: items,
            groups: groups,
            isOverview: overview,
            menuVerifiedCount: menuCount,
            appRuleCount: appCount,
            universalCount: items.count - menuCount - appCount,
            isLoadingMenu: isLoadingMenu,
            suggestions: suggestions,
            appIcon: app.icon,
            hiddenCount: 0
        )
    }
}
