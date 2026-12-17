// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct ShortcutGuideSheetLayout: Equatable {
    let columns: Int
    let rowHeight: CGFloat
    let rowGap: CGFloat
    let compact: Bool
    let sheetWidth: CGFloat
    let sheetHeight: CGFloat
    let visibleCount: Int
    let totalCount: Int
    let hiddenCount: Int
    let isLoading: Bool

    static let fixedChrome: CGFloat = 142
    static let emptyBodyHeight: CGFloat = 78

    static func compute(itemCount: Int, isLoading: Bool, sheetWidth: CGFloat, maxHeight: CGFloat) -> Self {
        let inner = max(240, sheetWidth - 36)
        func columns(minWidth: CGFloat, gap: CGFloat) -> Int {
            max(1, min(5, Int(floor((inner + gap) / (minWidth + gap)))))
        }
        guard itemCount > 0 else {
            return Self(columns: 1, rowHeight: 40, rowGap: 5, compact: false, sheetWidth: sheetWidth,
                        sheetHeight: min(maxHeight, fixedChrome + emptyBodyHeight),
                        visibleCount: 0, totalCount: 0, hiddenCount: 0, isLoading: isLoading)
        }
        let normalColumns = max(1, min(4, columns(minWidth: 220, gap: 10)))
        let normalRows = Int(ceil(Double(itemCount) / Double(normalColumns)))
        let normalHeight = fixedChrome + CGFloat(normalRows) * 40 + CGFloat(max(0, normalRows - 1)) * 5
        if normalHeight <= maxHeight {
            return Self(columns: normalColumns, rowHeight: 40, rowGap: 5, compact: false,
                        sheetWidth: sheetWidth, sheetHeight: normalHeight, visibleCount: itemCount,
                        totalCount: itemCount, hiddenCount: 0, isLoading: isLoading)
        }
        let compactColumns = max(normalColumns, min(5, columns(minWidth: 190, gap: 10)))
        let compactRows = Int(ceil(Double(itemCount) / Double(compactColumns)))
        let compactHeight = fixedChrome + CGFloat(compactRows) * 28 + CGFloat(max(0, compactRows - 1)) * 4
        if compactHeight <= maxHeight {
            return Self(columns: compactColumns, rowHeight: 28, rowGap: 4, compact: true,
                        sheetWidth: sheetWidth, sheetHeight: compactHeight, visibleCount: itemCount,
                        totalCount: itemCount, hiddenCount: 0, isLoading: isLoading)
        }
        let availableBody = max(28, maxHeight - fixedChrome)
        let maxRows = max(1, Int(floor((availableBody + 4) / 32)))
        let visible = min(itemCount, compactColumns * maxRows)
        let rows = Int(ceil(Double(visible) / Double(compactColumns)))
        let height = min(maxHeight, fixedChrome + CGFloat(rows) * 28 + CGFloat(max(0, rows - 1)) * 4)
        return Self(columns: compactColumns, rowHeight: 28, rowGap: 4, compact: true,
                    sheetWidth: sheetWidth, sheetHeight: height, visibleCount: visible,
                    totalCount: itemCount, hiddenCount: max(0, itemCount - visible), isLoading: isLoading)
    }
}

/// Layout for the all-combinations overview. Groups stack vertically inside a
/// clipped viewport whose offset follows scroll-wheel events (the panel stays
/// click-through, so holding ⌘ cannot block a click on the app behind it).
struct ShortcutGuideOverviewLayout: Equatable {
    let columns: Int
    let rowHeight: CGFloat
    let rowGap: CGFloat
    let sheetHeight: CGFloat
    let maxScroll: CGFloat

    static let groupHeaderHeight: CGFloat = 24
    static let groupHeaderSpacing: CGFloat = 6
    static let groupGap: CGFloat = 12
    static let groupEmptyRowHeight: CGFloat = 24
    /// Height of the fixed combination-index row (chips + bottom padding).
    static let indexBarHeight: CGFloat = 32
    static let indexBarMinWidth: CGFloat = 700

    static func compute(groups: [ShortcutGuideGroup], sheetWidth: CGFloat, maxHeight: CGFloat) -> Self {
        let inner = max(240, sheetWidth - 36)
        let columns = max(1, min(4, Int(floor((inner + 10) / (220 + 10)))))
        let rowHeight: CGFloat = 40
        let rowGap: CGFloat = 5
        var content: CGFloat = 0
        for (index, group) in groups.enumerated() {
            if index > 0 { content += groupGap }
            content += groupHeaderHeight + groupHeaderSpacing
            if group.items.isEmpty {
                content += groupEmptyRowHeight
                continue
            }
            let rows = Int(ceil(Double(group.items.count) / Double(columns)))
            content += CGFloat(rows) * rowHeight + CGFloat(max(0, rows - 1)) * rowGap
        }
        let fixed = ShortcutGuideSheetLayout.fixedChrome
            + (sheetWidth >= indexBarMinWidth ? indexBarHeight : 0)
        let sheetHeight = max(230, min(maxHeight, fixed + content))
        return Self(columns: columns, rowHeight: rowHeight, rowGap: rowGap,
                    sheetHeight: sheetHeight, maxScroll: max(0, content - (sheetHeight - fixed)))
    }
}

@MainActor
final class ShortcutGuideHUDController {
    private var panel: NSPanel?
    private var hostingView: NSHostingView<ShortcutGuideHUDView>?
    private var lastRenderKey = ""
    private var lastPresentation: ShortcutGuidePresentation?
    private var lastLayout: ShortcutGuideSheetLayout?
    private var lastOverview: ShortcutGuideOverviewLayout?
    private var scrollOffset: CGFloat = 0
    private var maxScroll: CGFloat = 0
    private var scrollGlobalMonitor: Any?
    private var scrollLocalMonitor: Any?
    private(set) var isVisible = false

    init() {
        scrollGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 14
            Task { @MainActor [weak self] in self?.applyScroll(delta: delta) }
        }
        scrollLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 14
            Task { @MainActor [weak self] in self?.applyScroll(delta: delta) }
            return event
        }
    }

    func show(_ presentation: ShortcutGuidePresentation) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let key = presentation.renderKey
        if isVisible, key == lastRenderKey { return }
        let width = min(1060, max(360, screen.visibleFrame.width - 32))
        let maxHeight = max(230, screen.visibleFrame.height - 24)
        let layout = ShortcutGuideSheetLayout.compute(itemCount: presentation.items.count,
                                                      isLoading: presentation.isLoadingMenu,
                                                      sheetWidth: width, maxHeight: maxHeight)
        let overview = presentation.isOverview
            ? ShortcutGuideOverviewLayout.compute(groups: presentation.groups,
                                                  sheetWidth: width, maxHeight: maxHeight)
            : nil
        maxScroll = overview?.maxScroll ?? 0
        if overview == nil { scrollOffset = 0 } else { scrollOffset = min(max(scrollOffset, 0), maxScroll) }
        if panel == nil {
            let p = OverlayPanel(contentRect: .zero,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            p.ignoresMouseEvents = true
            p.becomesKeyOnlyIfNeeded = true
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.animationBehavior = .none
            let hosting = NSHostingView(rootView: ShortcutGuideHUDView(
                presentation: presentation, layout: layout, overview: overview, scrollOffset: scrollOffset))
            p.contentView = hosting
            hostingView = hosting
            panel = p
        }
        guard let panel, let hostingView else { return }
        hostingView.rootView = ShortcutGuideHUDView(
            presentation: presentation, layout: layout, overview: overview, scrollOffset: scrollOffset)
        let height = overview?.sheetHeight ?? layout.sheetHeight
        let size = NSSize(width: width, height: height)
        let topY = screen.visibleFrame.maxY - 6
        panel.setFrame(NSRect(x: screen.visibleFrame.midX - size.width / 2,
                              y: topY - size.height, width: size.width, height: size.height),
                       display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        isVisible = true
        lastRenderKey = key
        lastPresentation = presentation
        lastLayout = layout
        lastOverview = overview
    }

    private func applyScroll(delta: CGFloat) {
        guard isVisible, maxScroll > 0 else { return }
        let next = max(0, min(maxScroll, scrollOffset - delta))
        guard abs(next - scrollOffset) > 0.5 else { return }
        scrollOffset = next
        guard let hostingView, let presentation = lastPresentation, let layout = lastLayout else { return }
        hostingView.rootView = ShortcutGuideHUDView(
            presentation: presentation, layout: layout, overview: lastOverview, scrollOffset: scrollOffset)
    }

    func hide() {
        guard isVisible || panel != nil else { return }
        panel?.orderOut(nil)
        panel?.alphaValue = 1
        isVisible = false
        lastRenderKey = ""
        scrollOffset = 0
        maxScroll = 0
    }

    func teardown() {
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        hostingView = nil
        isVisible = false
        lastRenderKey = ""
        lastPresentation = nil
        lastLayout = nil
        lastOverview = nil
        scrollOffset = 0
        maxScroll = 0
        if let scrollGlobalMonitor { NSEvent.removeMonitor(scrollGlobalMonitor) }
        if let scrollLocalMonitor { NSEvent.removeMonitor(scrollLocalMonitor) }
        scrollGlobalMonitor = nil
        scrollLocalMonitor = nil
    }
}

struct ShortcutGuideHUDView: View {
    let presentation: ShortcutGuidePresentation
    let layout: ShortcutGuideSheetLayout
    let overview: ShortcutGuideOverviewLayout?
    let scrollOffset: CGFloat

    private var strings: ShortcutGuideStrings { ShortcutGuideStrings.localized(presentation.languageCode) }
    private var accent: Color { Color.accentColor }
    private let amber = Color(red: 1.0, green: 0.77, blue: 0.47)
    private let mint = Color(red: 0.55, green: 0.83, blue: 0.70)
    private var visibleItems: [ShortcutGuideItem] { Array(presentation.items.prefix(layout.visibleCount)) }

    var body: some View {
        let s = strings
        VStack(spacing: 0) {
            header.padding(.bottom, 10)
            metaRow.padding(.bottom, 10)
            if overview != nil, layout.sheetWidth >= ShortcutGuideOverviewLayout.indexBarMinWidth {
                overviewIndex
            }
            separator
            if let overview {
                overviewBody(overview).padding(.vertical, 10)
            } else {
                bodyContent.padding(.vertical, 10)
            }
            separator
            footer.padding(.top, 8)
        }
        .padding(.top, 14)
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
        .frame(width: layout.sheetWidth, height: overview?.sheetHeight ?? layout.sheetHeight, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(red: 0.027, green: 0.035, blue: 0.043).opacity(0.985))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.8))
        )
        .environment(\.colorScheme, .dark)
        .accessibilityLabel(s.title)
    }

    private var separator: some View {
        Rectangle().fill(Color.white.opacity(0.085)).frame(height: 1)
    }

    private var header: some View {
        let s = strings
        return HStack(spacing: 10) {
            appIcon
            VStack(alignment: .leading, spacing: 2) {
                Text(presentation.appName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.96)).lineLimit(1)
                Text(presentation.contextKind.label(s))
                    .font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                Text(s.holding).font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
                ForEach(presentation.modifiers.displayGlyphs, id: \.self) { glyph in
                    ShortcutGuideKeycap(text: glyph, highlighted: true, compact: false)
                }
            }
        }
        .frame(height: 32)
    }

    @ViewBuilder
    private var appIcon: some View {
        if let image = presentation.appIcon {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.15), lineWidth: 0.6))
        } else {
            Text(monogram).font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.92)).frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.15), lineWidth: 0.6))
        }
    }

    private var monogram: String {
        String(presentation.appName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased()
    }

    private var metaRow: some View {
        let s = strings
        return HStack(spacing: 8) {
            if presentation.isLoadingMenu {
                pill(symbol: "◌", text: s.loadingMenus, color: Color.white.opacity(0.72))
            } else {
                pill(symbol: "✓", text: String(format: s.menuVerifiedFormat, presentation.menuVerifiedCount), color: accent)
            }
            if presentation.appRuleCount > 0 {
                pill(symbol: "◆", text: String(format: s.appRulesFormat, presentation.appRuleCount), color: mint)
            }
            pill(symbol: "◇", text: String(format: s.universalRulesFormat, presentation.universalCount), color: amber)
            Spacer(minLength: 0)
            if layout.sheetWidth >= 780, !visibleItems.isEmpty, !presentation.suggestions.isEmpty {
                otherCombos
            } else if layout.sheetWidth >= 620 {
                Text(hintText).font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.64)).lineLimit(1)
            }
        }
        .frame(height: 22)
    }

    private var overviewIndex: some View {
        let s = strings
        return HStack(spacing: 5) {
            Text(s.groupsLead).font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.45)).lineLimit(1)
            ForEach(presentation.groups) { group in
                HStack(spacing: 3) {
                    Text(group.modifiers.displayString)
                        .font(.system(size: 10, weight: group.isHeld ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(group.isHeld ? accent : Color.white.opacity(0.82))
                        .lineLimit(1)
                    Text("\(group.items.count)")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.white.opacity(group.isHeld ? 0.82 : 0.42))
                }
                .padding(.horizontal, 5).padding(.vertical, 2.5)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(group.isHeld ? accent.opacity(0.16) : Color.white.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(group.isHeld ? accent.opacity(0.42) : Color.white.opacity(0.06), lineWidth: 0.6))
                .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .frame(height: 22)
        .padding(.bottom, 10)
    }

    private var otherCombos: some View {
        let s = strings
        return HStack(spacing: 5) {
            Text(s.otherCombosLead).font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.48)).lineLimit(1)
            ForEach(presentation.suggestions) { suggestion in
                HStack(spacing: 3) {
                    Text(suggestion.label)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.86))
                    Text(String(format: s.suggestionCountFormat, suggestion.count))
                        .font(.system(size: 9.5)).foregroundStyle(Color.white.opacity(0.48))
                }
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.05)))
                .fixedSize()
            }
        }
        .lineLimit(1)
    }

    private func pill(symbol: String, text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Text(symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
            Text(text).font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.82)).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.045)))
        .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 0.6))
        .fixedSize()
    }

    private var hintText: String {
        let s = strings
        if presentation.isOverview { return s.overviewHint }
        if visibleItems.isEmpty { return presentation.isLoadingMenu ? s.hintLoading : s.hintDismissEmpty }
        return s.hintDismissKey
    }
}

extension ShortcutGuideHUDView {
    @ViewBuilder
    var bodyContent: some View {
        if visibleItems.isEmpty {
            if presentation.isLoadingMenu {
                loadingState.frame(height: ShortcutGuideSheetLayout.emptyBodyHeight)
            } else {
                emptyState.frame(height: ShortcutGuideSheetLayout.emptyBodyHeight)
            }
        } else {
            let columns = Array(repeating: GridItem(.flexible(minimum: 0, maximum: .infinity),
                                                    spacing: 10, alignment: .top),
                                count: layout.columns)
            LazyVGrid(columns: columns, alignment: .leading, spacing: layout.rowGap) {
                ForEach(Array(visibleItems.enumerated()), id: \.element.id) { pair in
                    ShortcutGuideRowView(item: pair.element, rowHeight: layout.rowHeight,
                                         compact: layout.compact, isTop: pair.offset == 0, strings: strings)
                }
            }
        }
    }

    @ViewBuilder
    func overviewBody(_ overview: ShortcutGuideOverviewLayout) -> some View {
        let s = strings
        GeometryReader { proxy in
            let columns = Array(repeating: GridItem(.flexible(minimum: 0, maximum: .infinity),
                                                    spacing: 10, alignment: .top),
                                count: overview.columns)
            LazyVStack(alignment: .leading, spacing: ShortcutGuideOverviewLayout.groupGap) {
                ForEach(presentation.groups) { group in
                    VStack(alignment: .leading, spacing: ShortcutGuideOverviewLayout.groupHeaderSpacing) {
                        groupHeader(group)
                        if group.items.isEmpty {
                            Text(s.groupEmpty)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.white.opacity(0.42)).lineLimit(1)
                                .frame(height: ShortcutGuideOverviewLayout.groupEmptyRowHeight,
                                       alignment: .leading)
                        } else {
                            LazyVGrid(columns: columns, alignment: .leading, spacing: overview.rowGap) {
                                ForEach(Array(group.items.enumerated()), id: \.element.id) { pair in
                                    ShortcutGuideRowView(item: pair.element, rowHeight: overview.rowHeight,
                                                         compact: false, isTop: pair.offset == 0, strings: s)
                                }
                            }
                        }
                    }
                }
            }
            .frame(width: proxy.size.width, alignment: .topLeading)
            .offset(y: -scrollOffset)
        }
        .clipped()
    }

    private func groupHeader(_ group: ShortcutGuideGroup) -> some View {
        let s = strings
        return HStack(spacing: 6) {
            ForEach(Array(group.modifiers.displayGlyphs.enumerated()), id: \.offset) { pair in
                ShortcutGuideKeycap(text: pair.element, highlighted: group.isHeld, compact: false)
            }
            Text(String(format: s.suggestionCountFormat, group.items.count))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
            if group.isHeld {
                Text(s.heldTag)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(accent).lineLimit(1)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule().fill(accent.opacity(0.14)))
            }
            Spacer(minLength: 0)
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
        }
        .frame(height: ShortcutGuideOverviewLayout.groupHeaderHeight)
    }

    private var loadingState: some View {
        HStack(spacing: 10) {
            ProgressView().progressViewStyle(.circular).controlSize(.small)
            Text(strings.loadingAppMenus).font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(0.74)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        let s = strings
        let display = presentation.modifiers.displayString
        let suggestions = presentation.suggestions
        let detail = String(format: s.emptyDetailFormat, display)
            + (suggestions.isEmpty ? s.emptyNoSuggestion : s.emptySuggestionLead)
        return HStack(spacing: 14) {
            Text(display)
                .font(.system(size: display.count > 2 ? 17 : 24, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.94)).lineLimit(1)
                .padding(.horizontal, 9).frame(minWidth: 58, minHeight: 54)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.055)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.11), lineWidth: 0.8))
            VStack(alignment: .leading, spacing: 4) {
                Text(s.emptyTitle).font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94)).lineLimit(1)
                Text(detail).font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
                if !suggestions.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        suggestionChips(4)
                        suggestionChips(3)
                        suggestionChips(2)
                        suggestionChips(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func suggestionChips(_ count: Int) -> some View {
        let s = strings
        return HStack(spacing: 6) {
            ForEach(Array(presentation.suggestions.prefix(count))) { suggestion in
                HStack(spacing: 4) {
                    Text(suggestion.label)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(accent)
                    Text(String(format: s.suggestionCountFormat, suggestion.count))
                        .font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.68))
                }
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.055)))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Color.white.opacity(0.09), lineWidth: 0.6))
                .fixedSize()
            }
        }
    }

    private var footer: some View {
        let s = strings
        return HStack(spacing: 6) {
            if presentation.isOverview {
                Text(String(format: s.overviewFooterFormat, presentation.groups.count, presentation.items.count))
                    .font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1).minimumScaleFactor(0.8)
            } else {
                Text(String(format: s.footerExactFormat, presentation.modifiers.displayString, visibleItems.count))
                    .font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            if presentation.unavailableCount > 0 {
                Text(String(format: s.unavailableNoteFormat, presentation.unavailableCount))
                    .font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.62)).lineLimit(1)
            }
            if !presentation.isOverview, layout.hiddenCount > 0 {
                Text(String(format: s.overflowFormat, layout.hiddenCount))
                    .font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.7)).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(s.footerRight).font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.5)).lineLimit(1)
        }
        .frame(height: 14)
    }
}

struct ShortcutGuideKeycap: View {
    let text: String
    let highlighted: Bool
    let compact: Bool
    private var accent: Color { Color.accentColor }

    var body: some View {
        Text(text)
            .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(highlighted ? accent : Color.white.opacity(0.92))
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, compact ? 3.5 : 4.5)
            .frame(minWidth: compact ? 19 : 21, minHeight: compact ? 19 : 21)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(highlighted ? accent.opacity(0.16) : Color.white.opacity(0.075)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(highlighted ? accent.opacity(0.45) : Color.white.opacity(0.16), lineWidth: 0.7))
    }
}

struct ShortcutGuideRowView: View {
    let item: ShortcutGuideItem
    let rowHeight: CGFloat
    let compact: Bool
    let isTop: Bool
    let strings: ShortcutGuideStrings
    private var accent: Color { Color.accentColor }
    private let amber = Color(red: 1.0, green: 0.77, blue: 0.47)
    private let mint = Color(red: 0.55, green: 0.83, blue: 0.70)

    var body: some View {
        let s = strings
        HStack(spacing: compact ? 5 : 7) {
            HStack(spacing: 2) {
                ForEach(Array(item.keys.enumerated()), id: \.offset) { pair in
                    ShortcutGuideKeycap(text: pair.element, highlighted: isTop && item.isAvailable,
                                        compact: compact)
                }
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: compact ? 11 : 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(item.isAvailable ? 0.95 : 0.52)).lineLimit(1)
                if !compact {
                    Text(item.detail).font(.system(size: 10))
                        .foregroundStyle(Color.white.opacity(item.isAvailable ? 0.46 : 0.30)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            badge(s)
        }
        .padding(.horizontal, 7)
        .frame(height: rowHeight)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(isTop && item.isAvailable ? accent.opacity(0.085)
                  : Color.white.opacity(item.isAvailable ? 0.028 : 0.014)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(isTop && item.isAvailable ? accent.opacity(0.24)
                    : Color.white.opacity(item.isAvailable ? 0.055 : 0.03), lineWidth: 0.7))
    }

    private func badge(_ strings: ShortcutGuideStrings) -> some View {
        let isUnavailable = !item.isAvailable
        let label = isUnavailable ? strings.unavailableTag : item.source.label(strings)
        let color: Color
        if isUnavailable {
            color = Color.white.opacity(0.52)
        } else {
            switch item.source {
            case .menu: color = accent
            case .appPack: color = mint
            case .universal: color = amber
            }
        }
        return Text(label)
            .font(.system(size: 9, weight: .medium)).foregroundStyle(color).lineLimit(1)
            .padding(.horizontal, 4).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color.opacity(0.1)))
            .fixedSize()
    }
}
