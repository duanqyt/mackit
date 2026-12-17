// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The monitor as one page: CPU, GPU, memory, network, disk, power and the
/// environment strip share a single surface. Tapping a reading unfolds that
/// metric's detail underneath, so the overview never disappears the way it
/// did when every card pushed a separate detail page.
struct MonitorDashboardSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var monitor = SystemMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    var collapsible = true

    @AppStorage(DefaultsKey.monitorShowSystem) private var showSystem = true
    @AppStorage(DefaultsKey.monitorShowNetwork) private var showNetwork = true
    @AppStorage(DefaultsKey.monitorShowDisk) private var showDisk = true
    @AppStorage(DefaultsKey.monitorShowPower) private var showPower = true
    @AppStorage(DefaultsKey.networkSpeedUnit) private var networkSpeedUnit = NetworkSpeedUnit.bytes
    @AppStorage(DefaultsKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius.rawValue

    @State private var expanded: MetricDetailKind?

    private var snapshot: SystemSnapshot { monitor.snapshot }
    private var inBits: Bool { networkSpeedUnit == .bits }
    private var cpuAvailable: Bool { showSystem && AppFeature.monitorCPU.isAvailable }
    private var gpuAvailable: Bool { showSystem && AppFeature.monitorGPU.isAvailable }
    private var memoryAvailable: Bool { showSystem && AppFeature.monitorMemory.isAvailable }

    var body: some View {
        PanelSection(.system, title: l10n.s.systemSection, collapsible: collapsible) {
            if hasAnyReading {
                VStack(spacing: 8) {
                    vitalsCard
                    if let expanded, isVital(expanded) || isEnvironment(expanded) {
                        inlineDetail(expanded)
                    }
                    if hasThroughput {
                        throughputCard
                    }
                    if let expanded, isThroughput(expanded) {
                        inlineDetail(expanded)
                    }
                }
                .animation(.easeOut(duration: 0.16), value: expanded)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    statusBar
                    Text(l10n.s.monitorUnavailable)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .panelCard()
            }
        }
        .onDisappear { expanded = nil }
    }

    private var vitalsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            statusBar
            vitalsRow
            if hasEnvironment {
                Divider().opacity(0.45)
                environmentStrip
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelCard()
    }

    private var throughputCard: some View {
        throughput
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelCard()
    }

    private var hasAnyReading: Bool {
        cpuAvailable || gpuAvailable || memoryAvailable
            || hasThroughput || hasEnvironment
    }

    private var hasThroughput: Bool {
        (showNetwork && AppFeature.monitorNetwork.isAvailable)
            || (showDisk && AppFeature.monitorDisk.isAvailable && rootDisk != nil)
            || (showPower && AppFeature.monitorPower.isAvailable && snapshot.power != nil)
    }

    private var hasEnvironment: Bool {
        !environmentChips.isEmpty
    }

    private func isVital(_ kind: MetricDetailKind) -> Bool {
        kind == .cpu || kind == .gpu || kind == .memory
    }

    private func isThroughput(_ kind: MetricDetailKind) -> Bool {
        kind == .network || kind == .disk || kind == .power
    }

    private func isEnvironment(_ kind: MetricDetailKind) -> Bool {
        kind == .battery || kind == .fan || kind == .connectedDevices
    }

    /// One sentence for the whole Mac, so the first thing the eye lands on is
    /// a verdict rather than a grid of unrelated percentages.
    private var statusBar: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(health.color)
                .frame(width: 6, height: 6)
            Text(health.text)
                .font(.system(size: 10, weight: .semibold))
            Spacer(minLength: 0)
            Image(systemName: "clock")
                .font(.system(size: 8.5))
                .foregroundStyle(.tertiary)
            Text("\(l10n.s.systemUptime) \(uptimeText)")
                .font(.system(size: 9))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var health: (text: String, color: Color) {
        let cpu = snapshot.cpuUsage ?? 0
        let gpu = snapshot.gpuUsage ?? 0
        let free = rootDisk.map { max(0, 1 - $0.usedFraction) } ?? 1
        let hottest = [snapshot.cpuTemperature, snapshot.gpuTemperature]
            .compactMap { $0 }.max() ?? 0
        if case .critical = snapshot.memoryPressure {
            return (l10n.s.pressureCritical, PanelMetricColor.red(for: colorScheme))
        }
        if cpu >= 0.9 || gpu >= 0.95 || free <= 0.05 || hottest >= 100 {
            return (l10n.s.pressureCritical, PanelMetricColor.red(for: colorScheme))
        }
        if case .warning = snapshot.memoryPressure {
            return (l10n.s.pressureWarning, PanelMetricColor.yellow(for: colorScheme))
        }
        if cpu >= 0.72 || gpu >= 0.85 || free <= 0.1 || hottest >= 90 {
            return (l10n.s.pressureWarning, PanelMetricColor.yellow(for: colorScheme))
        }
        return (l10n.s.pressureNormal, PanelMetricColor.monitorPressure(.normal, for: colorScheme))
    }

    private var uptimeText: String {
        let total = SystemInfo.wallClockUptimeSeconds() ?? Int(ProcessInfo.processInfo.systemUptime)
        return MetricFormat.uptime(total)
    }

    private var vitalsRow: some View {
        HStack(spacing: 6) {
            if cpuAvailable {
                vitalTile(.cpu, title: l10n.s.cpuLabel, symbol: "cpu",
                          value: percent(snapshot.cpuUsage), level: snapshot.cpuUsage,
                          history: snapshot.cpuHistory,
                          tint: PanelMetricColor.monitorPrimary(for: colorScheme))
            }
            if gpuAvailable {
                vitalTile(.gpu, title: l10n.s.gpuLabel, symbol: "rectangle.connected.to.line.below",
                          value: percent(snapshot.gpuUsage), level: snapshot.gpuUsage,
                          history: snapshot.gpuHistory,
                          tint: PanelMetricColor.monitorGPU(for: colorScheme))
            }
            if memoryAvailable {
                let used = MonitorMemoryMetric.current.value(in: snapshot)
                let ratio = memoryRatio(used)
                vitalTile(.memory, title: l10n.s.memorySection, symbol: "memorychip",
                          value: percent(ratio), level: ratio,
                          history: MonitorMemoryMetric.current.history(in: snapshot),
                          tint: PanelMetricColor.monitorPressure(snapshot.memoryPressure,
                                                                 for: colorScheme))
            }
        }
    }

    private func vitalTile(_ kind: MetricDetailKind, title: String, symbol: String,
                           value: String, level: Double?, history: [Double],
                           tint: Color) -> some View {
        MetricTile(title: title, symbol: symbol, value: value, level: level,
                   history: history, tint: tint, expanded: expanded == kind) {
            toggle(kind)
        }
    }

    @ViewBuilder private var throughput: some View {
        VStack(spacing: 6) {
            if showNetwork, AppFeature.monitorNetwork.isAvailable {
                networkRow
            }
            HStack(spacing: 6) {
                if showDisk, AppFeature.monitorDisk.isAvailable, let disk = rootDisk {
                    diskTile(disk)
                }
                if showPower, AppFeature.monitorPower.isAvailable,
                   let power = snapshot.power, !power.isEmpty {
                    powerTile(power)
                }
            }
        }
    }

    private var networkRow: some View {
        Button { toggle(.network) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "network")
                            .font(.system(size: 9))
                            .foregroundStyle(PanelMetricColor.monitorPrimary(for: colorScheme))
                        Text(l10n.s.networkSection)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        ExpandChevron(expanded: expanded == .network)
                    }
                    rate("arrow.down", value: snapshot.netDownBytesPerSec,
                         color: PanelMetricColor.monitorPrimary(for: colorScheme), big: true)
                    rate("arrow.up", value: snapshot.netUpBytesPerSec,
                         color: PanelMetricColor.monitorSecondary(for: colorScheme), big: false)
                }
                Spacer(minLength: 0)
                ZStack {
                    Sparkline(values: snapshot.netDownHistory,
                              color: PanelMetricColor.monitorPrimary(for: colorScheme),
                              maxValue: networkPeak, showsZeroBaseline: true)
                    Sparkline(values: snapshot.netUpHistory,
                              color: PanelMetricColor.monitorSecondary(for: colorScheme),
                              maxValue: networkPeak, fillOpacity: 0.08)
                }
                .frame(width: 138, height: 32)
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(tileBorder(active: expanded == .network))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l10n.s.networkSection)
    }

    private func diskTile(_ disk: DiskDeviceReading) -> some View {
        let used = Int((disk.usedFraction * 100).rounded())
        let tint = disk.usedFraction >= 0.9
            ? PanelMetricColor.red(for: colorScheme)
            : PanelMetricColor.monitorPrimary(for: colorScheme)
        return Button { toggle(.disk) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 8.5))
                        .foregroundStyle(tint)
                    Text(l10n.s.diskSection)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    ExpandChevron(expanded: expanded == .disk)
                }
                Text(MetricFormat.diskBytes(disk.freeBytes))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("\(l10n.s.diskUsed) \(used)%")
                    .font(.system(size: 8.5))
                    .foregroundStyle(.secondary)
                MeterBar(level: disk.usedFraction, tint: tint)
                    .padding(.top, 2)
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 70, alignment: .topLeading)
            .background(tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(tileBorder(active: expanded == .disk))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l10n.s.diskSection)
    }

    private func powerTile(_ power: PowerReading) -> some View {
        let charge = power.chargePercent
        let watts = power.systemWatts
        let value = power.hasBattery
            ? (charge.map { "\($0)%" } ?? "–")
            : (watts.map(MetricFormat.wattsCompact) ?? "–")
        let tint = power.externalConnected
            ? PanelMetricColor.monitorPressure(.normal, for: colorScheme)
            : PanelMetricColor.orange(for: colorScheme)
        return Button { toggle(.power) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: power.externalConnected ? "bolt.fill" : "battery.75")
                        .font(.system(size: 8.5))
                        .foregroundStyle(tint)
                    Text(l10n.s.powerSection)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    ExpandChevron(expanded: expanded == .power)
                }
                Text(value)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(powerSubtitle(power))
                    .font(.system(size: 8.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if power.hasBattery, let charge {
                    MeterBar(level: Double(charge) / 100, tint: tint)
                        .padding(.top, 2)
                } else {
                    MeterBar(level: 0, tint: tint)
                        .padding(.top, 2)
                }
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 70, alignment: .topLeading)
            .background(tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(tileBorder(active: expanded == .power))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l10n.s.powerSection)
    }

    @ViewBuilder private var environmentStrip: some View {
        let chips = environmentChips
        if !chips.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 5)], spacing: 5) {
                ForEach(chips) { chip in
                    Button {
                        if let kind = chip.kind { toggle(kind) }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: chip.symbol)
                                .font(.system(size: 8.5))
                                .foregroundStyle(.secondary)
                            Text(chip.label)
                                .font(.system(size: 8.5))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 2)
                            Text(chip.value)
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(Color.primary.opacity(0.045),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(chip.kind == nil)
                    .accessibilityLabel("\(chip.label) \(chip.value)")
                }
            }
        }
    }

    private var environmentChips: [EnvironmentChip] {
        var chips: [EnvironmentChip] = []
        let unit = TemperatureUnit(rawValue: temperatureUnit) ?? .celsius
        if let temperature = snapshot.cpuTemperature {
            chips.append(EnvironmentChip(label: "CPU", symbol: "thermometer.medium",
                                         value: MetricFormat.temperature(temperature, unit: unit),
                                         kind: .cpu))
        }
        if let temperature = snapshot.gpuTemperature {
            chips.append(EnvironmentChip(label: "GPU", symbol: "thermometer.medium",
                                         value: MetricFormat.temperature(temperature, unit: unit),
                                         kind: .gpu))
        }
        if let temperature = snapshot.batteryTemperature {
            chips.append(EnvironmentChip(label: l10n.s.batteryLabel, symbol: "thermometer.medium",
                                         value: MetricFormat.temperature(temperature, unit: unit),
                                         kind: .battery))
        }
        if let fan = snapshot.fanSpeeds.first {
            let strings = FeatureStrings.fanControl(l10n.language)
            chips.append(EnvironmentChip(label: FeatureStrings.fanControl(l10n.language).title,
                                         symbol: "fanblades",
                                         value: String(format: strings.rpmFormat, Int(fan.rounded())),
                                         kind: .fan))
        }
        return chips
    }

    /// The second page, folded back into the first. The summary card above
    /// stays on screen while these cards unfold underneath it.
    private func inlineDetail(_ kind: MetricDetailKind) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: kind.symbolName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint(for: kind))
                Text(kind.title(l10n.s))
                    .font(.system(size: 10.5, weight: .semibold))
                Spacer(minLength: 4)
                Button {
                    expanded = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.primary.opacity(0.07)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(l10n.s.menuClose)
                .accessibilityLabel(l10n.s.menuClose)
            }
            .padding(.horizontal, 3)

            if kind == .cpu, !snapshot.cpuCoreUsage.isEmpty {
                CPUCoreMatrix(usage: snapshot.cpuCoreUsage)
                    .panelCard()
            }

            MetricDetailView(kind: kind, showsSummary: false)
                .id(kind)
        }
    }

    private func toggle(_ kind: MetricDetailKind) {
        expanded = expanded == kind ? nil : kind
    }

    private func tint(for kind: MetricDetailKind) -> Color {
        switch kind {
        case .gpu:
            return PanelMetricColor.monitorGPU(for: colorScheme)
        case .memory:
            return PanelMetricColor.monitorPressure(snapshot.memoryPressure, for: colorScheme)
        case .battery, .power:
            return snapshot.power?.externalConnected == true
                ? PanelMetricColor.monitorPressure(.normal, for: colorScheme)
                : PanelMetricColor.orange(for: colorScheme)
        default:
            return PanelMetricColor.monitorPrimary(for: colorScheme)
        }
    }

    private var rootDisk: DiskDeviceReading? {
        snapshot.disk?.devices.first(where: { $0.mountPath == "/" })
            ?? snapshot.disk?.devices.first(where: \.isInternal)
    }

    private func percent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "–" }
        return "\(Int((min(1, max(0, value)) * 100).rounded()))%"
    }

    private func memoryRatio(_ used: UInt64?) -> Double? {
        guard let used, let total = snapshot.memoryTotal, total > 0 else { return nil }
        return Double(used) / Double(total)
    }

    private func powerSubtitle(_ power: PowerReading) -> String {
        let watts = power.systemWatts.map(MetricFormat.wattsCompact)
        if power.isCharging {
            return joined([l10n.s.powerCharging, watts])
        }
        if power.externalConnected {
            return joined([l10n.s.powerAdapter, watts])
        }
        if power.hasBattery {
            return joined([l10n.s.powerBattery, watts])
        }
        return watts ?? l10n.s.powerSection
    }

    private func joined(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.joined(separator: " · ")
    }

    private func rate(_ arrow: String, value: Double?, color: Color, big: Bool) -> some View {
        HStack(spacing: 2) {
            Image(systemName: arrow)
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(color)
            Text(value.map { MetricFormat.networkRate($0, inBits: inBits) } ?? "–")
                .font(.system(size: big ? 12 : 9.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private var networkPeak: Double {
        MetricFormat.networkGraphCeiling(max(snapshot.netDownHistory.max() ?? 0,
                                             snapshot.netUpHistory.max() ?? 0, 1),
                                         inBits: inBits)
    }

    private var tileFill: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.055)
    }

    private func tileBorder(active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(active ? Color.accentColor.opacity(0.6)
                                 : PanelSurface.border(for: colorScheme),
                          lineWidth: active ? 1.1 : 0.7)
    }
}

private struct EnvironmentChip: Identifiable {
    var id: String { label }
    let label: String
    let symbol: String
    let value: String
    let kind: MetricDetailKind?
}

private struct ExpandChevron: View {
    let expanded: Bool

    var body: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 6.5, weight: .bold))
            .foregroundStyle(expanded ? Color.accentColor : Color.secondary.opacity(0.55))
            .rotationEffect(.degrees(expanded ? 180 : 0))
    }
}

private struct MeterBar: View {
    let level: Double
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(tint)
                    .frame(width: geometry.size.width * min(1, max(0, level)))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

private struct MetricTile: View {
    let title: String
    let symbol: String
    let value: String
    let level: Double?
    let history: [Double]
    let tint: Color
    let expanded: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 3) {
                    Image(systemName: symbol)
                        .font(.system(size: 8.5))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    ExpandChevron(expanded: expanded)
                }
                Text(value)
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                MeterBar(level: level ?? 0, tint: tint)
                    .padding(.top, 1)
                Sparkline(values: history, color: tint, maxValue: 1, showsZeroBaseline: true)
                    .frame(height: 13)
                    .opacity(history.count >= 2 ? 1 : 0)
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 88, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.075) : Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(expanded ? tint.opacity(0.65) : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}
