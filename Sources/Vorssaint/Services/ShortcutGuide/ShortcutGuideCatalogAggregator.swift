// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Merges live menu rules with offline rules. Live menu items win on the
/// same chord; two menu commands sharing a chord become one row, preferring
/// the enabled one, and enabled rows always sort ahead of disabled ones.
enum ShortcutGuideCatalogAggregator {
    private struct MergedRule {
        var primary: ShortcutGuideRule
        var aliases: [String]
        let order: Int
    }

    static func items(for modifiers: ShortcutGuideModifiers,
                      menuRules: [ShortcutGuideRule],
                      universalRules: [ShortcutGuideRule]) -> [ShortcutGuideItem] {
        mergedRules(for: modifiers, menuRules: menuRules, universalRules: universalRules).map { merged in
            let aliasText = merged.aliases.isEmpty ? nil : "↔ " + merged.aliases.joined(separator: " / ")
            return ShortcutGuideItem(id: merged.primary.chordKey,
                                     modifiers: merged.primary.modifiers,
                                     keyLabel: merged.primary.keyLabel,
                                     title: merged.primary.title,
                                     detail: aliasText ?? merged.primary.path,
                                     source: merged.primary.source,
                                     isAvailable: merged.primary.isAvailable,
                                     requiresFunction: merged.primary.requiresFunction)
        }
    }

    /// Every combination that has at least one item, in the canonical order,
    /// with the held combination moved to the top and tagged. Combinations
    /// with nothing to show are left out instead of rendering empty sections.
    static func groups(menuRules: [ShortcutGuideRule],
                       universalRules: [ShortcutGuideRule],
                       held: ShortcutGuideModifiers) -> [ShortcutGuideGroup] {
        var built: [ShortcutGuideModifiers: [ShortcutGuideItem]] = [:]
        for combo in ShortcutGuideModifiers.allTriggerCombinations {
            let list = items(for: combo, menuRules: menuRules, universalRules: universalRules)
            if !list.isEmpty { built[combo] = list }
        }
        var order = ShortcutGuideModifiers.overviewOrder
        if built[held] != nil, let index = order.firstIndex(of: held) {
            order.remove(at: index)
            order.insert(held, at: 0)
        }
        var result: [ShortcutGuideGroup] = []
        // A held combination with no bindings still gets its own first
        // section, so "Held now" never points at nothing.
        if built[held] == nil {
            result.append(ShortcutGuideGroup(modifiers: held, items: [], isHeld: true))
        }
        for combo in order {
            guard let list = built[combo] else { continue }
            result.append(ShortcutGuideGroup(modifiers: combo, items: list, isHeld: combo == held))
        }
        return result
    }

    static func suggestions(excluding modifiers: ShortcutGuideModifiers,
                            menuRules: [ShortcutGuideRule],
                            universalRules: [ShortcutGuideRule],
                            limit: Int = 4) -> [ShortcutGuideSuggestion] {
        var result: [ShortcutGuideSuggestion] = []
        for combo in ShortcutGuideModifiers.allTriggerCombinations where combo != modifiers {
            let count = mergedRules(for: combo, menuRules: menuRules, universalRules: universalRules).count
            if count > 0 {
                result.append(ShortcutGuideSuggestion(label: combo.displayString, count: count))
            }
        }
        result.sort { lhs, rhs in
            lhs.count != rhs.count ? lhs.count > rhs.count : lhs.label < rhs.label
        }
        return Array(result.prefix(limit))
    }

    private static func mergedRules(for modifiers: ShortcutGuideModifiers,
                                    menuRules: [ShortcutGuideRule],
                                    universalRules: [ShortcutGuideRule]) -> [MergedRule] {
        var byChord: [String: MergedRule] = [:]
        var order = 0

        func insert(_ rule: ShortcutGuideRule, allowAliases: Bool) {
            guard rule.modifiers == modifiers else { return }
            let key = rule.chordKey
            if var existing = byChord[key] {
                // A live menu wins over the general rule unless it is the
                // disabled one and an enabled alias exists for the same chord.
                guard allowAliases, existing.primary.source == .menu, rule.source == .menu else { return }
                if rule.title == existing.primary.title || existing.aliases.contains(rule.title) { return }
                let replacesPrimary: Bool
                if rule.isAvailable != existing.primary.isAvailable {
                    replacesPrimary = rule.isAvailable
                } else {
                    replacesPrimary = effectivePriority(rule) > effectivePriority(existing.primary)
                }
                if replacesPrimary {
                    let oldTitle = existing.primary.title
                    existing.primary = rule
                    if oldTitle != rule.title, !existing.aliases.contains(oldTitle) {
                        existing.aliases.insert(oldTitle, at: 0)
                    }
                    existing.aliases.removeAll { $0 == rule.title }
                    existing.aliases = Array(existing.aliases.prefix(2))
                } else if rule.isAvailable == existing.primary.isAvailable {
                    existing.aliases.append(rule.title)
                    existing.aliases = Array(existing.aliases.prefix(2))
                }
                byChord[key] = existing
                return
            }
            byChord[key] = MergedRule(primary: rule, aliases: [], order: order)
            order += 1
        }

        for rule in menuRules { insert(rule, allowAliases: true) }
        for rule in universalRules { insert(rule, allowAliases: false) }
        return byChord.values.sorted { lhs, rhs in
            if lhs.primary.isAvailable != rhs.primary.isAvailable {
                return lhs.primary.isAvailable
            }
            let lp = effectivePriority(lhs.primary), rp = effectivePriority(rhs.primary)
            return lp != rp ? lp > rp : lhs.order < rhs.order
        }
    }

    private static func effectivePriority(_ rule: ShortcutGuideRule) -> Double {
        let extra = max(0, rule.modifiers.rawValue.nonzeroBitCount - 1)
        return rule.priority - Double(extra) * 0.15
    }
}
