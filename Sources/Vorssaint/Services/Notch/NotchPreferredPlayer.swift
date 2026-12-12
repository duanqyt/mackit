// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The music app the island opens when nothing is playing. `open` only opens
/// it; `openAndPlay` also starts its playback.
enum NotchPreferredPlayer {
    /// Stored when the choice is left to the island.
    static let automatic = ""
    static let known = ["com.spotify.client", "com.apple.Music", "com.netease.163music",
                        "com.soda.music", "com.tencent.QQMusicMac"]
    /// The music app that last actually played. Saved, so quitting the player
    /// or relaunching Vorssaint still leaves the island able to reopen what the
    /// person was listening to.
    static var lastPlayed: String? {
        get { UserDefaults.standard.string(forKey: DefaultsKey.notchLastPlayedPlayer) }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: DefaultsKey.notchLastPlayedPlayer)
            } else {
                UserDefaults.standard.removeObject(forKey: DefaultsKey.notchLastPlayedPlayer)
            }
        }
    }

    static func choice(in defaults: UserDefaults = .standard) -> String {
        let value = defaults.string(forKey: DefaultsKey.notchPreferredPlayer) ?? automatic
        return value.utf8.count <= 256 ? value : automatic
    }

    /// A chosen player wins while it is installed. Otherwise the music app
    /// that played last, then Spotify, then Apple Music.
    static func resolve(choice: String, lastPlayed: String?, isInstalled: (String) -> Bool) -> String? {
        if !choice.isEmpty, isInstalled(choice) { return choice }
        if let lastPlayed, isInstalled(lastPlayed) { return lastPlayed }
        return known.first(where: isInstalled)
    }

    static func current() -> String? {
        resolve(choice: choice(), lastPlayed: lastPlayed) { InstalledApps.url(for: $0) != nil }
    }

    static func remember(_ playback: NotchPlayback?, in sources: [NotchPlaybackSource]) {
        guard let playback, playback.isPlaying, let bundle = playback.track.appBundleIdentifier,
              known.contains(bundle) || sources.contains(where: { $0.bundleIdentifier == bundle && $0.isMusicApp }) else { return }
        if lastPlayed != bundle { lastPlayed = bundle }
    }

    typealias Choice = (bundleID: String, name: String)

    /// The installed choices are a snapshot. A saved choice stays available
    /// before the scan finishes, or when its app is no longer installed.
    static func choices(in installed: [Choice], including chosen: String) -> [Choice] {
        guard !chosen.isEmpty, !installed.contains(where: { $0.bundleID == chosen }) else { return installed }
        return installed + [(chosen, chosen)]
    }

    /// Scan away from the view's main thread. A task that left the screen
    /// while the scan ran cannot publish its late result.
    static func loadInstalled(using load: @escaping @Sendable () -> [Choice] = { installed() }) async -> [Choice]? {
        guard !Task.isCancelled else { return nil }
        let choices = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: load())
            }
        }
        return Task.isCancelled ? nil : choices
    }

    /// The known players that are installed, and any other music app.
    static func installed() -> [Choice] {
        var ids = known.filter { InstalledApps.url(for: $0) != nil }
        for app in InstalledApps.installedApplications(includeSystemApplications: true) {
            guard let id = app.bundleID, !ids.contains(id),
                  Bundle(url: app.url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String == "public.app-category.music"
            else { continue }
            ids.append(id)
        }
        return ids.map { ($0, InstalledApps.name(for: $0)) }
    }

    /// "Open Spotify", for the tooltip and VoiceOver of what opens it.
    static func openTitle(for id: String) -> String {
        return String(format: FeatureStrings.notchMusicExtras(L10n.shared.language).openNamedPlayer, InstalledApps.name(for: id))
    }

    /// Opens the player, once; a second click while it launches is ignored by
    /// Launch Services.
    @discardableResult
    static func open() -> Bool {
        guard let id = current(), let url = InstalledApps.url(for: id), Bundle(url: url)?.bundleIdentifier == id else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    /// Opens the player and starts playback. A player that was not running is
    /// given time to build its menus and restore its last track; its own
    /// Play menu is used so this also works with players that expose no
    /// AppleScript playback command, such as NetEase Cloud Music.
    @discardableResult
    static func openAndPlay() -> Bool {
        guard let id = current(), let url = InstalledApps.url(for: id), Bundle(url: url)?.bundleIdentifier == id else { return false }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first, !app.isTerminated {
            app.activate()
            NotchMusicService.shared.playWhenAvailable(bundleID: id) {
                startPlayback(bundleID: id, attempts: 4)
            }
        } else {
            let configuration = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                guard error == nil else { return }
                DispatchQueue.main.async {
                    NotchMusicService.shared.playWhenAvailable(bundleID: id) {
                        startPlayback(bundleID: id, attempts: 4)
                    }
                }
            }
        }
        return true
    }

    private static let scriptablePlayers: Set<String> = ["com.apple.Music", "com.apple.iTunes", "com.spotify.client"]

    private static func startPlayback(bundleID: String, attempts: Int) {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
              !app.isTerminated else {
            retryStartPlayback(bundleID: bundleID, attempts: attempts, delay: 0.5)
            return
        }
        if NotchPlayerMenuControl.pressPlay(pid: app.processIdentifier) { return }
        if appleScriptPlay(bundleID: bundleID) { return }
        retryStartPlayback(bundleID: bundleID, attempts: attempts, delay: 0.6)
    }

    private static func retryStartPlayback(bundleID: String, attempts: Int, delay: TimeInterval) {
        guard attempts > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            startPlayback(bundleID: bundleID, attempts: attempts - 1)
        }
    }

    /// Apple Music and Spotify understand a standard `play` command. Other
    /// players, NetEase among them, are handled through their Play menu.
    private static func appleScriptPlay(bundleID: String) -> Bool {
        guard scriptablePlayers.contains(bundleID) else { return false }
        var error: NSDictionary?
        let source = "tell application id \"\(bundleID)\" to play"
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil
    }
}
