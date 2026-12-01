//
//  RAM.swift
//  Tests
//
//  Created by Serhiy Mytrovtsiy on 16/04/2022.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2022 Serhiy Mytrovtsiy. All rights reserved.
//

import XCTest
@testable import Kit
@testable import RAM

class RAM: XCTestCase {
    func testSwapMeasuredUsage() {
        XCTAssertNil(Swap(total: 0, used: 0, free: 0).measuredUsage)
        XCTAssertNil(Swap(total: .nan, used: 10, free: 0).measuredUsage)
        XCTAssertEqual(Swap(total: 3_000, used: 2_400, free: 600).measuredUsage ?? -1, 0.8, accuracy: 0.0001)
        XCTAssertEqual(Swap(total: 1_000, used: -50, free: 1_000).measuredUsage, 0)
        XCTAssertEqual(Swap(total: 1_000, used: 1_500, free: 0).measuredUsage, 1)
    }

    func testSwapSectionUpgradeInsertsBeforeLauncher() {
        let descriptors = Popup.sectionDescriptors
        XCTAssertEqual(descriptors.map(\.key), [
            "ram-overview", "ram-details", "ram-history", "ram-processes", "ram-swap", "ram-launcher"
        ])
        let defaults = descriptors.map { PopupSectionItem(key: $0.key, enabled: $0.defaultEnabled) }
        let legacySaved: [PopupSectionItem] = [
            PopupSectionItem(key: "ram-overview", enabled: true),
            PopupSectionItem(key: "ram-details", enabled: true),
            PopupSectionItem(key: "ram-processes", enabled: true),
            PopupSectionItem(key: "ram-history", enabled: false),
            PopupSectionItem(key: "ram-launcher", enabled: true)
        ]
        let normalized = PopupSectionLayout.normalize(saved: legacySaved, defaults: defaults)
        XCTAssertEqual(normalized.map(\.key), [
            "ram-overview", "ram-details", "ram-processes", "ram-history", "ram-swap", "ram-launcher"
        ])
        XCTAssertEqual(normalized.first(where: { $0.key == "ram-swap" })?.enabled, true)
    }

    func testPieChartSourceSegments() {
        XCTAssertEqual(PieChart.defaultSource(for: "RAM"), "pressure")
        XCTAssertEqual(PieChart.defaultSource(for: "CPU"), "total")
        XCTAssertEqual(PieChart.sourceOptions(for: "RAM").map(\.key), ["pressure", "total", "split", "swap"])
        XCTAssertEqual(PieChart.sourceOptions(for: "CPU").map(\.key), ["total", "split", "eCores", "pCores"])

        let sample = RAM_Usage(
            total: 100, used: 78, free: 22, active: 40, inactive: 10, wired: 20, compressed: 28, app: 30, cache: 5,
            swap: Swap(total: 10, used: 8, free: 2),
            pressure: Pressure(level: 1, value: .normal, percentage: 46),
            swapins: 0, swapouts: 0
        )
        let pressureSegments = sample.pieChartSegments(
            source: "pressure", summaryColor: .systemBlue,
            appColor: .systemCyan, wiredColor: .systemRed, compressedColor: .systemPurple
        )
        XCTAssertEqual(pressureSegments.count, 1)
        XCTAssertEqual(pressureSegments[0].value, 0.46, accuracy: 0.0001)

        let totalSegments = sample.pieChartSegments(
            source: "total", summaryColor: .systemBlue,
            appColor: .systemCyan, wiredColor: .systemRed, compressedColor: .systemPurple
        )
        XCTAssertEqual(totalSegments.count, 1)
        XCTAssertEqual(totalSegments[0].value, 0.78, accuracy: 0.0001)

        let splitSegments = sample.pieChartSegments(
            source: "split", summaryColor: .systemBlue,
            appColor: .systemCyan, wiredColor: .systemRed, compressedColor: .systemPurple
        )
        XCTAssertEqual(splitSegments.map(\.value), [0.30, 0.20, 0.28])

        let swapSegments = sample.pieChartSegments(
            source: "swap", summaryColor: .systemBlue,
            appColor: .systemCyan, wiredColor: .systemRed, compressedColor: .systemPurple
        )
        XCTAssertEqual(swapSegments.count, 1)
        XCTAssertEqual(swapSegments[0].value, 0.80, accuracy: 0.0001)
    }

    func testPressurePercentageAvailability() {
        XCTAssertNil(Pressure(level: 1, value: .normal, percentage: nil).fraction)
        XCTAssertNil(Pressure(level: 0, value: .normal, percentage: 50).measuredLevel)
        XCTAssertNil(Pressure(level: 1, value: .normal, percentage: 101).fraction)
        XCTAssertEqual(Pressure(level: 1, value: .normal, percentage: 0).fraction, 0)
        XCTAssertEqual(Pressure(level: 2, value: .warning, percentage: 73).measuredLevel, .warning)
        XCTAssertEqual(Pressure(level: 4, value: .critical, percentage: 100).fraction, 1)
    }

    func testMeasuredUsageRequiresKnownTotal() {
        var load = RAM_Usage(
            total: 0, used: 0, free: 0, active: 0, inactive: 0, wired: 0, compressed: 0, app: 0, cache: 0,
            swap: Swap(total: 0, used: 0, free: 0), pressure: Pressure(level: 0, value: .normal, percentage: nil),
            swapins: 0, swapouts: 0
        )
        XCTAssertNil(load.measuredUsage)
        load.total = 100
        load.free = 44
        XCTAssertEqual(load.measuredUsage, 0.56)
        load.free = -1
        XCTAssertEqual(load.measuredUsage, 1)
    }

    func testProcessReader_parseProcess() throws {
        var process = ProcessReader.parseProcess("3127  lldb-rpc-server  611M")
        XCTAssertEqual(process.pid, 3127)
        XCTAssertEqual(process.name, "lldb-rpc-server")
        XCTAssertEqual(process.usage, 611 * Double(1000 * 1000))
        
        process = ProcessReader.parseProcess("257   WindowServer     210M")
        XCTAssertEqual(process.pid, 257)
        XCTAssertEqual(process.name, "WindowServer")
        XCTAssertEqual(process.usage, 210 * Double(1000 * 1000))
        
        process = ProcessReader.parseProcess("7752  phpstorm         1819M")
        XCTAssertEqual(process.pid, 7752)
        XCTAssertEqual(process.name, "phpstorm")
        XCTAssertEqual(process.usage, 1819.0 / 1024 * 1000 * Double(1000 * 1000))
        
        process = ProcessReader.parseProcess("359   NotificationCent 62M")
        XCTAssertEqual(process.pid, 359)
        XCTAssertEqual(process.name, "NotificationCent")
        XCTAssertEqual(process.usage, 62 * Double(1000 * 1000))
        
        process = ProcessReader.parseProcess("623    SafariCloudHisto 1608K")
        XCTAssertEqual(process.pid, 623)
        XCTAssertEqual(process.name, "SafariCloudHisto")
        XCTAssertEqual(process.usage, (1608/1024) * Double(1000 * 1000))
        
        process = ProcessReader.parseProcess("174    WindowServer     1442M+ ")
        XCTAssertEqual(process.pid, 174)
        XCTAssertEqual(process.name, "WindowServer")
        XCTAssertEqual(process.usage, 1442 * Double(1000 * 1000))
        
        process = ProcessReader.parseProcess("329    Finder           488M+ ")
        XCTAssertEqual(process.pid, 329)
        XCTAssertEqual(process.name, "Finder")
        XCTAssertEqual(process.usage, 488 * Double(1000 * 1000))
        
        process = ProcessReader.parseProcess("7163* AutoCAD LT 2023  11G  ")
        XCTAssertEqual(process.pid, 7163)
        XCTAssertEqual(process.name, "AutoCAD LT 2023")
        XCTAssertEqual(process.usage, 11 * Double(1024 * 1000 * 1000))
    }
    
    func testKernelTask() throws {
        var process = ProcessReader.parseProcess("0      kernel_task      270M ")
        XCTAssertEqual(process.pid, 0)
        XCTAssertEqual(process.name, "kernel_task")
        XCTAssertEqual(process.usage, 270 * Double(1000 * 1000))
        
        process = ProcessReader.parseProcess("0     kernel_task      280M")
        XCTAssertEqual(process.pid, 0)
        XCTAssertEqual(process.name, "kernel_task")
        XCTAssertEqual(process.usage, 280 * Double(1000 * 1000))
    }
    
    func testSizes() throws {
        var process = ProcessReader.parseProcess("0  com.apple.Virtua 8463M")
        XCTAssertEqual(process.pid, 0)
        XCTAssertEqual(process.name, "com.apple.Virtua")
        XCTAssertEqual(process.usage, 8463.0 / 1024 * 1000 * 1000 * 1000)
        
        process = ProcessReader.parseProcess("0  Safari           658M")
        XCTAssertEqual(process.pid, 0)
        XCTAssertEqual(process.name, "Safari")
        XCTAssertEqual(process.usage, 658 * Double(1000 * 1000))
    }
}
