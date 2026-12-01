//
//  Kit.swift
//  Tests
//
//  Created by Serhiy Mytrovtsiy on 04/07/2026.
//  Using Swift 6.0.
//  Running on macOS 26.5.
//
//  Copyright © 2026 Serhiy Mytrovtsiy. All rights reserved.
//

import XCTest
@testable import Kit

class KitTests: XCTestCase {
    func testPopupSectionLayoutEncodeDecodeRoundTrip() throws {
        let items = [PopupSectionItem(key: "cpu-cpu", enabled: true), PopupSectionItem(key: "cpu-load", enabled: false)]
        let data = try PropertyListSerialization.data(fromPropertyList: PopupSectionLayout.encode(items), format: .xml, options: 0)
        let decoded = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [Any])
        XCTAssertEqual(PopupSectionLayout.decode(decoded), items)
    }

    func testPopupSectionLayoutNormalizeHandlesUnknownDuplicatesAndNewKeysBeforeLauncher() {
        let cpu = PopupSectionItem(key: "cpu-cpu", enabled: true)
        let processes = PopupSectionItem(key: "cpu-processes", enabled: true)
        let load = PopupSectionItem(key: "cpu-load", enabled: false)
        let launcher = PopupSectionItem(key: "cpu-launcher", enabled: true)
        let unknown = PopupSectionItem(key: "old-key", enabled: true)
        let disabledCPU = PopupSectionItem(key: cpu.key, enabled: false)
        let defaults = [cpu, processes, load, launcher]
        XCTAssertEqual(
            PopupSectionLayout.normalize(saved: [processes, unknown, disabledCPU, cpu, launcher], defaults: defaults),
            [processes, disabledCPU, load, launcher]
        )
        XCTAssertEqual(
            PopupSectionLayout.normalize(saved: [launcher, cpu], defaults: defaults),
            [launcher, cpu, processes, load]
        )
    }

    func testPopupSectionLayoutEnsuresAtLeastOneEnabledSection() {
        let cpu = PopupSectionItem(key: "cpu-cpu", enabled: true)
        let disabledCPU = PopupSectionItem(key: cpu.key, enabled: false)
        let load = PopupSectionItem(key: "cpu-load", enabled: false)
        let disabled = [load, disabledCPU]
        XCTAssertEqual(PopupSectionLayout.normalize(saved: disabled, defaults: [cpu, load]), [load, cpu])
        XCTAssertEqual(
            PopupSectionLayout.normalize(saved: [load], defaults: [load]),
            [PopupSectionItem(key: load.key, enabled: true)]
        )
        XCTAssertEqual(PopupSectionLayout.toggling([load, cpu], key: cpu.key, enabled: false), [load, cpu])
        let both = PopupSectionLayout.toggling([load, cpu], key: load.key, enabled: true)
        XCTAssertEqual(PopupSectionLayout.toggling(both, key: cpu.key, enabled: false), [
            PopupSectionItem(key: load.key, enabled: true), disabledCPU
        ])
    }

    func testPopupSectionLayoutMovingReordersAndGuardsBounds() {
        let items = ["cpu-cpu", "cpu-gpu", "cpu-launcher"].map { PopupSectionItem(key: $0, enabled: true) }
        XCTAssertEqual(PopupSectionLayout.moving(items, from: 0, to: 2), [items[1], items[2], items[0]])
        XCTAssertEqual(PopupSectionLayout.moving(items, from: 2, to: 0), [items[2], items[0], items[1]])
        XCTAssertEqual(PopupSectionLayout.moving(items, from: -1, to: 0), items)
        XCTAssertEqual(PopupSectionLayout.moving(items, from: 0, to: 3), items)
    }

    func testPopupSectionLayoutLegacyOverridesOnlyApplyWhenUnset() {
        let cpu = PopupSectionItem(key: "cpu-cpu", enabled: true)
        let load = PopupSectionItem(key: "cpu-load", enabled: false)
        let uptime = PopupSectionItem(key: "cpu-uptime", enabled: false)
        let defaults = [cpu, load, uptime]
        let overrides = [load.key: true, uptime.key: true]
        XCTAssertEqual(
            PopupSectionLayout.normalize(saved: nil, defaults: defaults, legacyOverrides: overrides),
            defaults.map { PopupSectionItem(key: $0.key, enabled: true) }
        )
        XCTAssertEqual(PopupSectionLayout.normalize(saved: defaults, defaults: defaults, legacyOverrides: overrides), defaults)
        XCTAssertEqual(PopupSectionLayout.normalize(saved: [], defaults: defaults, legacyOverrides: overrides), defaults)
    }

    func testGPUMemoryLimitFallbackPriority() {
        XCTAssertEqual(GPUMemoryLimit.bytes(wiredLimitMB: 2, recommendedMaxWorkingSetSize: 10, physicalMemoryBytes: 20), 2_097_152)
        XCTAssertEqual(GPUMemoryLimit.bytes(wiredLimitMB: 0, recommendedMaxWorkingSetSize: 10, physicalMemoryBytes: 20), 10)
        XCTAssertEqual(GPUMemoryLimit.bytes(wiredLimitMB: -1, recommendedMaxWorkingSetSize: 0, physicalMemoryBytes: 20), 20)
        XCTAssertEqual(GPUMemoryLimit.bytes(wiredLimitMB: 0, recommendedMaxWorkingSetSize: nil, physicalMemoryBytes: 20), 20)
        XCTAssertEqual(GPUMemoryLimit.bytes(wiredLimitMB: 0, recommendedMaxWorkingSetSize: nil, physicalMemoryBytes: -1), 0)
    }

    func testCPUProcessUsageNormalization() {
        XCTAssertEqual(CPUProcessNormalization.usage(200, coreCount: 8, normalize: true), 25)
        XCTAssertEqual(CPUProcessNormalization.usage(850, coreCount: 8, normalize: true), 100)
        XCTAssertEqual(CPUProcessNormalization.usage(-10, coreCount: 8, normalize: true), 0)
        XCTAssertEqual(CPUProcessNormalization.usage(80, coreCount: 0, normalize: true), 80)
        XCTAssertEqual(CPUProcessNormalization.usage(200, coreCount: 8, normalize: false), 200)
        XCTAssertEqual(CPUProcessNormalization.usage(-10, coreCount: 8, normalize: false), 0)
        XCTAssertEqual(CPUProcessNormalization.usage(.nan, coreCount: 8, normalize: true), 0)
        XCTAssertEqual(CPUProcessNormalization.usage(.infinity, coreCount: 8, normalize: false), 0)
        XCTAssertEqual(CPUProcessNormalization.usage(-.infinity, coreCount: 8, normalize: true), 0)
    }

    func testSummaryPaletteHexKeys() {
        XCTAssertEqual(SColor.summaryBlue.key, "custom:#007AFFFF")
        XCTAssertEqual(SColor.summaryPink.key, "custom:#F8509EFF")
        XCTAssertEqual(SColor.summaryCyan.key, "custom:#00E5FFFF")
        XCTAssertEqual(SColor.summaryRed.key, "custom:#FF3B30FF")
        XCTAssertEqual(SColor.summaryPurple.key, "custom:#6C4DF6FF")
        XCTAssertEqual(SColor.summaryGray.key, "custom:#636366FF")
    }

    func testGPUFrequencyTableDecodesHzAndKeepsIdleAndRepeatedStates() {
        var data = Data()
        for word: UInt32 in [0, 100, 338_000_000, 600, 1_184_000_000, 800, 1_184_000_000, 900] {
            var littleEndian = word.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        XCTAssertEqual(SystemKit.decodeGPUFrequencies(data), [0, 338, 1184, 1184])
        XCTAssertTrue(SystemKit.decodeGPUFrequencies(data.dropLast()).isEmpty)
        XCTAssertTrue(SystemKit.decodeGPUFrequencies(Data(repeating: 0, count: 8)).isEmpty)
    }

    func testGPUProcessSamplingAggregatesClientsAndRebaselinesAfterPause() {
        var usage = GPUProcessSampling.Usage()
        func client(_ time: UInt64, queues: Int = 1) -> GPUProcessSampling.Client {
            GPUProcessSampling.Client(pid: 42, name: "Renderer", gpuTime: time, queues: queues)
        }

        XCTAssertNil(usage.sample([1: client(10), 2: client(20), 3: client(80)], at: 1_000_000_000, interval: 1))
        let result = usage.sample([1: client(100_000_010), 2: client(50_000_020), 3: client(5)],
                                  at: 2_000_000_000, interval: 1)
        XCTAssertEqual(result?.count, 1)
        XCTAssertEqual(result?.first?.pid, 42)
        XCTAssertEqual(result?.first?.usage ?? -1, 15, accuracy: 0.001)
        XCTAssertNil(usage.sample([1: client(200_000_010)], at: 8_000_000_000, interval: 1))
    }

    func testStackedHistoryKeepsSeriesPairedAcrossGapsAndResize() {
        let history = LineChartData(capacity: 5)
        let start = Date(timeIntervalSince1970: 100)
        for index in 0..<3 {
            history.append(DoubleValue(0.5, at: start.addingTimeInterval(Double(index)), lowerValue: Double(index) / 10))
        }
        history.append(DoubleValue(0.8, at: start.addingTimeInterval(5), lowerValue: 0.3))
        history.resize(4)
        let points = history.snapshot()
        XCTAssertEqual(points[0]?.lowerValue, 0.2)
        XCTAssertNil(points[1])
        XCTAssertNil(points[2])
        XCTAssertEqual(points[3]?.value, 0.8)
        XCTAssertEqual(points[3]?.lowerValue, 0.3)
    }

    func testIsNewestVersion_release() throws {
        XCTAssertFalse(isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v2.11.0"))
        XCTAssertTrue(isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v2.11.1"))
        XCTAssertFalse(isNewestVersion(currentVersion: "v2.11.1", latestVersion: "v2.11.0"))
        XCTAssertTrue(isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v2.12.0"))
        XCTAssertFalse(isNewestVersion(currentVersion: "v2.12.0", latestVersion: "v2.11.5"))
        XCTAssertTrue(isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v3.0.0"))
        XCTAssertFalse(isNewestVersion(currentVersion: "v3.0.0", latestVersion: "v2.99.99"))
    }
    
    func testIsNewestVersion_beta() throws {
        XCTAssertFalse(isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.11.0-beta1"))
        XCTAssertFalse(isNewestVersion(currentVersion: "v2.11.0-beta2", latestVersion: "v2.11.0-beta1"))
        XCTAssertTrue(isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.11.0-beta2"))
        XCTAssertTrue(isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.11.0"))
        XCTAssertFalse(isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.10.9"))
        XCTAssertFalse(isNewestVersion(currentVersion: "v2.11.0", latestVersion: "v2.11.1-beta1"))
        XCTAssertTrue(isNewestVersion(currentVersion: "v2.11.0-beta1", latestVersion: "v2.11.1-beta1"))
    }
    
    func testIsNewestVersion_malformed() throws {
        XCTAssertFalse(isNewestVersion(currentVersion: "v3", latestVersion: "v3.0.0"))
        XCTAssertTrue(isNewestVersion(currentVersion: "v3", latestVersion: "v3.0.1"))
        XCTAssertFalse(isNewestVersion(currentVersion: "v3.0", latestVersion: "v3.0.0"))
        XCTAssertFalse(isNewestVersion(currentVersion: "", latestVersion: ""))
    }
    
    func testUnitsGetReadableSpeed_byte() throws {
        XCTAssertEqual(Units(bytes: 0).getReadableSpeed(base: .byte), "0 KB/s")
        XCTAssertEqual(Units(bytes: 999).getReadableSpeed(base: .byte), "0 KB/s")
        XCTAssertEqual(Units(bytes: 1_000).getReadableSpeed(base: .byte), "1 KB/s")
        XCTAssertEqual(Units(bytes: 500_000).getReadableSpeed(base: .byte), "500 KB/s")
        XCTAssertEqual(Units(bytes: 2_500_000).getReadableSpeed(base: .byte), "2.5 MB/s")
        XCTAssertEqual(Units(bytes: 150_000_000).getReadableSpeed(base: .byte), "150 MB/s")
        XCTAssertEqual(Units(bytes: 2_000_000_000).getReadableSpeed(base: .byte), "2.0 GB/s")
        XCTAssertEqual(Units(bytes: 2_000_000_000_000).getReadableSpeed(base: .byte), "2.0 TB/s")
        XCTAssertEqual(Units(bytes: -5).getReadableSpeed(base: .byte), "0 KB/s")
    }
    
    func testUnitsGetReadableSpeed_bit() throws {
        XCTAssertEqual(Units(bytes: 100).getReadableSpeed(base: .bit), "0 Kb/s")
        XCTAssertEqual(Units(bytes: 50_000).getReadableSpeed(base: .bit), "400 Kb/s")
        XCTAssertEqual(Units(bytes: 500_000).getReadableSpeed(base: .bit), "4.0 Mb/s")
        XCTAssertEqual(Units(bytes: 200_000_000).getReadableSpeed(base: .bit), "1.6 Gb/s")
        XCTAssertEqual(Units(bytes: 200_000_000_000).getReadableSpeed(base: .bit), "1.6 Tb/s")
    }
    
    func testUnitsGetReadableSpeed_fixedUnit() throws {
        XCTAssertEqual(Units(bytes: 500_000).getReadableSpeed(base: .byte, unit: "KB"), "500.00 KB/s")
        XCTAssertEqual(Units(bytes: 500_000).getReadableSpeed(base: .byte, unit: "MB"), "0.50 MB/s")
        XCTAssertEqual(Units(bytes: 500_000).getReadableSpeed(base: .bit, unit: "MB"), "4.00 Mb/s")
        XCTAssertEqual(Units(bytes: 1_250_000_000).getReadableSpeed(base: .byte, unit: "GB"), "1.25 GB/s")
        XCTAssertEqual(Units(bytes: 1_250_000_000_000).getReadableSpeed(base: .byte, unit: "TB"), "1.25 TB/s")
    }
    
    func testUnitsGetReadableSpeed_fixedUnitZero() throws {
        for unit in ["KB", "MB", "GB", "TB"] {
            for base in [DataSizeBase.byte, .bit] {
                XCTAssertEqual(Units(bytes: 0).getReadableSpeed(base: base, unit: unit, omitUnits: true), "0.00")
                XCTAssertEqual(Units(bytes: 1).getReadableSpeed(base: base, unit: unit, omitUnits: true), base == .bit && unit == "KB" ? "0.01" : "0.00")
            }
        }
    }
    
    func testUnitsGetReadableSpeed_fixedUnitPrecision() throws {
        XCTAssertEqual(Units(bytes: 4_900).getReadableSpeed(unit: "MB"), "0.00 MB/s")
        XCTAssertEqual(Units(bytes: 5_100).getReadableSpeed(unit: "MB"), "0.01 MB/s")
        XCTAssertEqual(Units(bytes: 10_000).getReadableSpeed(unit: "MB"), "0.01 MB/s")
        XCTAssertEqual(Units(bytes: 350_000).getReadableSpeed(unit: "MB"), "0.35 MB/s")
        XCTAssertEqual(Units(bytes: 1_260_000).getReadableSpeed(unit: "MB"), "1.26 MB/s")
        XCTAssertEqual(Units(bytes: 9_999_000).getReadableSpeed(unit: "MB"), "10.00 MB/s")
        XCTAssertEqual(Units(bytes: 12_340_000).getReadableSpeed(unit: "MB"), "12.34 MB/s")
        XCTAssertEqual(Units(bytes: 99_999_000).getReadableSpeed(unit: "MB"), "100.00 MB/s")
        XCTAssertEqual(Units(bytes: 123_450_000).getReadableSpeed(unit: "MB"), "123.45 MB/s")
        XCTAssertEqual(Units(bytes: 1_000_000_000).getReadableSpeed(unit: "KB"), "1000000.00 KB/s")
    }
}
