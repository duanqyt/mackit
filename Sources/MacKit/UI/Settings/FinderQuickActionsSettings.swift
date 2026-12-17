// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct FinderQuickActionsPage: View {
    var body: some View {
        Form {
            FinderQuickActionsSettings()
        }
        .formStyle(.grouped)
    }
}

/// Finder settings section for the two context-menu quick actions. The shared
/// Finder extension is always embedded; the notice explains how to turn it on
/// when it is disabled in System Settings.
struct FinderQuickActionsSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.finderTerminalEnabled) private var terminalEnabled = true
    @AppStorage(DefaultsKey.finderCopyPathEnabled) private var copyPathEnabled = true

    private var strings: FinderQuickActionsStrings {
        FinderQuickActionsStrings.localized(l10n.language.rawValue)
    }

    var body: some View {
        let s = strings
        Section {
            Toggle(s.enableTerminal, isOn: $terminalEnabled)
                .onChange(of: terminalEnabled) { _, _ in
                    FinderQuickActionsService.syncWithPreferences()
                }
            Toggle(s.enableCopyPath, isOn: $copyPathEnabled)
                .onChange(of: copyPathEnabled) { _, _ in
                    FinderQuickActionsService.syncWithPreferences()
                }
            Text(s.description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(FinderNewFileExtensionNotice())
        } header: {
            Text(s.title)
        }
        .onAppear {
            FinderQuickActionsService.syncWithPreferences()
        }
    }
}
