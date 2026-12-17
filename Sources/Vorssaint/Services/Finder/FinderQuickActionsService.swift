// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import FinderSync
import Foundation

/// Host side of the two Finder context-menu actions. Preferences are published
/// in the shared read-only domain; terminal requests arrive over the existing
/// Finder URL scheme and are authenticated against the embedded extension.
enum FinderQuickActionsService {
    private static var replayGuard = FinderQuickActionReplayGuard()

    static var terminalEnabled: Bool {
        (UserDefaults.standard.object(forKey: DefaultsKey.finderTerminalEnabled) as? Bool) ?? true
    }

    static var copyPathEnabled: Bool {
        (UserDefaults.standard.object(forKey: DefaultsKey.finderCopyPathEnabled) as? Bool) ?? true
    }

    static func syncWithPreferences() {
        let terminal = terminalEnabled
        let copyPath = copyPathEnabled
        let snapshot = FinderQuickActionSnapshot(
            enabled: terminal || copyPath,
            language: L10n.shared.language.rawValue,
            terminalEnabled: terminal,
            copyPathEnabled: copyPath
        )
        do {
            try FinderQuickActionExchange.publish(snapshot)
        } catch {
            NSLog("Vorssaint Finder quick actions could not share preferences: %@", error.localizedDescription)
        }
    }

    /// Must run inside the Apple-event callback so `currentAppleEvent` still
    /// carries the OS-provided sender audit token.
    static func handleOpenURLs(_ urls: [URL]) {
        let requests = urls.compactMap { FinderQuickActionRequest.decode($0) }
        guard !requests.isEmpty else { return }
        guard FinderNewFileSender.isEmbeddedExtension() else {
            NSLog("Vorssaint Finder quick actions: rejected unauthenticated Apple event")
            return
        }
        for request in requests { handle(request) }
    }

    private static func handle(_ request: FinderQuickActionRequest) {
        guard request.action == .openTerminal, request.isValid(), terminalEnabled,
              FIFinderSyncController.isExtensionEnabled,
              replayGuard.accept(request) else { return }
        let directory = request.directory
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return }
        launchTerminal(at: directory)
    }

    private static func launchTerminal(at directory: URL) {
        guard let terminal = terminalApplicationURL() else {
            showTerminalError()
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([directory], withApplicationAt: terminal, configuration: configuration) { _, error in
            if let error {
                NSLog("Vorssaint quick action could not open Terminal: %@", error.localizedDescription)
                DispatchQueue.main.async { showTerminalError() }
            }
        }
    }

    private static func terminalApplicationURL() -> URL? {
        for path in ["/System/Applications/Utilities/Terminal.app", "/Applications/Utilities/Terminal.app"]
        where FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return nil
    }

    private static func showTerminalError() {
        let message = FinderQuickActionsStrings.localized(L10n.shared.language.rawValue).terminalFailed
        QuickToolHUD.show(icon: "exclamationmark.triangle", message: message)
    }
}
