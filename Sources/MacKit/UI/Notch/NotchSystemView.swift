// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The island's System page as one surface: a live rail on the left lists
/// every reading at once, and the pane on the right shows the selected
/// reading's detail. Choosing another reading swaps the pane in place, so a
/// check never leaves the overview for a second page.
struct NotchSystemView: View {
    let size: CGSize
    @ObservedObject private var monitor = SystemMonitor.shared
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.networkSpeedUnit) private var networkSpeedUnit = NetworkSpeedUnit.bytes
    @AppStorage(DefaultsKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selection: MetricDetailKind = .cpu

    private var snapshot: SystemSnapshot { monitor.snapshot }
    private var inBits: Bool { networkSpeedUnit == .bits }

    var body: some View {
        let inset = NotchLayout.systemHoverInset(width: size.width)
        let list = metrics
        let active = list.contains(selection) ? selection : (list.first ?? .cpu)
        Group {
            if list.isEmpty {
                NotchEmptyView(symbol: "gauge.with.dots.needle.50percent",
                               message: l10n.s.monitorUnavailable)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    rail(list, active: active)
                        .frame(width: railWidth)
                    pane(active)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .padding(inset)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onAppear { syncSelection() }
        .onChange(of: metrics) { _, _ in syncSelection() }
    }

    private var railWidth: CGFloat {
        min(226, max(196, size.width * 0.36))
    }

    private func syncSelection() {
        let list = metrics
        if !list.contains(selection), let first = list.first {
            selection = first
        }
    }

    private var metrics: [MetricDetailKind] {
        var list: [MetricDetailKind] = []
        if AppFeature.monitorCPU.isAvailable { list.append(.cpu) }
        if AppFeature.monitorGPU.isAvailable { list.append(.gpu) }
        if AppFeature.monitorMemory.isAvailable { list.append(.memory) }
        if AppFeature.monitorNetwork.isAvailable { list.append(.network) }
        if AppFeature.monitorDisk.isAvailable, snapshot.disk != nil { list.append(.disk) }
        if AppFeature.monitorPower.isAvailable {
            if PowerSampler.hasInternalBattery { list.append(.battery) }
            if snapshot.power != nil { list.append(.power) }
        }
        if AppFeature.fanControl.isAvailable, !snapshot.fanSpeeds.isEmpty { list.append(.fan) }
        if AppFeature.connectedDevices.isAvailable { list.append(.connectedDevices) }
        return list
    }

    private func rail(_ list: [MetricDetailKind], active: MetricDetailKind) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 2) {
                ForEach(list, id: \.rawValue) { kind in
                    railRow(kind, active: active)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func railRow(_ kind: MetricDetailKind, active: MetricDetailKind) -> some View {
        let isActive = kind == active
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { selection = kind } label: {
            HStack(spacing: 6) {
                Image(systemName: kind.symbolName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(tint(for: kind))
                    .frame(width: 15)
                VStack(alignment: .leading, spacing: 0) {
                    Text(kind.title(l10n.s))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    let detail = railDetail(kind)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 7.5))
                            .foregroundStyle(.white.opacity(0.48))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 2)
                Text(railValue(kind))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Image(systemName: "chevron.right")
                    .font(.system(size: 6.5, weight: .bold))
                    .foregroundStyle(.white.opacity(isActive ? 0.75 : 0.22))
            }
            .padding(.horizontal, 7)
            .frame(height: 26)
            .background(.white.opacity(isActive ? 0.13 : 0.045), in: shape)
            .overlay(alignment: .leading) {
                if isActive {
                    Capsule()
                        .fill(tint(for: kind))
                        .frame(width: 2.5, height: 14)
                        .padding(.leading, 2)
                }
            }
            .overlay {
                shape.strokeBorder(.white.opacity(isActive ? 0.26 : 0.04), lineWidth: 0.7)
            }
            .contentShape(shape)
        }
        .buttonStyle(NotchButtonStyle(cornerRadius: 9, lifts: false))
        .accessibilityLabel(kind.title(l10n.s))
        .accessibilityValue(railValue(kind))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func railValue(_ kind: MetricDetailKind) -> String {
        switch kind {
        case .cpu:
            return percent(snapshot.cpuUsage)
        case .gpu:
            return percent(snapshot.gpuUsage)
        case .memory:
            return percent(memoryRatio)
        case .network:
            let down = snapshot.netDownBytesPerSec.map {
                "↓" + MetricFormat.networkRateCompact($0, inBits: inBits)
            } ?? "↓–"
            let up = snapshot.netUpBytesPerSec.map {
                "↑" + MetricFormat.networkRateCompact($0, inBits: inBits)
            } ?? "↑–"
            return "\(down) \(up)"
        case .disk:
            return rootDisk.map { MetricFormat.diskBytes($0.freeBytes) } ?? "–"
        case .battery:
            return snapshot.power?.chargePercent.map { "\($0)%" } ?? "–"
        case .power:
            return snapshot.power?.systemWatts.map(MetricFormat.wattsCompact) ?? "–"
        case .fan:
            return snapshot.fanSpeeds.first.map { "\(Int($0.rounded()))" } ?? "–"
        case .connectedDevices:
            return "\(snapshot.connectedDevices.count)"
        }
    }

    private func railDetail(_ kind: MetricDetailKind) -> String {
        switch kind {
        case .cpu:
            return temperature(snapshot.cpuTemperature) ?? ""
        case .gpu:
            return temperature(snapshot.gpuTemperature) ?? ""
        case .memory:
            guard let used = MonitorMemoryMetric.current.value(in: snapshot),
                  let total = snapshot.memoryTotal else { return l10n.s.memoryPressure }
            return "\(MetricFormat.bytes(used)) / \(MetricFormat.bytes(total))"
        case .network:
            let total = (snapshot.netTotalDown ?? 0) + (snapshot.netTotalUp ?? 0)
            return "\(l10n.s.networkThisSession) \(MetricFormat.bytes(total))"
        case .disk:
            guard let disk = rootDisk else { return l10n.s.diskSection }
            return "\(l10n.s.diskUsed) \(Int((disk.usedFraction * 100).rounded()))%"
        case .battery:
            return batteryState(snapshot.power)
        case .power:
            return powerState(snapshot.power)
        case .fan:
            return "RPM"
        case .connectedDevices:
            return FeatureStrings.connectedDevices(l10n.language).title
        }
    }

    private func pane(_ kind: MetricDetailKind) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: kind.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint(for: kind))
                Text(kind.title(l10n.s))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(heroValue(kind))
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let sub = heroSub(kind) {
                    Text(sub)
                        .font(.system(size: 8.5))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
            }
            if hasGraph(kind) {
                graph(kind)
                    .frame(height: 20)
            }
            Divider().overlay(.white.opacity(0.12))
            ScrollView(.vertical, showsIndicators: false) {
                MetricDetailView(kind: kind, showsSummary: false, processLimit: 3)
                    .id(kind)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(NotchControlSurface(cornerRadius: 16, interactive: false))
    }

    @ViewBuilder private func graph(_ kind: MetricDetailKind) -> some View {
        switch kind {
        case .cpu:
            Sparkline(values: snapshot.cpuHistory,
                      color: PanelMetricColor.monitorPrimary(for: colorScheme),
                      maxValue: 1, showsZeroBaseline: true)
        case .gpu:
            Sparkline(values: snapshot.gpuHistory,
                      color: PanelMetricColor.monitorGPU(for: colorScheme),
                      maxValue: 1, showsZeroBaseline: true)
        case .memory:
            Sparkline(values: MonitorMemoryMetric.current.history(in: snapshot),
                      color: PanelMetricColor.monitorPressure(snapshot.memoryPressure, for: colorScheme),
                      maxValue: 1, showsZeroBaseline: true)
        case .network:
            ZStack {
                Sparkline(values: snapshot.netDownHistory,
                          color: PanelMetricColor.monitorPrimary(for: colorScheme),
                          maxValue: networkPeak, showsZeroBaseline: true)
                Sparkline(values: snapshot.netUpHistory,
                          color: PanelMetricColor.monitorSecondary(for: colorScheme),
                          maxValue: networkPeak, fillOpacity: 0.08)
            }
        case .disk:
            ZStack {
                Sparkline(values: snapshot.diskReadHistory,
                          color: PanelMetricColor.monitorPrimary(for: colorScheme),
                          maxValue: diskPeak, showsZeroBaseline: true)
                Sparkline(values: snapshot.diskWriteHistory,
                          color: PanelMetricColor.monitorSecondary(for: colorScheme),
                          maxValue: diskPeak, fillOpacity: 0.08)
            }
        case .power:
            Sparkline(values: snapshot.systemPowerHistory,
                      color: PanelMetricColor.monitorPrimary(for: colorScheme),
                      maxValue: MetricFormat.graphCeiling(snapshot.systemPowerHistory.max() ?? 1,
                                                          unitStep: 1000),
                      showsZeroBaseline: true)
        case .battery:
            Sparkline(values: snapshot.batteryHistory,
                      color: PanelMetricColor.monitorPressure(.normal, for: colorScheme),
                      maxValue: 1, showsZeroBaseline: true)
        case .fan, .connectedDevices:
            EmptyView()
        }
    }

    private func hasGraph(_ kind: MetricDetailKind) -> Bool {
        switch kind {
        case .cpu, .gpu, .memory, .network, .disk, .power, .battery: return true
        case .fan, .connectedDevices: return false
        }
    }

    private func heroValue(_ kind: MetricDetailKind) -> String {
        switch kind {
        case .cpu:
            return percent(snapshot.cpuUsage)
        case .gpu:
            return percent(snapshot.gpuUsage)
        case .memory:
            return percent(memoryRatio)
        case .network:
            return snapshot.netDownBytesPerSec.map { MetricFormat.networkRate($0, inBits: inBits) } ?? "–"
        case .disk:
            return rootDisk.map { MetricFormat.diskBytes($0.freeBytes) } ?? "–"
        case .battery:
            return snapshot.power?.chargePercent.map { "\($0)%" } ?? "–"
        case .power:
            return snapshot.power?.systemWatts.map(MetricFormat.wattsCompact) ?? "–"
        case .fan:
            let strings = FeatureStrings.fanControl(l10n.language)
            return snapshot.fanSpeeds.first.map {
                String(format: strings.rpmFormat, Int($0.rounded()))
            } ?? "–"
        case .connectedDevices:
            return "\(snapshot.connectedDevices.count)"
        }
    }

    private func heroSub(_ kind: MetricDetailKind) -> String? {
        switch kind {
        case .cpu:
            return temperature(snapshot.cpuTemperature)
        case .gpu:
            return temperature(snapshot.gpuTemperature)
        case .memory:
            guard let used = MonitorMemoryMetric.current.value(in: snapshot),
                  let total = snapshot.memoryTotal else { return nil }
            return "\(MetricFormat.bytes(used)) / \(MetricFormat.bytes(total))"
        case .network:
            return snapshot.netUpBytesPerSec.map {
                "↑ " + MetricFormat.networkRate($0, inBits: inBits)
            }
        case .disk:
            guard let disk = rootDisk else { return nil }
            return "\(l10n.s.diskUsed) \(Int((disk.usedFraction * 100).rounded()))%"
        case .battery:
            return snapshot.power?.healthPercent.map {
                "\(l10n.s.powerHealth) \(Int($0.rounded()))%"
            }
        case .power:
            return settingsPowerState(snapshot.power)
        case .fan:
            return FeatureStrings.fanControl(l10n.language).title
        case .connectedDevices:
            return nil
        }
    }

    private var memoryRatio: Double? {
        guard let used = MonitorMemoryMetric.current.value(in: snapshot),
              let total = snapshot.memoryTotal, total > 0 else { return nil }
        return Double(used) / Double(total)
    }

    private var rootDisk: DiskDeviceReading? {
        snapshot.disk?.devices.first(where: { $0.mountPath == "/" })
            ?? snapshot.disk?.devices.first(where: \.isInternal)
    }

    private func percent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "–" }
        return MetricFormat.percent(min(1, max(0, value)))
    }

    private func temperature(_ value: Double?) -> String? {
        guard let value else { return nil }
        let unit = TemperatureUnit(rawValue: temperatureUnit) ?? .celsius
        return MetricFormat.temperature(value, unit: unit)
    }

    private func batteryState(_ power: PowerReading?) -> String {
        guard let power, power.hasBattery else { return l10n.s.batteryLabel }
        if power.isCharging { return l10n.s.powerCharging }
        if power.externalConnected { return l10n.s.powerAdapter }
        return l10n.s.powerBattery
    }

    private func powerState(_ power: PowerReading?) -> String {
        guard let power else { return l10n.s.powerSection }
        return power.adapterWatts.map {
            "\(l10n.s.powerAdapter) \(MetricFormat.wattsCompact($0))"
        } ?? settingsPowerState(power) ?? l10n.s.powerSection
    }

    private func settingsPowerState(_ power: PowerReading?) -> String? {
        guard let power else { return nil }
        if power.isCharging { return l10n.s.powerCharging }
        if power.externalConnected { return l10n.s.powerAdapter }
        if power.hasBattery { return l10n.s.powerBattery }
        return nil
    }

    private var networkPeak: Double {
        MetricFormat.networkGraphCeiling(max(snapshot.netDownHistory.max() ?? 0,
                                             snapshot.netUpHistory.max() ?? 0, 1),
                                         inBits: inBits)
    }

    private var diskPeak: Double {
        MetricFormat.graphCeiling(max(snapshot.diskReadHistory.max() ?? 0,
                                      snapshot.diskWriteHistory.max() ?? 0, 1),
                                  unitStep: 1024)
    }

    private func tint(for kind: MetricDetailKind) -> Color {
        switch kind {
        case .cpu, .network, .disk, .power:
            return PanelMetricColor.monitorPrimary(for: colorScheme)
        case .gpu:
            return PanelMetricColor.monitorGPU(for: colorScheme)
        case .memory:
            return PanelMetricColor.monitorPressure(snapshot.memoryPressure, for: colorScheme)
        case .battery:
            return PanelMetricColor.monitorPressure(.normal, for: colorScheme)
        case .fan, .connectedDevices:
            return .white.opacity(0.8)
        }
    }
}
