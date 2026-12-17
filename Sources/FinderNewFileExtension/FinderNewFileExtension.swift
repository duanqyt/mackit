// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import FinderSync
import notify

@objc(FinderNewFileExtension)
final class FinderNewFileExtension: FIFinderSync {
    private struct Action {
        let id: UUID
        // Finder can omit the toolbar's target in a File Provider folder.
        let directory: URL?
    }

    private enum QuickPending {
        case copy([URL])
        case terminal(URL)
    }

    // Finder serializes menu items. Tags survive; representedObject may not.
    // Never reuse a tag, even when old menu snapshots are discarded.
    private var actions: [Int: Action] = [:]
    private var quickPending: [Int: QuickPending] = [:]
    private var nextTag = 1
    private var volumeWatcher: FinderNewFileVolumeWatcher?

    override init() {
        super.init()
        // Finder manages observation; there is no filesystem crawl.
        volumeWatcher = FinderNewFileVolumeWatcher { FIFinderSyncController.default().directoryURLs = $0 }
    }

    override var toolbarItemName: String {
        let language = FinderNewFileExchange.snapshot()?.language ?? Bundle.main.preferredLocalizations.first ?? "en-US"
        return FinderNewFileStrings.localized(language).title
    }

    override var toolbarItemToolTip: String { toolbarItemName }

    override var toolbarItemImage: NSImage {
        let image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: toolbarItemName) ?? NSImage()
        image.isTemplate = true
        return image
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        let newFileSnapshot = FinderNewFileExchange.snapshot()
        let quickSnapshot = FinderQuickActionExchange.snapshot()
        // Finder owns this menu and follows the Mac's appearance, not the
        // app's own light/dark preference. Finder also re-encodes extension
        // menu images and drops the template flag, so resolve the menu's
        // appearance once and bake that tone into every image.
        let dark = NSApplication.shared.effectiveAppearance
            .bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if actions.count > 256 { actions.removeAll() }
        if quickPending.count > 256 { quickPending.removeAll() }

        if menuKind == .toolbarItemMenu {
            guard let snapshot = newFileSnapshot, snapshot.enabled, !snapshot.entries.isEmpty else { return nil }
            let directory = Self.destination(for: menuKind, snapshot: snapshot,
                                             target: controller.targetedURL,
                                             selection: controller.selectedItemURLs)
            return makeNewFileSubmenu(snapshot: snapshot, directory: directory, dark: dark)
        }

        var topItems: [NSMenuItem] = []
        if let snapshot = newFileSnapshot, snapshot.enabled, !snapshot.entries.isEmpty,
           let directory = Self.destination(for: menuKind, snapshot: snapshot,
                                            target: controller.targetedURL,
                                            selection: controller.selectedItemURLs),
           FinderNewFileRequest.isLocalDirectoryURL(directory) {
            let parent = NSMenuItem(title: FinderNewFileStrings.localized(snapshot.language).title,
                                    action: nil, keyEquivalent: "")
            parent.image = Self.menuImage("doc.badge.plus", dark: dark)
            parent.submenu = makeNewFileSubmenu(snapshot: snapshot, directory: directory, dark: dark)
            topItems.append(parent)
        }
        let quickItems = makeQuickActionItems(snapshot: quickSnapshot, kind: menuKind,
                                              controller: controller, dark: dark)
        if !quickItems.isEmpty {
            if !topItems.isEmpty { topItems.append(.separator()) }
            topItems.append(contentsOf: quickItems)
        }
        guard !topItems.isEmpty else { return nil }
        let menu = NSMenu()
        for item in topItems { menu.addItem(item) }
        return menu
    }

    private func reserveTag() -> Int? {
        guard nextTag < Int.max else { return nil }
        defer { nextTag += 1 }
        return nextTag
    }

    private func makeNewFileSubmenu(snapshot: FinderNewFileSnapshot, directory: URL?, dark: Bool) -> NSMenu {
        let submenu = NSMenu()
        for entry in snapshot.entries {
            guard let tag = reserveTag() else { break }
            let item = NSMenuItem(title: entry.title, action: #selector(create(_:)), keyEquivalent: "")
            item.image = Self.menuImage(entry.symbol, dark: dark)
            item.target = self
            item.tag = tag
            actions[tag] = Action(id: entry.id, directory: directory)
            submenu.addItem(item)
        }
        return submenu
    }
    private func makeQuickActionItems(snapshot: FinderQuickActionSnapshot?, kind: FIMenuKind,
                                      controller: FIFinderSyncController, dark: Bool) -> [NSMenuItem] {
        guard let snapshot, snapshot.enabled,
              snapshot.terminalEnabled || snapshot.copyPathEnabled else { return [] }
        let strings = FinderQuickActionsStrings.localized(snapshot.language)
        let location: FinderQuickActionLocation
        switch kind {
        case .contextualMenuForItems: location = .items
        case .contextualMenuForContainer: location = .container
        case .contextualMenuForSidebar: location = .sidebar
        default: return []
        }
        let target = controller.targetedURL()
        let selection = controller.selectedItemURLs()
        let selected = FinderQuickActionResolver.selection(location: location, target: target,
                                                           selection: selection)
        let isDirectory: (URL) -> Bool = { url in
            var flag: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &flag) { return flag.boolValue }
            return url.hasDirectoryPath
        }
        let isPackage: (URL) -> Bool = { url in
            (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
        }
        var items: [NSMenuItem] = []
        if snapshot.terminalEnabled {
            let directories = FinderQuickActionResolver.terminalDirectories(
                location: location, target: target, selection: selection,
                isDirectory: isDirectory, isPackage: isPackage)
            if !directories.isEmpty {
                let singleFolderName: String? = {
                    guard !selected.isContainer, selected.urls.count == 1,
                          let url = selected.urls.first, isDirectory(url), !isPackage(url) else { return nil }
                    return FinderQuickActionResolver.displayName(url)
                }()
                let title = FinderQuickActionResolver.terminalMenuTitle(
                    directories: directories, isContainer: selected.isContainer,
                    singleFolderName: singleFolderName, strings: strings)
                if directories.count == 1, let directory = directories.first, let tag = reserveTag() {
                    let item = NSMenuItem(title: title, action: #selector(openQuickTerminal(_:)),
                                          keyEquivalent: "")
                    item.image = Self.menuImage("terminal", dark: dark)
                    item.target = self
                    item.tag = tag
                    quickPending[tag] = .terminal(directory)
                    items.append(item)
                } else if directories.count > 1 {
                    let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                    parent.image = Self.menuImage("terminal", dark: dark)
                    let submenu = NSMenu()
                    for directory in directories {
                        guard let tag = reserveTag() else { break }
                        let item = NSMenuItem(
                            title: FinderQuickActionResolver.terminalSubmenuTitle(directory: directory,
                                                                                  strings: strings),
                            action: #selector(openQuickTerminal(_:)), keyEquivalent: "")
                        item.target = self
                        item.tag = tag
                        quickPending[tag] = .terminal(directory)
                        submenu.addItem(item)
                    }
                    parent.submenu = submenu
                    items.append(parent)
                }
            }
        }
        if snapshot.copyPathEnabled, !selected.urls.isEmpty, let tag = reserveTag() {
            let title = FinderQuickActionResolver.copyMenuTitle(
                urls: selected.urls, isContainer: selected.isContainer, strings: strings)
            let item = NSMenuItem(title: title, action: #selector(copyQuickPaths(_:)), keyEquivalent: "")
            item.image = Self.menuImage("doc.on.doc", dark: dark)
            item.target = self
            item.tag = tag
            quickPending[tag] = .copy(selected.urls)
            items.append(item)
        }
        return items
    }

    @objc private func openQuickTerminal(_ item: NSMenuItem) {
        guard case .terminal(let directory)? = quickPending.removeValue(forKey: item.tag),
              let url = FinderQuickActionRequest(action: .openTerminal, directory: directory).url else { return }
        let appURL = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard appURL.pathExtension == "app" else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration) { _, error in
            if let error { NSLog("Vorssaint Finder quick action could not open its host: %@", error.localizedDescription) }
        }
    }

    @objc private func copyQuickPaths(_ item: NSMenuItem) {
        guard case .copy(let urls)? = quickPending.removeValue(forKey: item.tag) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
    }

    /// Finder stops honoring `isTemplate` when it re-encodes extension menu
    /// images, so a plain template symbol would stay black in a dark menu.
    /// Bake the tone into the symbol's palette and clear the template flag.
    static func menuImage(_ name: String, dark: Bool) -> NSImage? {
        let color: NSColor = dark ? .white : .black
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [color]))
        image?.isTemplate = false
        return image
    }

    static func destination(for kind: FIMenuKind, snapshot: FinderNewFileSnapshot,
                            target: () -> URL?, selection: () -> [URL]?) -> URL? {
        // An installed extension still gets menu requests when the feature is off.
        guard snapshot.enabled, !snapshot.entries.isEmpty else { return nil }
        switch kind {
        case .contextualMenuForContainer, .contextualMenuForSidebar:
            return target()
        case .toolbarItemMenu:
            guard let folder = target(), FinderNewFileRequest.isLocalDirectoryURL(folder),
                  let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                  values.isDirectory == true, values.isPackage == false else { return nil }
            return folder
        case .contextualMenuForItems:
            guard let items = selection(), items.count == 1,
                  let item = items.first else { return nil }
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true && values?.isPackage != true { return item }
            if values == nil && item.hasDirectoryPath { return item }
            return item.deletingLastPathComponent()
        default:
            return nil
        }
    }

    @objc private func create(_ item: NSMenuItem) {
        guard let action = actions.removeValue(forKey: item.tag) else { return }
        guard let snapshot = FinderNewFileExchange.snapshot(), snapshot.enabled,
              snapshot.entries.contains(where: { $0.id == action.id }) else { return }
        let request: FinderNewFileRequest
        if let directory = action.directory {
            request = FinderNewFileRequest(customID: action.id, directory: directory)
        } else {
            request = FinderNewFileRequest(choosingDirectoryFor: action.id)
        }
        guard request.isValid() else { return }
        guard let url = request.url else { return }

        let appURL = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard appURL.pathExtension == "app" else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration) { _, error in
            if let error { NSLog("Vorssaint Finder action could not open its host: %@", error.localizedDescription) }
        }
    }
}

/// Finder asks for a menu only inside an observed directory, and a directory
/// on the startup disk does not cover the volumes mounted below it. Keep
/// every visible mount point (network shares, external disks) observed.
final class FinderNewFileVolumeWatcher {
    static let workspaceEvents = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                                  NSWorkspace.didRenameVolumeNotification]
    // NSWorkspace may not report network shares. The kernel reports every
    // mount, unmount and mount point rename.
    static let kernelEvents = [kNotifyVFSMount, kNotifyVFSUnmount, kNotifyVFSUpdate]

    private let workspace: NotificationCenter
    private let mountedVolumes: () -> [URL]
    private let apply: (Set<URL>) -> Void
    private var workspaceObservers: [NSObjectProtocol] = []
    private var kernelTokens: [Int32] = []
    private var observed: Set<URL>?

    init(workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         kernelEvents: [String] = FinderNewFileVolumeWatcher.kernelEvents,
         mountedVolumes: @escaping () -> [URL] = FinderNewFileVolumeWatcher.visibleMountPoints,
         apply: @escaping (Set<URL>) -> Void) {
        self.workspace = workspace
        self.mountedVolumes = mountedVolumes
        self.apply = apply
        refresh()
        for name in Self.workspaceEvents {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refresh()
            })
        }
        for name in kernelEvents {
            var token = NOTIFY_TOKEN_INVALID
            let status = notify_register_dispatch(name, &token, .main) { [weak self] _ in self?.refresh() }
            if status == NOTIFY_STATUS_OK { kernelTokens.append(token) }
        }
    }

    deinit {
        workspaceObservers.forEach(workspace.removeObserver)
        kernelTokens.forEach { notify_cancel($0) }
    }

    /// One mount is reported by both sources; Finder is told once.
    private func refresh() {
        let urls = Self.observedDirectoryURLs(mountedVolumes: mountedVolumes())
        guard urls != observed else { return }
        observed = urls
        apply(urls)
    }

    static func observedDirectoryURLs(mountedVolumes: [URL]) -> Set<URL> {
        var urls: Set<URL> = [
            URL(fileURLWithPath: "/", isDirectory: true),
            URL(fileURLWithPath: "/Volumes", isDirectory: true)
        ]
        urls.formUnion(mountedVolumes)
        return urls
    }

    /// Read the kernel's mount table. FileManager's volume list is cached and
    /// can still be stale when a mount or rename notification arrives. This
    /// returns the cached statistics and never waits for a slow server.
    static func visibleMountPoints() -> [URL] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return [] }
        // Spare entries cover a volume mounted between the two calls.
        var mounts = Array<statfs>(repeating: .init(), count: Int(count) + 8)
        let filled = getfsstat(&mounts, Int32(mounts.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)
        guard filled > 0 else { return [] }
        return mounts.prefix(Int(filled)).compactMap { mount in
            guard mount.f_flags & UInt32(MNT_DONTBROWSE) == 0 else { return nil }
            return withUnsafeBytes(of: mount.f_mntonname) { name in
                name.baseAddress.map {
                    URL(fileURLWithFileSystemRepresentation: $0.assumingMemoryBound(to: CChar.self),
                        isDirectory: true, relativeTo: nil)
                }
            }
        }
    }
}
