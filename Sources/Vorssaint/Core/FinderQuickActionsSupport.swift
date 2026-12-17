// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import CoreFoundation

struct FinderQuickActionMenuSettings: Codable, Equatable {
    let terminalEnabled: Bool
    let copyPathEnabled: Bool
    var hasAnyAction: Bool { terminalEnabled || copyPathEnabled }
}

struct FinderQuickActionSnapshot: Codable, Equatable {
    let enabled: Bool
    let language: String
    let terminalEnabled: Bool
    let copyPathEnabled: Bool
}

enum FinderQuickActionLocation {
    case items
    case container
    case sidebar
    case toolbar
}

enum FinderQuickActionResolver {
    static func selection(location: FinderQuickActionLocation, target: URL?,
                          selection: [URL]?) -> (urls: [URL], isContainer: Bool) {
        switch location {
        case .container, .sidebar:
            guard let target, FinderNewFileRequest.isLocalDirectoryURL(target) else { return ([], true) }
            return ([target], true)
        case .items:
            // Finder reports the enclosing folder through targetedURL for
            // item menus. The selection is the reliable source for what was
            // clicked; fall back to the target only when nothing is selected.
            let candidates: [URL]
            if let selected = selection, !selected.isEmpty {
                candidates = selected
            } else if let target {
                candidates = [target]
            } else {
                candidates = []
            }
            var seen = Set<String>()
            let urls = candidates.filter {
                FinderNewFileRequest.isLocalDirectoryURL($0) && seen.insert($0.standardizedFileURL.path).inserted
            }
            return (urls, false)
        case .toolbar:
            return ([], false)
        }
    }

    static func terminalDirectories(location: FinderQuickActionLocation, target: URL?,
                                    selection: [URL]?,
                                    isDirectory: (URL) -> Bool,
                                    isPackage: (URL) -> Bool = { _ in false }) -> [URL] {
        let chosen = FinderQuickActionResolver.selection(location: location, target: target, selection: selection).urls
        var seen = Set<String>()
        var result: [URL] = []
        for url in chosen {
            let directory: URL
            if isDirectory(url), !isPackage(url) {
                directory = url
            } else {
                directory = url.deletingLastPathComponent()
            }
            guard FinderNewFileRequest.isLocalDirectoryURL(directory) else { continue }
            if seen.insert(directory.standardizedFileURL.path).inserted {
                result.append(directory)
            }
        }
        return result
    }

    static func copyMenuTitle(urls: [URL], isContainer: Bool,
                              strings: FinderQuickActionsStrings) -> String {
        if isContainer { return strings.copyCurrentFolderPath }
        if urls.count == 1 {
            return String(format: strings.copyItemPathFormat, displayName(urls[0]))
        }
        return String(format: strings.copyItemsPathFormat, urls.count)
    }

    static func terminalMenuTitle(directories: [URL], isContainer: Bool,
                                  singleFolderName: String?,
                                  strings: FinderQuickActionsStrings) -> String {
        if isContainer { return strings.openCurrentFolderTerminal }
        if directories.count > 1 { return strings.openInTerminalMenu }
        if let singleFolderName {
            return String(format: strings.openFolderTerminalFormat, singleFolderName)
        }
        return strings.openEnclosingFolderTerminal
    }

    static func terminalSubmenuTitle(directory: URL,
                                     strings: FinderQuickActionsStrings) -> String {
        String(format: strings.openFolderTerminalFormat, displayName(directory))
    }

    static func displayName(_ url: URL) -> String {
        url.path == "/" ? "/" : url.lastPathComponent
    }
}

struct FinderQuickActionRequest: Codable, Equatable {
    enum Action: String, Codable { case openTerminal }
    let id: UUID
    let action: Action
    let directory: URL
    let createdAt: Date

    init(action: Action = .openTerminal, directory: URL, id: UUID = UUID(), createdAt: Date = Date()) {
        self.id = id
        self.action = action
        self.directory = directory
        self.createdAt = createdAt
    }

    static let maximumAge: TimeInterval = 60
    static let maximumPayloadBytes = 4_096

    func isValid(now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(createdAt)
        return age >= -2 && age <= Self.maximumAge
            && FinderNewFileRequest.isLocalDirectoryURL(directory)
    }

    var url: URL? {
        guard isValid(), let data = try? JSONEncoder().encode(self),
              data.count <= Self.maximumPayloadBytes else { return nil }
        var parts = URLComponents()
        parts.scheme = FinderNewFileRequest.scheme
        parts.host = "quick-action"
        parts.queryItems = [URLQueryItem(name: "request", value: data.base64EncodedString())]
        guard let url = parts.url, url.absoluteString.utf8.count <= 8_192 else { return nil }
        return url
    }

    static func decode(_ url: URL, now: Date = Date()) -> Self? {
        guard url.absoluteString.utf8.count <= 8_192,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == scheme, parts.host == "quick-action", parts.path.isEmpty,
              parts.fragment == nil, parts.user == nil, parts.password == nil, parts.port == nil,
              let query = parts.queryItems, query.count == 1, query[0].name == "request",
              let value = query[0].value, let data = Data(base64Encoded: value),
              data.count <= maximumPayloadBytes,
              let request = try? JSONDecoder().decode(Self.self, from: data),
              request.isValid(now: now) else { return nil }
        return request
    }

    private static var scheme: String { FinderNewFileRequest.scheme }
}

/// Presentation data for the two quick actions. Separate from New File's
/// snapshot so either feature's menu can be toggled without rewriting the
/// other's data. Same read-only preference domain and entitlement.
enum FinderQuickActionExchange {
    private static var domain: CFString {
        #if VORSSAINT_DEVELOPMENT
        return "com.vorssaint.utils.dev.finder-new-file-menu" as CFString
        #else
        return "com.vorssaint.utils.finder-new-file-menu" as CFString
        #endif
    }

    private static let snapshotKey = "quickActionsSnapshot" as CFString

    static func publish(_ snapshot: FinderQuickActionSnapshot) throws {
        let data = try JSONEncoder().encode(snapshot)
        CFPreferencesSetValue(snapshotKey, data as CFData, domain,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        else { throw CocoaError(.fileWriteUnknown) }
    }

    static func snapshot() -> FinderQuickActionSnapshot? {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let data = CFPreferencesCopyValue(snapshotKey, domain, kCFPreferencesCurrentUser,
                                                kCFPreferencesAnyHost) as? Data,
              data.count <= 16_384 else { return nil }
        return try? JSONDecoder().decode(FinderQuickActionSnapshot.self, from: data)
    }

    static func removeSnapshot() {
        CFPreferencesSetValue(snapshotKey, nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
}

struct FinderQuickActionReplayGuard {
    private var seen: [UUID: Date] = [:]

    mutating func accept(_ request: FinderQuickActionRequest, now: Date = Date()) -> Bool {
        guard request.isValid(now: now) else { return false }
        seen = seen.filter { $0.value >= now }
        guard seen[request.id] == nil, seen.count < 512 else { return false }
        seen[request.id] = request.createdAt.addingTimeInterval(FinderQuickActionRequest.maximumAge)
        return true
    }
}