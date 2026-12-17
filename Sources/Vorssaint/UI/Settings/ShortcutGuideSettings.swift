// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Section shown at the top of Settings → Shortcuts. The guide is built in
/// (not a hub feature) and stays off until the person enables it here.
struct ShortcutGuideSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.shortcutGuideEnabled) private var enabled = false
    @AppStorage(DefaultsKey.shortcutGuideHoldMilliseconds) private var holdMilliseconds = 220
    @AppStorage(DefaultsKey.shortcutGuideOverviewEnabled) private var overviewEnabled = true

    private var strings: ShortcutGuideStrings {
        ShortcutGuideStrings.localized(l10n.language.rawValue)
    }

    var body: some View {
        let s = strings
        Section {
            Toggle(s.enable, isOn: $enabled)
                .onChange(of: enabled) { _, _ in
                    ShortcutGuideService.shared.syncWithPreferences()
                }
            Stepper(value: Binding(get: { clamp(holdMilliseconds) },
                                   set: { holdMilliseconds = clamp($0) }),
                    in: 150...400, step: 10) {
                Text(String(format: s.holdDelayFormat, clamp(holdMilliseconds)))
            }
            .disabled(!enabled)

            Toggle(s.overviewToggle, isOn: $overviewEnabled)
                .disabled(!enabled)
            Text(s.overviewCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button(s.previewButton) {
                    ShortcutGuideService.shared.showPreview()
                }
                Spacer()
            }
            Text(s.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text(s.findHint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if enabled {
                PermissionRow(kind: .accessibility)
            }
            Text(s.privacyNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text(s.title)
        }
        .settingsFormSectionAnchor(.shortcutGuide)
        .onAppear {
            ShortcutGuideService.shared.syncWithPreferences()
        }
    }

    private func clamp(_ value: Int) -> Int {
        max(150, min(400, value))
    }
}
