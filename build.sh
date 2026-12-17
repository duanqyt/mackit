#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

# Builds MacKit, assembles the .app bundle, signs it and (with --install)
# installs it into /Applications.
#
# The bundle is staged in a temporary directory outside ~/Documents: folders synced
# by File Provider gain xattrs (com.apple.provenance etc.) that invalidate codesign.
set -euo pipefail
cd "$(dirname "$0")"

# The icon catalog and the bundle are staged in temp dirs; sweep both however
# the script ends.
ICON_TMP=""
STAGE_TMP=""

cleanup() {
    [[ -n "$ICON_TMP" ]] && rm -rf "$ICON_TMP"
    [[ -n "$STAGE_TMP" ]] && rm -rf "$STAGE_TMP"
    return 0
}
trap cleanup EXIT
# zsh runs the EXIT trap when the script is hung up, but not when it is
# interrupted or terminated; route those through exit so a Ctrl-C partway
# into the build sweeps like any other ending.
trap 'exit 1' INT TERM HUP

# Flags: --dev builds the local-only "MacKit (Developer)" variant (its own
# bundle id, so it coexists with the official app); --install puts it in /Applications.
DEV=0
INSTALL=0
TEST=0
TEST_ARGS=()
for arg in "$@"; do
    case "$arg" in
        --dev)     DEV=1 ;;
        --install) INSTALL=1 ;;
        --test)    TEST=1 ;;
        --test-suite=*) TEST=1; TEST_ARGS+=("--suite=${arg#*=}") ;;
        --list-tests) TEST=1; TEST_ARGS+=(--list) ;;
    esac
done

if (( DEV )); then
    APP_NAME="MacKit (Developer)"
    EXECUTABLE="MacKitDeveloper"
    APP_BUNDLE_ID="com.dphonor.mackit.dev"
    BUILD_VARIANT_FLAGS=(-D MACKIT_DEVELOPMENT)
    APP_OPTIMIZATION_FLAGS=(-Onone)
    BUILD_CONFIGURATION="debug"
else
    APP_NAME="MacKit"
    EXECUTABLE="MacKit"
    APP_BUNDLE_ID="com.dphonor.mackit"
    BUILD_VARIANT_FLAGS=()
    APP_OPTIMIZATION_FLAGS=(-O)
    BUILD_CONFIGURATION="release"
fi
FAN_HELPER_ID="$APP_BUNDLE_ID.fan-control"
# Now Playing is read through /usr/bin/perl loading this library; see
# Sources/NowPlayingAdapter. Staged under Contents/Frameworks, signed on its own.
NOW_PLAYING_ADAPTER_ID="$APP_BUNDLE_ID.now-playing"
NOW_PLAYING_ADAPTER="libMacKitNowPlaying.dylib"
TARGET="arm64-apple-macosx14.0"
ENTITLEMENTS="Resources/MacKit.entitlements"
LEGACY_IDENTITY="MacKit Utils Signing"

developer_id_identity() {
    security find-identity -v -p codesigning 2>/dev/null \
        | grep 'Developer ID Application' \
        | head -1 \
        | sed -E 's/.*"(.*)".*/\1/' || true
}

# A find-identity listing also names certificates codesign then rejects (an
# expired one fails the build with errSecInternalComponent), and -v excludes
# every self-signed one; ask codesign itself with a throwaway copy of /bin/echo.
legacy_identity_installed() {
    local probe signed=1
    # A locked keychain still lists its identities but cannot sign with them,
    # and this one is locked after every reboot; unlock it before asking.
    security unlock-keychain -p mackit-signing \
        "$HOME/Library/Keychains/mackit-signing.keychain-db" 2>/dev/null || true
    probe="$(mktemp)"
    cp /bin/echo "$probe"
    /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$probe" \
        >/dev/null 2>&1 && signed=0
    rm -f "$probe"
    return $signed
}

# Any build that lands in /Applications needs a stable signature, not just the
# Developer one: macOS ties Accessibility and Screen Recording grants to the
# exact binary hash, so an ad-hoc rebuild orphans them while System Settings
# keeps showing them as granted, and no new prompt ever appears. A plain
# --install strands them under the released bundle id, on the app the user
# actually relies on. When no identity is installed, create the stable local one
# up front instead of falling through to ad-hoc — setup-signing.sh is free,
# offline and idempotent. Gating on the install rather than the variant keeps
# this off CI, where neither ci.yml nor release.yml passes --install.
if (( DEV || INSTALL )) && [[ -z "$(developer_id_identity)" ]] \
    && ! legacy_identity_installed; then
    echo "▸ No signing identity installed; creating the stable local one…"
    if ! ./Tools/setup-signing.sh; then
        echo "  ⚠ Tools/setup-signing.sh failed; signing ad-hoc instead." >&2
        echo "    Accessibility and Screen Recording grants will not survive rebuilds:" >&2
        echo "    System Settings will show them as granted while the app is not trusted." >&2
        echo "    After fixing the identity, clear the stale grant once with:" >&2
        echo "      tccutil reset Accessibility $APP_BUNDLE_ID" >&2
    fi
fi

codesign_with_timestamp_retry() {
    local attempt
    for attempt in 1 2 3; do
        if /usr/bin/codesign "$@"; then
            return 0
        fi
        if (( attempt < 3 )); then
            echo "  Developer ID signing failed; retrying ($((attempt + 1))/3)"
            sleep "$attempt"
        fi
    done
    return 1
}

write_swift_output_file_map() {
    local output_file="$1"
    local object_dir="$2"
    shift 2
    local source artifact

    {
        print -r -- "{"
        print -r -- "  \"\": {"
        print -r -- "    \"swift-dependencies\": \"$object_dir/master.swiftdeps\""
        print -r -- "  }"
        for source in "$@"; do
            artifact="${source//\//__}"
            artifact="${artifact%.swift}"
            print -r -- ","
            print -r -- "  \"$source\": {"
            print -r -- "    \"object\": \"$object_dir/$artifact.o\","
            print -r -- "    \"swift-dependencies\": \"$object_dir/$artifact.swiftdeps\""
            print -r -- "  }"
        done
        print -r -- "}"
    } > "$output_file"
}

sign_finder_new_file_extension() {
    local extension="$1/Contents/PlugIns/MacKitFinderNewFile.appex"
    local identity="$2"
    [[ -d "$extension" ]] || return 0
    local options=(--force --strip-disallowed-xattrs
        --entitlements "$extension/Contents/Resources/Signing.entitlements" --sign "$identity")
    if [[ "${3:-0}" == "1" ]]; then
        codesign_with_timestamp_retry "${options[@]}" --options runtime --timestamp "$extension"
    else
        /usr/bin/codesign "${options[@]}" "$extension"
    fi
    /usr/bin/codesign --verify --strict "$extension"
}

finalize_installed_bundle_after_child() {
    local bundle="$1"
    local helper="$bundle/Contents/Library/LaunchServices/$FAN_HELPER_ID"
    local adapter="$bundle/Contents/Frameworks/$NOW_PLAYING_ADAPTER"
    local devid
    devid="$(developer_id_identity)"

    echo "▸ Finalizing installed signature…"
    sleep 3
    if [[ -n "$devid" ]]; then
        sign_finder_new_file_extension "$bundle" "$devid" 1
        [[ -f "$helper" ]] && codesign_with_timestamp_retry --force --strip-disallowed-xattrs \
            --options runtime --timestamp --identifier "$FAN_HELPER_ID" --sign "$devid" "$helper"
        [[ -f "$adapter" ]] && codesign_with_timestamp_retry --force --strip-disallowed-xattrs \
            --options runtime --timestamp --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$devid" "$adapter"
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --entitlements "$bundle/Contents/Resources/Signing.entitlements" --sign "$devid" "$bundle"
    elif legacy_identity_installed; then
        sign_finder_new_file_extension "$bundle" "$LEGACY_IDENTITY"
        [[ -f "$helper" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$FAN_HELPER_ID" --sign "$LEGACY_IDENTITY" "$helper"
        [[ -f "$adapter" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$LEGACY_IDENTITY" "$adapter"
        /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$bundle"
    else
        sign_finder_new_file_extension "$bundle" -
        [[ -f "$helper" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$FAN_HELPER_ID" --sign - "$helper"
        [[ -f "$adapter" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign - "$adapter"
        /usr/bin/codesign --force --strip-disallowed-xattrs --sign - "$bundle"
    fi
    [[ -f "$helper" ]] && /usr/bin/codesign --verify --strict "$helper"
    [[ -f "$adapter" ]] && /usr/bin/codesign --verify --strict "$adapter"
    /usr/bin/codesign --verify --deep --strict "$bundle"
    echo "✓ Signature ready: $bundle"
}

if (( INSTALL && ! TEST )) && [[ "${MACKIT_INSTALL_CHILD:-0}" != "1" ]]; then
    MACKIT_INSTALL_CHILD=1 "$0" "$@"
    child_status=$?
    if (( child_status != 0 )); then
        exit "$child_status"
    fi
    finalize_installed_bundle_after_child "/Applications/$APP_NAME.app"
    exit 0
fi

# Prefer the macOS 26 SDK when present: the 27 SDK turns SwiftUI property wrappers
# into macros (SwiftUIMacros plugin) that the Command Line Tools cannot load yet.
PINNED_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
if [[ -n "${DEVELOPER_DIR:-}" ]]; then
    SDK="$(xcrun --show-sdk-path)"
elif [[ -d "$PINNED_SDK" ]]; then
    SDK="$PINNED_SDK"
else
    SDK="$(xcrun --show-sdk-path)"
fi
SDK_COMPAT_FLAGS=()
VM_STATISTICS_COMPAT_FLAGS=(-I Sources/VMStatisticsCompat)
HID_EVENT_SYSTEM_FLAGS=(-I Sources/HIDEventSystem)
CORE_AUDIO_TAP_FLAGS=(-I Sources/CoreAudioTapCompat)
GIF_CODEC_FLAGS=(-I Sources/RecorderGIFCodec)
GIF_CODEC_OBJECTS=(build/objects/recorder-gif-codec/RecorderGIFCodec.o
                   build/objects/recorder-gif-codec/cgif_raw.o)
if [[ "$SDK" == "$PINNED_SDK" ]]; then
    # Swift 6.4 can read the SDK 26 interfaces when given their compiler version.
    SDK_COMPAT_FLAGS=(-Xfrontend -interface-compiler-version -Xfrontend 6.3.2)
fi

# The defaults migrations under test need a real UserDefaults suite, and every
# suite leaves an empty plist in ~/Library/Preferences. The tests already clear
# the domains, but cfprefsd writes the emptied file back out around the time the
# process that owned it exits, so only a caller that outlives the run can remove
# them. `PreferenceNamespaceTests` scans every compiled Swift test file against
# these namespaces, which keeps this sweep complete without a second list.
discard_test_preferences() {
    local preferences="${1:-$HOME/Library/Preferences}" name attempt
    local survivors=0 quiet_passes=0
    # cfprefsd can recreate an emptied domain after the first removal. Require
    # two quiet checks, but keep a hard limit so persistent failures still fail CI.
    for attempt in {1..10}; do
        for name in "vorss.tests." "com.dphonor.mackit.tests."; do
            rm -f "$preferences"/$name*.plist(N)
        done
        rm -f "$preferences/metrics-tests.plist"
        sleep 0.2
        survivors=$(find "$preferences" -maxdepth 1 \
            \( -name "vorss.tests.*.plist" -o -name "com.dphonor.mackit.tests.*.plist" \
               -o -name "metrics-tests.plist" \) 2>/dev/null | wc -l | tr -d ' ')
        if [[ "$survivors" == "0" ]]; then
            quiet_passes=$((quiet_passes + 1))
            if (( quiet_passes == 2 )); then return 0; fi
        else
            quiet_passes=0
        fi
    done
    echo "✗ test preferences did not settle in $preferences ($survivors remaining)" >&2
    return 1
}

# Standalone automated tests: pure contracts plus isolated disk, subprocess,
# keyboard-data and media fixtures. No application windows or device capture.
mkdir -p build/objects/recorder-gif-codec
xcrun clang -O3 -std=c99 -target "$TARGET" -isysroot "$SDK" \
    -c Sources/RecorderGIFCodec/RecorderGIFCodec.c -o "$GIF_CODEC_OBJECTS[1]"
xcrun clang -O3 -std=c99 -target "$TARGET" -isysroot "$SDK" \
    -c Sources/RecorderGIFCodec/vendor/cgif/cgif_raw.c -o "$GIF_CODEC_OBJECTS[2]"

if (( TEST )); then
    python3 Tests/generate_sources.py
    TEST_OBJECT_DIR="build/objects/tests"
    mkdir -p "$TEST_OBJECT_DIR"
    TEST_SOURCES=(
        Sources/MacKit/Services/Media/MediaSupport.swift
        Sources/MacKit/Services/EventTapSupport.swift
        Sources/MacKit/Services/MainThreadGate.swift
        Sources/MacKit/Services/MainHandledTap.swift
        Sources/MacKit/Services/EventTap.swift
        Sources/MacKit/Core/QuitProtectionSupport.swift
        Sources/MacKit/Core/QuitProtectionStrings.swift
        Sources/MacKit/Core/CalendarPermissionReader.swift
        Sources/MacKit/Core/Defaults.swift
        Sources/MacKit/Core/DefaultsChangeObserver.swift
        Sources/MacKit/Core/NotchStrings.swift
        Sources/MacKit/Core/NotchTourStrings.swift
        Sources/MacKit/Core/NotchEditorStrings.swift
        Sources/MacKit/UI/Settings/NotchSettingsTabRow.swift
        Sources/MacKit/Core/NotchActivityStrings.swift
        Sources/MacKit/Services/Notch/NotchTimerSupport.swift
        Sources/MacKit/Services/Notch/NotchAppFullscreen.swift
        Sources/MacKit/Services/Notch/NotchTimerAlert.swift
        Sources/MacKit/UI/Notch/NotchIslandAlert.swift
        Sources/MacKit/Services/Notch/NotchAccessorySupport.swift
        Sources/MacKit/Services/Notch/NotchAccessoryConnectionMonitor.swift
        Sources/MacKit/Services/QuickTools/CameraPreviewSupport.swift
        Sources/MacKit/Core/NotchMusicExtrasStrings.swift
        Sources/MacKit/Core/NotchClipboardSizeStrings.swift
        Sources/MacKit/Services/Notch/NotchLyricsSupport.swift
        Sources/MacKit/Services/Notch/NotchQueueSupport.swift
        Sources/MacKit/Services/Notch/NotchPreferredPlayer.swift
        Sources/MacKit/Core/NotchFilesStrings.swift
        Sources/MacKit/Core/NotchWatchStrings.swift
        Sources/MacKit/Services/Notch/NotchWatchSupport.swift
        Sources/MacKit/Core/NotchMascotStrings.swift
        Sources/MacKit/Services/Notch/NotchMascotSupport.swift
        Sources/MacKit/Services/CommandBar/CommandBarDropletMotion.swift
        Sources/MacKit/Services/Notch/NotchFileToolsSupport.swift
        Sources/MacKit/Services/Notch/NotchDownloadSupport.swift
        Sources/MacKit/Services/Notch/NotchDownloadProgressObserver.swift
        Sources/MacKit/Core/NotchCalendarStrings.swift
        Sources/MacKit/Core/NotchNotificationStrings.swift
        Sources/MacKit/Core/NotchGestureStrings.swift
        Sources/MacKit/Core/NotchAgentStrings.swift
        Sources/MacKit/Core/CodexAccountStrings.swift
        Sources/MacKit/Core/ClaudeAccountStrings.swift
        Sources/MacKit/Services/Notch/NotchAgentSupport.swift
        Sources/MacKit/Core/NotchLockScreenStrings.swift
        Sources/MacKit/Services/Notch/NotchLockScreenSupport.swift
        Sources/MacKit/Services/AgentUsage/AgentUsageModels.swift
        Sources/MacKit/Services/AgentUsage/AgentPricing.swift
        Sources/MacKit/Services/AgentUsage/AgentLogObject.swift
        Sources/MacKit/Services/AgentUsage/AgentLogParser.swift
        Sources/MacKit/Services/AgentUsage/Harness/AgentHarnessReader.swift
        Sources/MacKit/Services/AgentUsage/Harness/ClaudeReader.swift
        Sources/MacKit/Services/AgentUsage/Harness/CodexReader.swift
        Sources/MacKit/Services/AgentUsage/Harness/OpenCodeReader.swift
        Sources/MacKit/Services/AgentUsage/Harness/CopilotReader.swift
        Sources/MacKit/Services/AgentUsage/Harness/CursorReader.swift
        Sources/MacKit/Services/AgentUsage/Harness/CursorTranscriptAccess.swift
        Sources/MacKit/Services/AgentUsage/AgentUsageSummary.swift
        Sources/MacKit/Services/AgentUsage/AgentUsageStore.swift
        Sources/MacKit/Services/AgentUsage/AgentUsageArchive.swift
        Sources/MacKit/Services/AgentUsage/AgentClaudeAppUsage.swift
        Sources/MacKit/Services/AgentUsage/AgentCLIConversation.swift
        Sources/MacKit/Services/AgentUsage/AgentClaudeServer.swift
        Sources/MacKit/Services/AgentUsage/ClaudeAccountProfile.swift
        Sources/MacKit/Services/AgentUsage/AgentCodexServer.swift
        Sources/MacKit/Services/AgentUsage/CodexAccountLimits.swift
        Sources/MacKit/Services/AgentUsage/CodexProfileLimitsService.swift
        Sources/MacKit/Services/AgentUsage/AgentOpenCodeReader.swift
        Sources/MacKit/Services/Notch/NotchGestureSupport.swift
        Sources/MacKit/Services/Notch/NotchSectionPaging.swift
        Sources/MacKit/Services/Notch/NotchSliderEditing.swift
        Sources/MacKit/Services/Notch/NotchNotificationSupport.swift
        Sources/MacKit/Services/Notch/NotchNotificationReaderCore.swift
        Sources/MacKit/Services/Notch/NotchCalendarSupport.swift
        Sources/MacKit/Services/Notch/NotchKeepAwakeSupport.swift
        Sources/MacKit/Services/Notch/NotchSupport.swift
        Sources/MacKit/Services/Notch/NotchMenuBarSpace.swift
        Sources/MacKit/Services/Notch/NotchAudioLevelSupport.swift
        Sources/MacKit/Services/Notch/NotchVolumeKeyGate.swift
        Sources/MacKit/Services/Notch/NotchMusicSupport.swift
        Sources/MacKit/UI/Notch/NotchDecorativeClock.swift
        Sources/MacKit/Services/Notch/NotchBrowserArtworkSupport.swift
        Sources/MacKit/UI/Notch/NotchEqualizerBars.swift
        Sources/MacKit/UI/Notch/NotchScrollEdgeFade.swift
        Sources/MacKit/UI/Notch/NotchAgentComponents.swift
        Sources/MacKit/UI/Notch/NotchAgentAnimationView.swift
        Sources/MacKit/UI/WindowVisibilityReader.swift
        Sources/MacKit/Services/Notch/NotchMusicAutomationSupport.swift
        Sources/MacKit/Services/Notch/NotchMusicAutomation.swift
        Sources/MacKit/Services/Notch/NotchPlaybackSource.swift
        Sources/MacKit/Services/Notch/NotchPlaybackCommand.swift
        Sources/MacKit/Services/Notch/NotchMusicCommandWriter.swift
        Sources/MacKit/Core/FeatureCatalog.swift
        Sources/MacKit/Core/FeaturePresets.swift
        Sources/MacKit/Core/FeatureHubStrings.swift
        Sources/MacKit/Core/MixerScreenSharingStrings.swift
        Sources/MacKit/Core/ShortcutSettingsStrings.swift
        Sources/MacKit/Core/SwitcherShortcutStrings.swift
        Sources/MacKit/Core/SettingsBackupSupport.swift
        Sources/MacKit/Core/BackupStrings.swift
        Sources/MacKit/Core/SnippetStrings.swift
        Sources/MacKit/Core/AlertSoundStrings.swift
        Sources/MacKit/Core/BrightnessStrings.swift
        Sources/MacKit/Core/MediaImageStrings.swift
        Sources/MacKit/Core/QuickToggleStrings.swift
        Sources/MacKit/Core/ScreenshotStrings.swift
        Sources/MacKit/Core/RecentCaptureStrings.swift
        Sources/MacKit/Core/RecorderStrings.swift
        Sources/MacKit/Core/RecorderShareStrings.swift
        Sources/MacKit/Core/CameraPreviewStrings.swift
        Sources/MacKit/Core/WallpaperStrings.swift
        Sources/MacKit/Services/Wallpaper/WallpaperSupport.swift
        Sources/MacKit/UI/MenuPanel/WallpaperThumbnailView.swift
        Sources/MacKit/Core/ScratchpadStrings.swift
        Sources/MacKit/Core/FinderRenameStrings.swift
        Sources/MacKit/Core/FinderNewFileStrings.swift
        Sources/MacKit/Core/FinderNewFileSupport.swift
        Sources/MacKit/Core/FinderQuickActionsStrings.swift
        Sources/MacKit/Core/FinderQuickActionsSupport.swift
        Sources/FinderNewFileExtension/FinderNewFileExtension.swift
        Sources/MacKit/Services/Finder/FinderNewFileCreator.swift
        Sources/MacKit/Core/CommandBarStrings.swift
        Sources/MacKit/Core/FeedbackStrings.swift
        Sources/MacKit/Core/RadialMenuStrings.swift
        Sources/MacKit/Core/MenuBarAppearanceStrings.swift
        Sources/MacKit/Core/AppAppearance.swift
        Sources/MacKit/Core/AppearanceStrings.swift
        Sources/MacKit/Core/GeneralSettingsStrings.swift
        Sources/MacKit/Core/SettingsPageStrings.swift
        Sources/MacKit/Core/BatteryTimeStrings.swift
        Sources/MacKit/Core/CPUCoreStrings.swift
        Sources/MacKit/Core/MonitorLayoutStrings.swift
        Sources/MacKit/Core/KeepAwakeStrings.swift
        Sources/MacKit/Core/BluetoothSleepStrings.swift
        Sources/MacKit/Core/PermissionGuideStrings.swift
        Sources/MacKit/Core/FanControlStrings.swift
        Sources/MacKit/Core/ConnectedDevicesStrings.swift
        Sources/MacKit/Services/FanControl/FanControlSupport.swift
        Sources/MacKit/Services/FanControl/FanControlResumeSupport.swift
        Sources/MacKit/Services/Snippets/TextSnippetSupport.swift
        Sources/MacKit/Services/RadialMenu/RadialMenuSupport.swift
        Sources/MacKit/Services/QuickTools/ScratchpadSupport.swift
        Sources/MacKit/Services/QuickTools/ScratchpadStore.swift
        Sources/MacKit/Services/KillProcess/KillProcessSupport.swift
        Sources/MacKit/Services/Recorder/RecorderSupport.swift
        Sources/MacKit/Services/Recorder/RecorderSampleTiming.swift
        Sources/MacKit/Services/Recorder/RecorderWriter.swift
        Sources/MacKit/Services/Recorder/RecorderCaptureEngine.swift
        Sources/MacKit/Core/RecorderExportStrings.swift
        Sources/MacKit/Core/RecorderExportFormatStrings.swift
        Sources/MacKit/Services/Recorder/RecorderComposer.swift
        Sources/MacKit/Services/Recorder/RecorderComposerPlan.swift
        Sources/MacKit/Services/Recorder/RecorderCursorSprite.swift
        Sources/MacKit/Services/Recorder/RecorderTextRenderer.swift
        Sources/MacKit/Services/Recorder/RecorderImageRenderer.swift
        Sources/MacKit/Services/Recorder/RecorderExporter.swift
        Sources/MacKit/Services/Recorder/RecorderGIFClipboard.swift
        Sources/MacKit/Services/Recorder/RecorderGIFWriter.swift
        Sources/MacKit/Services/Recorder/RecorderFastGIFWriter.swift
        Sources/MacKit/Services/Recorder/RecorderGIFWorkspace.swift
        Sources/MacKit/Services/Recorder/RecorderComposition.swift
        Sources/MacKit/Services/Recorder/RecordingSharingSupport.swift
        Sources/MacKit/Services/PrivateFileStore.swift
        Sources/MacKit/Services/Recorder/RecorderTakeStore.swift
        Sources/MacKit/Services/Recorder/RecorderPresetImageStore.swift
        Sources/MacKit/Services/Recorder/RecorderMotion.swift
        Sources/MacKit/Services/Recorder/RecorderPointerTrack.swift
        Sources/MacKit/Services/Recorder/RecorderTypingTrack.swift
        Sources/MacKit/Services/Recorder/RecorderTimeline.swift
        Sources/MacKit/Services/Recorder/RecorderTextOverlay.swift
        Sources/MacKit/Services/Recorder/RecorderImageOverlay.swift
        Sources/MacKit/Services/Recorder/RecorderBlurRegion.swift
        Sources/MacKit/Services/Recorder/RecorderEditDocument.swift
        Sources/MacKit/Core/AppInfo.swift
        Sources/MacKit/Core/GlobalShortcut.swift
        Sources/MacKit/Core/SymbolicHotKeys.swift
        Sources/MacKit/Services/SystemShortcutTakeoverSupport.swift
        Sources/MacKit/Core/Localization.swift
        Sources/MacKit/Core/Localizations/Strings+*.swift
        Sources/MacKit/Core/FeatureStrings.swift
        Sources/MacKit/Core/KillProcessStrings.swift
        Sources/MacKit/Core/PortManagerStrings.swift
        Sources/MacKit/Core/WhatsAppDownloadStrings.swift
        Sources/MacKit/Core/WhatsAppOrganizerStrings.swift
        Sources/MacKit/Core/ReleaseNotes.swift
        Sources/MacKit/Core/ReleaseDigest.swift
        Sources/MacKit/Core/ReleaseChangeAliases.swift
        Sources/MacKit/Core/WhatsNewStrings.swift
        Sources/MacKit/Core/URLCleaning.swift
        Sources/MacKit/Services/URLCleanerLinkMetadata.swift
        Sources/MacKit/Services/GeneralPasteboardAccess.swift
        Sources/MacKit/Services/Clipboard/ClipboardHistoryWrite.swift
        Sources/MacKit/Services/Audio/AirPlayRouteManager.swift
        Sources/MacKit/Services/Audio/MixerRoutingSupport.swift
        Sources/MacKit/Services/Audio/MusicLaunchSupport.swift
        Sources/MacKit/Services/Bluetooth/BluetoothSleepSupport.swift
        Sources/MacKit/UI/MenuPanel/MixerPercentNativeTextField.swift
        Sources/MacKit/UI/MenuPanel/MixerAppDragSource.swift
        Sources/MacKit/Services/Audio/BoostLimiter.swift
        Sources/MacKit/Services/Audio/MixerRender.swift
        Sources/MacKit/Services/Audio/PreciseVolumeRollerSupport.swift
        Sources/MacKit/Services/DockPreview/DockPreviewSupport.swift
        Sources/MacKit/Services/DockPreview/DockAutohideHold.swift
        Sources/MacKit/Services/SpacesOrder/SpacesOrderHold.swift
        Sources/MacKit/Services/Homebrew/HomebrewSupport.swift
        Sources/MacKit/Services/Homebrew/HomebrewEnvironment.swift
        Sources/MacKit/Services/Homebrew/HomebrewManager.swift
        Sources/MacKit/UI/MenuPanel/PanelHomebrewFilterPicker.swift
        Sources/MacKit/UI/HomebrewOperationStatusView.swift
        Sources/MacKit/Services/AppUpdates/AppUpdatesSupport.swift
        Sources/MacKit/Services/AppUpdates/AppUpdateFeedSupport.swift
        Sources/MacKit/Core/AppUpdateStrings.swift
        Sources/MacKit/Core/DiskImageInstallerStrings.swift
        Sources/MacKit/Services/DiskImageInstaller/DiskImageInstallerSupport.swift
        Sources/MacKit/UI/NonModalAlert.swift
        Sources/MacKit/Services/Clipboard/ClipboardHistorySupport.swift
        Sources/MacKit/Services/ThumbnailCache.swift
        Sources/MacKit/Core/ColorValue.swift
        Sources/MacKit/Services/Clipboard/ClipboardAutoClearSupport.swift
        Sources/MacKit/Services/AutoQuit/AutoQuitSupport.swift
        Sources/MacKit/Core/AutoQuitDockAppsStrings.swift
        Sources/MacKit/Services/Shelf/ShelfSupport.swift
        Sources/MacKit/Services/Shelf/ShelfFilePromiseTransfer.swift
        Sources/MacKit/Core/ShelfPromiseDeliveryStrings.swift
        Sources/MacKit/Services/Finder/FinderRenameSupport.swift
        Sources/MacKit/Services/Update/UpdateInstallerSupport.swift
        Sources/MacKit/Services/Update/UpdateServiceSupport.swift
        Sources/MacKit/Services/InstalledApps.swift
        Sources/MacKit/Services/LaunchAtLoginSupport.swift
        Sources/MacKit/UI/Settings/SettingsSearchSupport.swift
        Sources/MacKit/UI/Settings/SettingsSidebarSupport.swift
        Sources/MacKit/UI/Settings/FeatureVisibilitySupport.swift
        Sources/MacKit/UI/Onboarding/WhatsNewSupport.swift
        Sources/MacKit/UI/Settings/SettingsWindow.swift
        Sources/MacKit/Core/SettingsNavigationStrings.swift
        Sources/MacKit/App/MenuBarSpacingSupport.swift
        Sources/MacKit/App/MenuBarAllowanceSupport.swift
        Sources/MacKit/App/ReopenRequestSupport.swift
        Sources/MacKit/App/StatusItemAnchorSupport.swift
        Sources/MacKit/Services/DockClick/DockClickSupport.swift
        Sources/MacKit/Services/Finder/CutPasteProgressSupport.swift
        Sources/MacKit/Services/Finder/CutPastePrivilegeSupport.swift
        Sources/MacKit/Services/Finder/FinderPasteImageSupport.swift
        Sources/MacKit/Services/MiddleClick/MiddleClickSupport.swift
        Sources/MacKit/Services/MouseNavigation/MouseNavigationSupport.swift
        Sources/MacKit/Services/MouseNavigation/MouseNavigationKeys.swift
        Sources/MacKit/Services/MouseButtons/MouseButtonShortcutSupport.swift
        Sources/MacKit/Services/MouseButtons/MouseSpacesGestureSupport.swift
        Sources/MacKit/Services/MouseClickDebounce/MouseClickDebounceSupport.swift
        Sources/MacKit/Services/MouseExceptions/MouseAppExceptionSupport.swift
        Sources/MacKit/Services/MouseExceptions/MouseAppExceptions.swift
        Sources/MacKit/Services/WindowServerSupport.swift
        Sources/MacKit/Services/WindowMaximizerSupport.swift
        Sources/MacKit/Core/MouseButtonStrings.swift
        Sources/MacKit/Core/MouseClickDebounceStrings.swift
        Sources/MacKit/Core/MouseExceptionStrings.swift
        Sources/MacKit/Core/ClipboardIgnoredAppsStrings.swift
        Sources/MacKit/Core/ClipboardRetentionStrings.swift
        Sources/MacKit/Core/WindowLayoutIgnoredAppsStrings.swift
        Sources/MacKit/Services/WindowLayout/WindowLayoutIgnoredApps.swift
        Sources/MacKit/Core/WindowPreviewExclusionStrings.swift
        Sources/MacKit/Core/WindowMaximizerExclusionStrings.swift
        Sources/MacKit/Core/DiskExclusionStrings.swift
        Sources/MacKit/Core/SwitcherAppRulesStrings.swift
        Sources/MacKit/Services/QuickTools/QuickToolsSupport.swift
        Sources/MacKit/Services/CommandBar/CommandBarSupport.swift
        Sources/MacKit/Services/CommandBar/CommandBarPreferences.swift
        Sources/MacKit/Services/CommandBar/CommandBarUnitCatalog.swift
        Sources/MacKit/Services/CommandBar/CommandBarExpressions.swift
        Sources/MacKit/Services/CommandBar/CommandBarCalculator.swift
        Sources/MacKit/Services/CommandBar/CommandBarColors.swift
        Sources/MacKit/Services/CommandBar/CommandBarEmoji.swift
        Sources/MacKit/Services/CommandBar/CommandBarLinks.swift
        Sources/MacKit/Services/CommandBar/CommandBarDates.swift
        Sources/MacKit/Services/CommandBar/CommandBarRowShortcuts.swift
        Sources/MacKit/Services/CommandBar/CommandBarSystemSettingsSupport.swift
        Sources/MacKit/Services/CommandBar/CommandBarFileSearchSupport.swift
        Sources/MacKit/Services/CommandBar/CommandBarQueryMemory.swift
        Sources/MacKit/Services/SpotlightNamesSupport.swift
        Sources/MacKit/Services/QuickTools/MicMuteSupport.swift
        Sources/MacKit/Services/QuickTools/QuickTogglesSupport.swift
        Sources/MacKit/Services/QuickTools/ScreenshotCapturePolicy.swift
        Sources/MacKit/Services/QuickTools/ScreenshotSupport.swift
        Sources/MacKit/Services/QuickTools/ScreenshotCanvasSupport.swift
        Sources/MacKit/Services/QuickTools/ScreenshotImageImport.swift
        Sources/MacKit/Services/Media/MediaImageProcessing.swift
        Sources/MacKit/Services/QuickTools/ScreenshotImageFile.swift
        Sources/MacKit/UI/Settings/ScreenCaptureToolPicker.swift
        Sources/MacKit/UI/Settings/MonitorToken.swift
        Sources/MacKit/Services/QuickTools/ScreenshotRenderer.swift
        Sources/MacKit/Services/QuickTools/ScreenshotImageLayerRendering.swift
        Sources/MacKit/Services/QuickTools/RecentCaptureStore.swift
        Sources/MacKit/Services/QuickTools/ScreenshotSharingSupport.swift
        Sources/MacKit/Services/QuickTools/WindowActivationPolicy.swift
        Sources/MacKit/Services/KeyboardDebounce/KeyboardDebounceSupport.swift
        Sources/MacKit/Services/SuperKey/SuperKeySupport.swift
        Sources/MacKit/Services/SuperKey/SuperKeyMappingGuard.swift
        Sources/MacKit/Core/SuperKeyStrings.swift
        Sources/MacKit/Core/InputSourceSelection.swift
        Sources/MacKit/Services/SessionActivity.swift
        Sources/MacKit/Services/SessionActivitySupport.swift
        Sources/MacKit/Services/EventTimestamp.swift
        Sources/MacKit/Services/OwnKeyEvent.swift
        Sources/MacKit/Services/ScrollWheelSupport.swift
        Sources/MacKit/Services/HorizontalWheelScrolling.swift
        Sources/MacKit/UI/DragSelectionWheel.swift
        Sources/MacKit/Services/SmoothScrollSupport.swift
        Sources/MacKit/Services/MouseAcceleration/MouseAccelerationSupport.swift
        Sources/MacKit/Services/FocusFollowsMouse/FocusFollowsMouseSupport.swift
        Sources/MacKit/Services/AssistiveKeyboard.swift
        Sources/MacKit/Services/Switcher/SwitcherModels.swift
        Sources/MacKit/Services/Switcher/WindowServerCaptureQueue.swift
        Sources/MacKit/Services/Switcher/SwitcherSupport.swift
        Sources/MacKit/Services/Switcher/SwitcherExclusiveFullscreenWatch.swift
        Sources/MacKit/Services/Switcher/SpaceHopSupport.swift
        Sources/MacKit/Services/Switcher/WindowUseOrder.swift
        Sources/MacKit/Services/Switcher/SwitcherFocusBurst.swift
        Sources/MacKit/Services/Switcher/WindowEnumeratorAccessibilityPrefetch.swift
        Sources/MacKit/Services/Metrics/MetricFormat.swift
        Sources/MacKit/Services/Metrics/VMStatisticsDecoder.swift
        Sources/MacKit/Services/KeepAwakeAutomationSupport.swift
        Sources/MacKit/Services/SudoersSupport.swift
        Sources/MacKit/Services/Metrics/BatteryTimeSupport.swift
        Sources/MacKit/Services/Metrics/BatteryPowerSupport.swift
        Sources/MacKit/Services/BoundedProcessRunner.swift
        Sources/MacKit/Services/DetachedProcess.swift
        Sources/MacKit/Services/ShellSupport.swift
        Sources/MacKit/Services/PortManager/PortManagerSupport.swift
        Sources/MacKit/Services/Metrics/NetworkProcessSupport.swift
        Sources/MacKit/Services/Metrics/NetworkSampler.swift
        Sources/MacKit/Services/Metrics/NetworkAddressService.swift
        Sources/MacKit/Services/Metrics/SpeedTest.swift
        Sources/MacKit/Services/Metrics/PeripheralBatterySampler.swift
        Sources/MacKit/Services/Metrics/PeripheralBatterySupport.swift
        Sources/MacKit/Services/Metrics/DiskSupport.swift
        Sources/MacKit/Services/Metrics/MonitorSamplingPolicy.swift
        Sources/MacKit/Services/Metrics/USBDeviceSampler.swift
        Sources/MacKit/Services/Metrics/CPUCoreSampler.swift
        Sources/MacKit/Services/Metrics/MaxCapacityProbe.swift
        Sources/MacKit/Services/Metrics/TemperatureSensorSelector.swift
        Sources/MacKit/Services/Metrics/SustainedAlertGate.swift
        Sources/MacKit/Services/WindowLayout/WindowLayoutSupport.swift
        Sources/MacKit/Services/WindowLayout/WindowStageManagerSupport.swift
        Sources/MacKit/Core/WindowStageManagerStrings.swift
        Sources/MacKit/Core/WindowEdgeSnapRestoreStrings.swift
        Sources/MacKit/Services/WindowLayout/WindowGestureSupport.swift
        Sources/MacKit/Core/WindowDirectionalStrings.swift
        Sources/MacKit/Core/PointerDisplayStrings.swift
        Sources/MacKit/Core/GraphScaleStrings.swift
        Sources/MacKit/Core/NotchLowBatteryStrings.swift
        Sources/MacKit/Services/CleaningMode/CleaningUnlockCounter.swift
        Sources/MacKit/Services/CleaningMode/CleaningMouseReleaseGate.swift
        Sources/MacKit/Services/Display/ExtraBrightnessSupport.swift
        Sources/MacKit/Services/Display/BrightnessSupport.swift
        Sources/MacKit/Services/Display/MonitorVolumeKeySettings.swift
        Sources/MacKit/Services/Display/LidDimmingSupport.swift
        Sources/MacKit/Services/Cleaner/CleanerSupport.swift
        Sources/MacKit/Services/Cleaner/CleanerPolicy.swift
        Sources/MacKit/Services/Cleaner/CleanerSchedule.swift
        Sources/MacKit/Services/Uninstall/UninstallerSupport.swift
        Sources/MacKit/Services/ManagedDownloads/WhatsAppDownloadSupport.swift
        Sources/MacKit/Core/SecureInputSupport.swift
        Tests/*.swift
        build/generated-tests/*.swift
    )
    TEST_OUTPUT_FILE_MAP="$TEST_OBJECT_DIR/output-file-map.json"
    write_swift_output_file_map "$TEST_OUTPUT_FILE_MAP" "$TEST_OBJECT_DIR" "${TEST_SOURCES[@]}"
    echo "▸ Building & running tests against $(basename "$SDK")…"
    swiftc -Onone -incremental -enable-batch-mode -j "$(sysctl -n hw.logicalcpu)" \
        -module-name MacKitTests -output-file-map "$TEST_OUTPUT_FILE_MAP" \
        -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" \
        "${VM_STATISTICS_COMPAT_FLAGS[@]}" "${CORE_AUDIO_TAP_FLAGS[@]}" "${GIF_CODEC_FLAGS[@]}" \
        "${TEST_SOURCES[@]}" "${GIF_CODEC_OBJECTS[@]}" -o build/metrics-tests
    test_status=0
    ./build/metrics-tests "${TEST_ARGS[@]}" || test_status=$?
    if (( ${#TEST_ARGS} == 0 )); then
        ./Tests/PreferenceCleanupTests.sh || test_status=1
        ./Tests/UninstallSpacesTests.sh || test_status=1
        ./Tests/FinderExtensionUninstallTests.sh || test_status=1
        ./Tests/DeveloperInstallIsolationTests.sh || test_status=1
    fi
    discard_test_preferences || test_status=1
    exit $test_status
fi

echo "▸ Compiling ($BUILD_CONFIGURATION) against $(basename "$SDK")…"
APP_SOURCES=(Sources/MacKit/**/*.swift)
if (( ! DEV )); then
    # A release starts from an empty build directory, so nothing an earlier
    # build left behind (an old icon catalog, a staged bundle) can reach it.
    # Only the compiler's incremental records stay: they rebuild whatever
    # changed since, and a fresh checkout has none.
    find build -mindepth 1 -maxdepth 1 ! -name objects -exec rm -rf {} + 2>/dev/null || true
fi
APP_OBJECT_DIR="build/objects/$EXECUTABLE"
mkdir -p build "$APP_OBJECT_DIR"
APP_OUTPUT_FILE_MAP="$APP_OBJECT_DIR/output-file-map.json"
write_swift_output_file_map "$APP_OUTPUT_FILE_MAP" "$APP_OBJECT_DIR" "${APP_SOURCES[@]}"
# Without -j the driver compiles one file at a time, and without batch mode
# each file's compiler parses the whole module again: a clean release took a
# quarter of an hour. Batches share that work and run on every core, and the
# optimization stays per file, as before.
swiftc "${APP_OPTIMIZATION_FLAGS[@]}" -incremental -enable-batch-mode -j "$(sysctl -n hw.logicalcpu)" \
    -output-file-map "$APP_OUTPUT_FILE_MAP" \
    -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${VM_STATISTICS_COMPAT_FLAGS[@]}" "${HID_EVENT_SYSTEM_FLAGS[@]}" \
    "${CORE_AUDIO_TAP_FLAGS[@]}" "${GIF_CODEC_FLAGS[@]}" \
    "${BUILD_VARIANT_FLAGS[@]}" \
    "${APP_SOURCES[@]}" "${GIF_CODEC_OBJECTS[@]}" -o "build/$EXECUTABLE"
xcrun dyld_info -imports "build/$EXECUTABLE" | awk -f Tests/AudioTapImports.awk

echo "▸ Compiling Finder New File extension…"
swiftc -O -parse-as-library -application-extension -emit-executable \
    -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${BUILD_VARIANT_FLAGS[@]}" \
    Sources/FinderNewFileExtension/FinderNewFileExtension.swift \
    Sources/MacKit/Core/FinderNewFileSupport.swift \
    Sources/MacKit/Core/FinderNewFileStrings.swift \
    Sources/MacKit/Core/FinderQuickActionsSupport.swift \
    Sources/MacKit/Core/FinderQuickActionsStrings.swift \
    -framework AppKit -framework FinderSync -Xlinker -e -Xlinker _NSExtensionMain \
    -o build/MacKitFinderNewFile

echo "▸ Compiling protected fan helper…"
swiftc -O -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${BUILD_VARIANT_FLAGS[@]}" \
    Sources/MacKit/Services/FanControl/FanControlSupport.swift \
    Sources/MacKit/Services/FanControl/FanControlXPC.swift \
    Sources/MacKit/Services/SystemMonitor/SMCClient.swift \
    Sources/MacKit/Services/Metrics/TemperatureSensorSelector.swift \
    Sources/MacKit/Services/FanControl/FanControlHardware.swift \
    Sources/FanControlHelper/main.swift \
    -o "build/$FAN_HELPER_ID"
"build/$FAN_HELPER_ID" --selftest

echo "▸ Compiling Now Playing adapter…"
swiftc -O -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" -emit-library \
    -module-name MacKitNowPlaying \
    Sources/NowPlayingAdapter/NowPlayingAdapter.swift \
    Sources/NowPlayingAdapter/NowPlayingQueue.swift \
    Sources/NowPlayingAdapter/NowPlayingSelection.swift \
    Sources/MacKit/Services/Notch/NotchPlaybackSource.swift \
    Sources/MacKit/Services/Notch/NotchPlaybackCommand.swift \
    -o "build/$NOW_PLAYING_ADAPTER"

echo "▸ Generating app icon…"
# Use the same pinned SDK as the app build: the default MacOSX.sdk may be 27,
# whose Command Line Tools copy is missing Foundation headers MakeIcon needs.
swift -sdk "$SDK" Tools/MakeIcon.swift build/AppIcon.iconset
xattr -c -r build/AppIcon.iconset build/AppIcon.icns build/MenuBarIcon.png build/MenuBarIcon@2x.png build/BrandMark.png 2>/dev/null || true
ACTOOL_BIN="$(xcrun --find actool 2>/dev/null || true)"
ICON_TMP="$(mktemp -d)"
ADAPTIVE_SKIP=""
if [[ -z "$ACTOOL_BIN" ]]; then
    ADAPTIVE_SKIP="actool not found (adaptive icons need Xcode 26+)"
else
    echo "▸ Compiling adaptive icon catalog…"
    # actool crashes on File Provider-synced paths, so compile a local copy.
    ditto "Resources/Brand/AppIcon.icon" "$ICON_TMP/AppIcon.icon"
    # Xcode 27 beta actool requires the --compile target directory to already exist.
    mkdir -p "$ICON_TMP/catalog"
    if "$ACTOOL_BIN" "$ICON_TMP/AppIcon.icon" \
            --compile "$ICON_TMP/catalog" \
            --app-icon AppIcon \
            --platform macosx \
            --target-device mac \
            --minimum-deployment-target 14.0 \
            --enable-on-demand-resources NO \
            --output-partial-info-plist "$ICON_TMP/partial-info.plist" \
            >"$ICON_TMP/actool.log" 2>&1 && [[ -s "$ICON_TMP/catalog/Assets.car" ]]; then
        mv "$ICON_TMP/catalog/Assets.car" build/Assets.car
    else
        ADAPTIVE_SKIP="actool could not compile the catalog"
    fi
fi
if [[ -n "$ADAPTIVE_SKIP" ]]; then
    cp "$ICON_TMP/actool.log" build/actool-failure.log 2>/dev/null || true
    echo "  adaptive icon skipped: $ADAPTIVE_SKIP (Dock falls back to AppIcon.icns)"
fi
echo "▸ Assembling and signing bundle…"
STAGE_TMP="$(mktemp -d)"
STAGE="$STAGE_TMP/$APP_NAME.app"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources" \
    "$STAGE/Contents/Library/LaunchDaemons" "$STAGE/Contents/Library/LaunchServices"
cp "build/$EXECUTABLE" "$STAGE/Contents/MacOS/$EXECUTABLE"
cp "build/$FAN_HELPER_ID" "$STAGE/Contents/Library/LaunchServices/$FAN_HELPER_ID"
mkdir -p "$STAGE/Contents/Frameworks"
cp "build/$NOW_PLAYING_ADAPTER" "$STAGE/Contents/Frameworks/$NOW_PLAYING_ADAPTER"
cp Resources/now-playing.pl "$STAGE/Contents/Resources/now-playing.pl"
cp Resources/agent-prices.json "$STAGE/Contents/Resources/agent-prices.json"
cp Resources/com.dphonor.mackit.fan-control.plist \
    "$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
FINDER_EXTENSION="$STAGE/Contents/PlugIns/MacKitFinderNewFile.appex"
mkdir -p "$FINDER_EXTENSION/Contents/MacOS" "$FINDER_EXTENSION/Contents/Resources"
cp build/MacKitFinderNewFile "$FINDER_EXTENSION/Contents/MacOS/"
cp Resources/FinderNewFileExtension/Info.plist "$FINDER_EXTENSION/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $APP_BUNDLE_ID.finder-new-file" "$FINDER_EXTENSION/Contents/Info.plist"
for lproj in Resources/FinderNewFileExtension/*.lproj(N); do
    cp -R "$lproj" "$FINDER_EXTENSION/Contents/Resources/"
done
cp -R Resources/FinderNewFileTemplates "$STAGE/Contents/Resources/"
cp CHANGELOG.md "$STAGE/Contents/Resources/CHANGELOG.md"
for lproj in Resources/*.lproj(N); do
    cp -R "$lproj" "$STAGE/Contents/Resources/"
done
if (( DEV )); then
    # A distinct identity so the Developer build installs and runs next to the
    # official app, with its own permissions, preferences and login item.
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $APP_BUNDLE_ID" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleURLTypes:0:CFBundleURLName $APP_BUNDLE_ID.finder-new-file" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleURLTypes:0:CFBundleURLSchemes:0 mackit-dev-new-file" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $EXECUTABLE" "$STAGE/Contents/Info.plist"
    FAN_PLIST="$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist"
    /usr/libexec/PlistBuddy -c "Set :Label $FAN_HELPER_ID" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Set :BundleProgram Contents/Library/LaunchServices/$FAN_HELPER_ID" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Delete :MachServices:com.dphonor.mackit.fan-control" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Add :MachServices:$FAN_HELPER_ID bool true" "$FAN_PLIST"
    # Stamp the source commit + build time so the running dev app shows (in About)
    # exactly which code it was compiled from. Lets you verify it matches HEAD before
    # testing, instead of unknowingly running a stale build. Dev-only; never shipped.
    SHA="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
    [[ -n "$(git status --porcelain 2>/dev/null)" ]] && SHA="$SHA-dirty"
    /usr/libexec/PlistBuddy -c "Add :MacKitBuildCommit string '$SHA · $(date '+%Y-%m-%d %H:%M')'" "$STAGE/Contents/Info.plist"
    echo "  stamped dev build: $SHA"
fi
FAN_HELPER_VERSION="$(
    export LC_ALL=C
    /usr/bin/shasum -a 256 \
        "$STAGE/Contents/Library/LaunchServices/$FAN_HELPER_ID" \
        "$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist" \
        | /usr/bin/awk '{print $1}' | /usr/bin/shasum -a 256 \
        | /usr/bin/awk '{print $1}'
)"
/usr/libexec/PlistBuddy -c "Add :MacKitFanControlHelperVersion string '$FAN_HELPER_VERSION'" \
    "$STAGE/Contents/Info.plist"
printf 'APPL????' > "$STAGE/Contents/PkgInfo"
cp build/AppIcon.icns "$STAGE/Contents/Resources/AppIcon.icns"
cp Sources/RecorderGIFCodec/vendor/cgif/LICENSE "$STAGE/Contents/Resources/cgif-LICENSE.txt"
cp build/MenuBarIcon.png build/MenuBarIcon@2x.png build/BrandMark.png "$STAGE/Contents/Resources/"
if [[ -f build/Assets.car ]]; then
    cp build/Assets.car "$STAGE/Contents/Resources/Assets.car"
fi
if [[ -d Resources/Gifs ]]; then
    mkdir -p "$STAGE/Contents/Resources/Gifs"
    cp Resources/Gifs/*.gif "$STAGE/Contents/Resources/Gifs/"
fi
if ! cmp -s Resources/Gifs/highlights-notch.gif "$STAGE/Contents/Resources/Gifs/highlights-notch.gif"; then
    echo "Dynamic Island tour GIF is missing or differs from the bundled copy" >&2
    exit 1
fi
if [[ -d Resources/Images ]]; then
    mkdir -p "$STAGE/Contents/Resources/Images"
    cp Resources/Images/* "$STAGE/Contents/Resources/Images/"
fi
xattr -c -r "$STAGE" 2>/dev/null || true

# Signing, in order of preference:
#   1. Developer ID Application — the real, Apple-issued identity used for
#      notarized releases. Signed with the hardened runtime (required for
#      notarization), the app's entitlements and a secure timestamp. Gives a
#      stable, team-based designated requirement, so permissions persist across
#      updates AND Gatekeeper shows no "unverified developer" warning.
#   2. "MacKit Utils Signing" — the legacy stable self-signed identity, kept
#      as a fallback so contributors without a Developer ID still get a constant
#      designated requirement across their local builds.
#   3. Ad-hoc — fresh clone with no identity at all.
DEVID="$(developer_id_identity)"
# Both builds use the same read-only domain for menu presentation; only
# the bundle identifier differs. File requests are authenticated separately.
cp "$ENTITLEMENTS" "$STAGE/Contents/Resources/Signing.entitlements"
FINDER_MENU_ENTITLEMENTS="$FINDER_EXTENSION/Contents/Resources/Signing.entitlements"
cp Resources/FinderNewFileExtension/Entitlements.plist "$FINDER_MENU_ENTITLEMENTS"
/usr/libexec/PlistBuddy -c 'Add :com.apple.security.temporary-exception.shared-preference.read-only array' "$FINDER_MENU_ENTITLEMENTS"
/usr/libexec/PlistBuddy -c "Add :com.apple.security.temporary-exception.shared-preference.read-only:0 string $APP_BUNDLE_ID.finder-new-file-menu" "$FINDER_MENU_ENTITLEMENTS"
codesign_app() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        sign_finder_new_file_extension "$target" "$DEVID" 1
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --entitlements "$target/Contents/Resources/Signing.entitlements" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        sign_finder_new_file_extension "$target" "$LEGACY_IDENTITY"
        codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$target"
    else
        sign_finder_new_file_extension "$target" -
        codesign --force --strip-disallowed-xattrs --sign - "$target"
    fi
}

codesign_fan_helper() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --identifier "$FAN_HELPER_ID" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --identifier "$FAN_HELPER_ID" \
            --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --identifier "$FAN_HELPER_ID" --sign - "$target"
    fi
}

codesign_now_playing_adapter() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --identifier "$NOW_PLAYING_ADAPTER_ID" \
            --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --identifier "$NOW_PLAYING_ADAPTER_ID" --sign - "$target"
    fi
}

sign_bundle() {
    local bundle="$1"
    local executable="$bundle/Contents/MacOS/$EXECUTABLE"
    local helper="$bundle/Contents/Library/LaunchServices/$FAN_HELPER_ID"
    local adapter="$bundle/Contents/Frameworks/$NOW_PLAYING_ADAPTER"

    if [[ -n "$DEVID" ]]; then
        echo "  signing with Developer ID (hardened runtime): $DEVID"
    elif legacy_identity_installed; then
        echo "  signing with legacy self-signed identity: $LEGACY_IDENTITY"
    else
        echo "  signing ad-hoc (no identity installed — run Tools/setup-signing.sh)"
    fi
    [[ -f "$helper" ]] && codesign_fan_helper "$helper"
    [[ -f "$adapter" ]] && codesign_now_playing_adapter "$adapter"
    codesign_app "$bundle"

    # If local filesystem metadata invalidates the first signature, sign once
    # more. The installed Developer bundle is signed again after the final copy.
    if ! codesign --verify --deep --strict "$bundle" >/dev/null 2>&1; then
        echo "  re-signing after filesystem metadata settled"
        xattr -c -r "$bundle" 2>/dev/null || true
        [[ -f "$helper" ]] && codesign_fan_helper "$helper"
        [[ -f "$adapter" ]] && codesign_now_playing_adapter "$adapter"
        codesign_app "$bundle"
    fi
    [[ -f "$executable" ]] && codesign --verify --strict "$executable"
    [[ -f "$helper" ]] && codesign --verify --strict "$helper"
    [[ -f "$adapter" ]] && codesign --verify --strict "$adapter"
    codesign --verify --deep --strict "$bundle"
}

sign_installed_bundle() {
    local bundle="$1"
    wait_for_install_metadata "$bundle"
    sign_bundle "$bundle"
}

sign_bundle "$STAGE"

process_is_running() {
    local proc="$1"
    if (( ${#proc} > 15 )); then
        pgrep -f "/Contents/MacOS/$proc" >/dev/null 2>&1
    else
        pgrep -x "$proc" >/dev/null 2>&1
    fi
}

stop_process() {
    local proc="$1"
    if (( ${#proc} > 15 )); then
        pkill -f "/Contents/MacOS/$proc" 2>/dev/null || true
    else
        pkill -x "$proc" 2>/dev/null || true
    fi
    for _ in {1..50}; do
        if ! process_is_running "$proc"; then
            return 0
        fi
        sleep 0.1
    done
    echo "✗ $proc is still running — quit it and retry" >&2
    return 1
}

wait_for_install_metadata() {
    local bundle="$1"
    local missing
    for _ in {1..50}; do
        missing=0
        while IFS= read -r file; do
            if ! xattr -p com.apple.provenance "$file" >/dev/null 2>&1; then
                missing=1
                break
            fi
        done < <(find "$bundle/Contents" -type f ! -path "*/_CodeSignature/*")
        if (( missing == 0 )); then
            return 0
        fi
        sleep 0.1
    done
}

# Installed development builds only need the copy in /Applications. Retaining
# another app in each checkout pollutes application search with stale builds.
if (( DEV )); then
    for old_bundle in "build/stage/$APP_NAME.app" "build/stage.noindex/$APP_NAME.app"; do
        if [[ -d "$old_bundle" ]]; then
            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
                -u "$PWD/$old_bundle" >/dev/null 2>&1 || true
            rm -rf "$old_bundle"
        fi
    done
fi

if (( !DEV || !INSTALL )); then
    STAGE_DIRECTORY="build/stage"
    (( DEV )) && STAGE_DIRECTORY="build/stage.noindex"
    mkdir -p "$STAGE_DIRECTORY"
    BUILD_STAGE="$STAGE_DIRECTORY/$APP_NAME.app"
    rm -rf "$BUILD_STAGE"
    ditto --noextattr --noqtn "$STAGE" "$BUILD_STAGE"
    xattr -c -r "$BUILD_STAGE" 2>/dev/null || true
    if ! codesign --verify --deep --strict "$BUILD_STAGE" >/dev/null 2>&1; then
        if xattr -lr "$BUILD_STAGE" 2>/dev/null | grep -Eq 'com\.apple\.(FinderInfo|ResourceFork|provenance|fileprovider)'; then
            echo "  staging copy has local filesystem metadata; temp bundle was verified"
        else
            codesign --verify --deep --strict "$BUILD_STAGE"
        fi
    fi
    echo "✓ Bundle ready: $BUILD_STAGE"
fi

if (( INSTALL )); then
    echo "▸ Installing into /Applications…"
    stop_process "$EXECUTABLE"
    # Only an official install replaces the pre-rename official apps. The
    # Developer variant must coexist with them just as it does with MacKit.
    if (( ! DEV )); then
        for legacy in "Vorss:Vorss" "MacKit Utils:MacKitUtils"; do
            name="${legacy%%:*}"; proc="${legacy##*:}"
            if [[ -d "/Applications/$name.app" ]]; then
                stop_process "$proc"
                rm -rf "/Applications/$name.app"
                echo "  (legacy $name.app removed)"
            fi
        done
    fi
    INSTALL_DEST="/Applications/$APP_NAME.app"
    rm -rf "$INSTALL_DEST"
    ditto --noextattr --noqtn "$STAGE" "$INSTALL_DEST"
    sign_installed_bundle "$INSTALL_DEST"
    echo "✓ Installed: $INSTALL_DEST"
fi
