// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// One page for everything the monitor collects. The old panel split CPU,
/// memory, network, disk and power across four tabs; this dashboard keeps the
/// live values and graphs together, and a card opens the existing process
/// detail when more is needed.
struct MonitorDashboardSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var monitor = SystemMonitor.shared
    @Environment(\.colorScheme) private var colorScheme
    var collapsible = true
    var select: (MetricDetailKind) -> Void

    @AppStorage(DefaultsKey.monitorShowSystem) private var showSystem = true
    @AppStorage(DefaultsKey.monitorShowNetwork) private var showNetwork = true
    @AppStorage(DefaultsKey.monitorShowDisk) private var showDisk = true
    @AppStorage(DefaultsKey.monitorShowPower) private var showPower = true
    @AppStorage(DefaultsKey.networkSpeedUnit) private var networkSpeedUnit = NetworkSpeedUnit.bytes
    @AppStorage(DefaultsKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius.rawValue

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    private var snapshot: SystemSnapshot { monitor.snapshot }

    var body: some View {
        PanelSection(.system, title: l10n.s.systemSection, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 8) {
                if hasAnyCard {
                    LazyVGrid(columns: columns, spacing: 8) {
                        if showSystem, AppFeature.monitorCPU.isAvailable {
                            cpuCard
                        }
                        if showSystem, AppFeature.monitorGPU.isAvailable {
                            gpuCard
                        }
                        if showSystem, AppFeature.monitorMemory.isAvailable {
                            memoryCard
                        }
                        if showNetwork, AppFeature.monitorNetwork.isAvailable {
                            networkCard
                        }
                        if showDisk, AppFeature.monitorDisk.isAvailable, let disk = rootDisk {
                            diskCard(disk)
                        }
                        if showPower, AppFeature.monitorPower.isAvailable, let power = snapshot.power {
                            powerCard(power)
                        }
                    }
                } else {
                    Text(l10n.s.monitorUnavailable)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
                environmentStrip
            }
            .panelCard()
        }
    }

    private var hasAnyCard: Bool {
        (showSystem && (AppFeature.monitorCPU.isAvailable || AppFeature.monitorGPU.isAvailable
                        || AppFeature.monitorMemory.isAvailable))
            || (showNetwork && AppFeature.monitorNetwork.isAvailable)
            || (showDisk && AppFeature.monitorDisk.isAvailable && rootDisk != nil)
            || (showPower && AppFeature.monitorPower.isAvailable && snapshot.power != nil)
    }

    private var rootDisk: DiskDeviceReading? {
        snapshot.disk?.devices.first(where: { $0.mountPath == "/" })
            ?? snapshot.disk?.devices.first(where: \.isInternal)
    }

    // MARK: - Cards

    private var cpuCard: some View {
        card(.cpu, title: l10n.s.cpuLabel, symbol: "cpu") {
            Text(percent(snapshot.cpuUsage))
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Sparkline(values: snapshot.cpuHistory,
                      color: PanelMetricColor.monitorPrimary(for: colorScheme),
                      maxValue: 1,
                      showsZeroBaseline: true)
                .frame(height: 24)
        }
    }

    private var gpuCard: some View {
        card(.gpu, title: l10n.s.gpuLabel, symbol: "rectangle.connected.to.line.below") {
            Text(percent(snapshot.gpuUsage))
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Sparkline(values: snapshot.gpuHistory,
                      color: PanelMetricColor.monitorGPU(for: colorScheme),
                      maxValue: 1,
                      showsZeroBaseline: true)
                .frame(height: 24)
        }
    }

    private var memoryCard: some View {
        let used = MonitorMemoryMetric.current.value(in: snapshot)
        let ratio: Double? = {
            guard let used, let total = snapshot.memoryTotal, total > 0 else { return nil }
            return Double(used) / Double(total)
        }()
        return card(.memory, title: l10n.s.memorySection, symbol: "memorychip") {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(percent(ratio))
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Circle()
                    .fill(PanelMetricColor.monitorPressure(snapshot.memoryPressure, for: colorScheme))
                    .frame(width: 6, height: 6)
            }
            Text(memoryDetail(used: used))
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Sparkline(values: MonitorMemoryMetric.current.history(in: snapshot),
                      color: PanelMetricColor.monitorPressure(snapshot.memoryPressure, for: colorScheme),
                      maxValue: 1,
                      showsZeroBaseline: true)
                .frame(height: 20)
        }
    }

    private var networkCard: some View {
        let inBits = networkSpeedUnit == .bits
        let down = snapshot.netDownBytesPerSec
        let up = snapshot.netUpBytesPerSec
        return card(.network, title: l10n.s.networkSection, symbol: "network") {
            HStack(spacing: 6) {
                rate(arrow: "arrow.down", value: down, inBits: inBits,
                     color: PanelMetricColor.monitorPrimary(for: colorScheme))
                rate(arrow: "arrow.up", value: up, inBits: inBits,
                     color: PanelMetricColor.monitorSecondary(for: colorScheme))
            }
            ZStack {
                Sparkline(values: snapshot.netDownHistory,
                          color: PanelMetricColor.monitorPrimary(for: colorScheme),
                          maxValue: networkPeak(inBits: inBits),
                          showsZeroBaseline: true)
                Sparkline(values: snapshot.netUpHistory,
                          color: PanelMetricColor.monitorSecondary(for: colorScheme),
                          maxValue: networkPeak(inBits: inBits),
                          fillOpacity: 0.08)
            }
            .frame(height: 20)
        }
    }

    private func diskCard(_ disk: DiskDeviceReading) -> some View {
        card(.disk, title: l10n.s.diskSection, symbol: "internaldrive") {
            Text(MetricFormat.diskBytes(disk.freeBytes))
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(diskSubtitle(disk))
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            ZStack {
                Sparkline(values: snapshot.diskReadHistory,
                          color: PanelMetricColor.monitorPrimary(for: colorScheme),
                          maxValue: diskPeak,
                          showsZeroBaseline: true)
                Sparkline(values: snapshot.diskWriteHistory,
                          color: PanelMetricColor.monitorSecondary(for: colorScheme),
                          maxValue: diskPeak,
                          fillOpacity: 0.08)
            }
            .frame(height: 20)
        }
    }

    private func powerCard(_ power: PowerReading) -> some View {
        let watts = power.systemWatts
        let charge = power.chargePercent
        return card(.power, title: l10n.s.powerSection, symbol: "bolt.fill") {
            Text(watts.map(MetricFormat.wattsCompact) ?? charge.map { "\($0)%" } ?? "–")
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(powerDetail(power))
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if !snapshot.systemPowerHistory.isEmpty {
                Sparkline(values: snapshot.systemPowerHistory,
                          color: PanelMetricColor.monitorPrimary(for: colorScheme),
                          maxValue: MetricFormat.graphCeiling(snapshot.systemPowerHistory.max() ?? 0,
                                                              unitStep: 1000),
                          showsZeroBaseline: true)
                    .frame(height: 20)
            } else {
                Sparkline(values: snapshot.batteryHistory,
                          color: PanelMetricColor.monitorPressure(.normal, for: colorScheme),
                          maxValue: 1,
                          showsZeroBaseline: true)
                    .frame(height: 20)
            }
        }
    }

    // MARK: - Environment

    @ViewBuilder private var environmentStrip: some View {
        let chips = environmentChips
        if !chips.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], spacing: 6) {
                ForEach(chips, id: \.label) { chip in
                    HStack(spacing: 4) {
                        Image(systemName: chip.symbol)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        Text(chip.label)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 2)
                        Text(chip.value)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.045)))
                }
            }
        }
    }

    private var environmentChips: [(label: String, symbol: String, value: String)] {
        var chips: [(String, String, String)] = []
        let unit = TemperatureUnit(rawValue: temperatureUnit) ?? .celsius
        if let temperature = snapshot.cpuTemperature {
            chips.append(("CPU", "thermometer.medium", MetricFormat.temperature(temperature, unit: unit)))
        }
        if let temperature = snapshot.gpuTemperature {
            chips.append(("GPU", "thermometer.medium", MetricFormat.temperature(temperature, unit: unit)))
        }
        if let temperature = snapshot.batteryTemperature {
            chips.append((l10n.s.batteryLabel, "thermometer.medium", MetricFormat.temperature(temperature, unit: unit)))
        }
        if let fan = snapshot.fanSpeeds.first {
            chips.append((FeatureStrings.fanControl(l10n.language).title, "fanblades",
                          String(format: FeatureStrings.fanControl(l10n.language).rpmFormat, Int(fan.rounded()))))
        }
        chips.append((l10n.s.systemUptime, "clock", Self.uptimeString()))
        return chips
    }

    private static func uptimeString() -> String {
        let total = SystemInfo.wallClockUptimeSeconds() ?? Int(ProcessInfo.processInfo.systemUptime)
        return MetricFormat.uptime(total)
    }

    // MARK: - Helpers

    private func card<Content: View>(_ kind: MetricDetailKind, title: String, symbol: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        Button { select(kind) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Label(title, systemImage: symbol)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 7, weight: .bold))
                }
                .foregroundStyle(.secondary)
                content()
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 94, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func rate(arrow: String, value: Double?, inBits: Bool, color: Color) -> some View {
        HStack(spacing: 2) {
            Image(systemName: arrow)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(color)
            Text(value.map { MetricFormat.networkRate($0, inBits: inBits) } ?? "–")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
    }

    private func percent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "–" }
        return "\(Int((min(1, max(0, value)) * 100).rounded()))%"
    }

    private func memoryDetail(used: UInt64?) -> String {
        guard let used, let total = snapshot.memoryTotal else { return l10n.s.memoryPressure }
        return "\(MetricFormat.bytes(used)) / \(MetricFormat.bytes(total))"
    }

    private func diskSubtitle(_ disk: DiskDeviceReading) -> String {
        let read = disk.readBytesPerSec.map { "R \(MetricFormat.bytesPerSec($0))" }
        let write = disk.writeBytesPerSec.map { "W \(MetricFormat.bytesPerSec($0))" }
        return [read, write].compactMap { $0 }.joined(separator: "  ") + "  \(Int((disk.usedFraction * 100).rounded()))%"
    }

    private func powerDetail(_ power: PowerReading) -> String {
        if power.externalConnected, let adapter = power.adapterWatts {
            return "\(l10n.s.powerAdapter) \(MetricFormat.watts(adapter))"
        }
        if let charge = power.chargePercent {
            return "\(l10n.s.batteryLabel) \(charge)%"
        }
        return l10n.s.powerSection
    }

    private func networkPeak(inBits: Bool) -> Double {
        MetricFormat.networkGraphCeiling(max(snapshot.netDownHistory.max() ?? 0,
                                             snapshot.netUpHistory.max() ?? 0, 1),
                                         inBits: inBits)
    }

    private var diskPeak: Double {
        MetricFormat.graphCeiling(max(snapshot.diskReadHistory.max() ?? 0,
                                      snapshot.diskWriteHistory.max() ?? 0, 1),
                                  unitStep: 1024)
    }
}
