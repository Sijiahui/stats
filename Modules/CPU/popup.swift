//
//  popup.swift
//  CPU
//
//  Created by Serhiy Mytrovtsiy on 15/04/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

internal class Popup: PopupWrapper {

    enum SectionKey: String, CaseIterable {
        case cpu = "cpu-cpu"
        case cores = "cpu-cores"
        case processes = "cpu-processes"
        case gpu = "cpu-gpu"
        case load = "cpu-load"
        case uptime = "cpu-uptime"
        case launcher = "cpu-launcher"
    }

    enum ProcessSetting {
        case cpuCount, cpuFormat, gpuCount
    }

    private static var sectionDescriptors: [PopupSectionDescriptor] {
        let blue = SColor.summaryBlue.additional as? NSColor ?? .systemBlue
        let pink = SColor.summaryPink.additional as? NSColor ?? .systemPink
        let averageTitle = Bundle.main.localizedString(forKey: "Average load module", value: localizedString("Average load"), table: nil)
        let uptimeTitle = Bundle.main.localizedString(forKey: "Uptime module", value: localizedString("Uptime"), table: nil)
        return [
            PopupSectionDescriptor(key: SectionKey.cpu.rawValue, title: localizedString("CPU")) {
                PopupSectionPreview.chart(color: blue, stackedWith: pink, legend: PopupSectionPreview.legend([
                    ("\(localizedString("User")) 12%", blue), ("\(localizedString("System")) 4%", pink)
                ]))
            },
            PopupSectionDescriptor(key: SectionKey.cores.rawValue, title: localizedString("CPU cores")) {
                PopupSectionPreview.rings([
                    (0.45, pink, ""), (0.20, pink, ""), (0.32, pink, ""), (0.12, pink, ""),
                    (0.61, blue, ""), (0.33, blue, ""), (0.42, blue, ""), (0.20, blue, "")
                ], size: 17)
            },
            PopupSectionDescriptor(key: SectionKey.processes.rawValue, title: localizedString("Top processes")) {
                PopupSectionPreview.processes(["12.3%", "4.1%"])
            },
            PopupSectionDescriptor(key: SectionKey.gpu.rawValue, title: localizedString("GPU")) {
                PopupSectionPreview.rings([(0.32, blue, "32%"), (0.16, blue, "16%"), (0.48, blue, "48°"), (0.61, blue, "1.2")], size: 32)
            },
            PopupSectionDescriptor(key: SectionKey.load.rawValue, title: averageTitle, defaultEnabled: false) {
                PopupSectionPreview.value("2.14 1.85 1.62")
            },
            PopupSectionDescriptor(key: SectionKey.uptime.rawValue, title: uptimeTitle, defaultEnabled: false) {
                PopupSectionPreview.value(Bundle.main.localizedString(forKey: "Popup uptime example", value: "1 day 4 hours", table: nil))
            },
            PopupSectionDescriptor(key: SectionKey.launcher.rawValue, title: localizedString("Launcher")) {
                PopupSectionPreview.launcher()
            }
        ]
    }

    private var sections: [PopupSectionItem] = []
    var onSectionsChanged: (_ enabledLoad: Bool) -> Void = { _ in }
    var onProcessSettingsChanged: (ProcessSetting) -> Void = { _ in }

    private var sectionTitleColorState: SColor = .summaryBlue
    private var sectionTitleColor: NSColor { self.sectionTitleColorState.additional as? NSColor ?? .systemBlue }

    func isSectionEnabled(_ key: SectionKey) -> Bool {
        self.sections.contains { $0.key == key.rawValue && $0.enabled }
    }

    private func updateSections(_ items: [PopupSectionItem]) {
        let previouslyEnabledLoad = self.isSectionEnabled(.load)
        self.sections = items
        if !self.isSectionEnabled(.gpu) { self.clearGPUCache() }
        self.reloadContent()
        self.onSectionsChanged(!previouslyEnabledLoad && self.isSectionEnabled(.load))
    }

    private var gpuColorState: SColor = .summaryBlue
    private var gpuColor: NSColor { self.gpuColorState.additional as? NSColor ?? .systemBlue }

    override var showsStandardHeader: Bool { false }
    private var cpuTemperature: NSTextField?
    private let gpuCache = PopupCache<CPU_GPUInfo>()
    private let gpuProcessesCache = PopupCache<[TopProcess]>()
    private var gpuHeading: NSTextField?
    private var gpuGauges: [PieChartView] = []
    private var gpuProcesses: ProcessesView?
    private var gpuCard: PopupCardView?
    private let gpuLabels = ["GPU", "Memory", "Temp.", "GHZ"]
    private let chartHistory = LineChartData(capacity: 180)
    private var uptimeField: NSTextField?
    private var averageField: NSTextField?

    private var systemField: NSTextField? = nil
    private var userField: NSTextField? = nil
    private var systemColorView: NSView? = nil
    private var userColorView: NSView? = nil
    
    private var chartPrefSection: PreferencesSection? = nil
    private var sliderView: NSView? = nil
    
    private var lineChart: LineChartView? = nil
    private var coreRows: NSStackView? = nil
    private var coreGroups: [(type: coreType, indices: [Int], swatch: ColorBlock, summary: NSTextField, rings: [PieChartView])] = []
    private var coreCount: Int? = nil
    private let coreTopology = SystemKit.shared.device.info.cpu?.cores ?? []
    
    private let processCache = PopupCache<[TopProcess]>()
    private let loadCache = PopupCache<CPU_Load>()
    private let temperatureCache = PopupCache<Double?>()
    private let averageCache = PopupCache<CPU_AverageLoad>()
    
    private var processes: ProcessesView? = nil
    private var lineChartHistory: Int = 180
    private var lineChartScale: Scale = .none
    private var lineChartFixedScale: Double = 1
    
    private var systemColorState: SColor = .summaryPink
    private var systemColor: NSColor { self.systemColorState.additional as? NSColor ?? NSColor.systemRed }
    private var userColorState: SColor = .summaryBlue
    private var userColor: NSColor { self.userColorState.additional as? NSColor ?? NSColor.systemBlue }
    private var idleColorState: SColor = .lightGray
    private var idleColor: NSColor { self.idleColorState.additional as? NSColor ?? NSColor.lightGray }
    private var chartColorState: SColor = .summaryBlue
    private var chartColor: NSColor { self.chartColorState.additional as? NSColor ?? NSColor.systemBlue }
    private var eCoresColorState: SColor = .summaryPink
    private var eCoresColor: NSColor { self.eCoresColorState.additional as? NSColor ?? NSColor.systemTeal }
    private var pCoresColorState: SColor = .summaryBlue
    private var pCoresColor: NSColor { self.pCoresColorState.additional as? NSColor ?? NSColor.systemBlue }
    private var sCoresColorState: SColor = .orange
    private var sCoresColor: NSColor { self.sCoresColorState.additional as? NSColor ?? NSColor.systemOrange }
    
    
    private var numberOfProcesses: Int {
        Store.shared.int(key: "\(self.title)_processes", defaultValue: 5)
    }
    private var numberOfGPUProcesses: Int {
        Store.shared.int(key: "\(self.title)_gpuProcesses", defaultValue: 3)
    }
    private var normalizeProcessUsage: Bool {
        Store.shared.bool(key: "\(self.title)_normalizeProcessUsage", defaultValue: true)
    }
    private var uptimeValue: String {
        let form = DateComponentsFormatter()
        form.maximumUnitCount = 2
        form.unitsStyle = .full
        form.allowedUnits = [.day, .hour, .minute]
        var value = localizedString("Unknown")
        if let bootDate = SystemKit.shared.device.bootDate {
            if let duration = form.string(from: bootDate, to: Date()) {
                value = duration
            }
        }
        return value
    }
    
    public init(_ module: ModuleType) {
        super.init(module, frame: NSRect(x: 0, y: 0, width: 284, height: 0))
        
        self.spacing = 7
        self.orientation = .vertical

        self.sections = PopupSectionLayout.load(moduleKey: self.title, defaults: Self.sectionDescriptors)
        self.sectionTitleColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_sectionTitleColor", defaultValue: self.sectionTitleColorState.key))
        self.gpuColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_gpuColor", defaultValue: self.gpuColorState.key))
        
        self.systemColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_systemColor", defaultValue: self.systemColorState.key), defaultValue: self.systemColorState)
        self.userColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_userColor", defaultValue: self.userColorState.key), defaultValue: self.userColorState)
        self.idleColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_idleColor", defaultValue: self.idleColorState.key))
        self.chartColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_chartColor", defaultValue: self.chartColorState.key))
        self.eCoresColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_eCoresColor", defaultValue: self.eCoresColorState.key), defaultValue: self.eCoresColorState)
        self.pCoresColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_pCoresColor", defaultValue: self.pCoresColorState.key), defaultValue: self.pCoresColorState)
        self.sCoresColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_sCoresColor", defaultValue: self.sCoresColorState.key))
        self.lineChartHistory = Store.shared.int(key: "\(self.title)_lineChartHistory", defaultValue: self.lineChartHistory)
        self.chartHistory.resize(self.lineChartHistory)
        self.lineChartScale = Scale.fromString(Store.shared.string(key: "\(self.title)_lineChartScale", defaultValue: self.lineChartScale.key))
        self.lineChartFixedScale = Double(Store.shared.int(key: "\(self.title)_lineChartFixedScale", defaultValue: 100)) / 100
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func loadContent() {
        for item in self.sections where item.enabled {
            guard let key = SectionKey(rawValue: item.key) else { continue }
            let card: NSView
            switch key {
            case .cpu: card = self.initChart()
            case .cores: card = self.initCores()
            case .processes: card = self.initProcesses()
            case .gpu: card = self.initGPU()
            case .load: card = self.initAverage()
            case .uptime: card = self.initUptime()
            case .launcher: card = PopupLauncherBar(module: .CPU)
            }
            self.addSection(card)
        }
        self.resizeToFitContent()
    }
    
    public override func unloadContent() {
        self.cpuTemperature = nil
        self.gpuHeading = nil
        self.gpuGauges = []
        self.gpuProcesses = nil
        self.gpuCard = nil
        self.uptimeField = nil
        self.averageField = nil
        self.systemField = nil
        self.userField = nil
        self.systemColorView = nil
        self.userColorView = nil
        self.lineChart = nil
        self.coreRows = nil
        self.coreGroups = []
        self.coreCount = nil
        self.processes = nil
    }
    
    public override func appear() {
        self.uptimeField?.stringValue = self.uptimeValue
        self.replay(self.loadCache, render: self.renderLoad)
        self.replay(self.temperatureCache, render: self.renderTemperature)
        self.replay(self.averageCache, render: self.renderAverage)
        self.replay(self.processCache, render: self.renderProcesses)
        self.replay(self.gpuCache, render: self.renderGPUStats)
        self.replay(self.gpuProcessesCache, render: self.renderGPUProcesses)
    }
    
    public override func disappear() {
        self.processes?.setLock(false)
        self.gpuProcesses?.setLock(false)
        self.clearGPUCache()
    }

    private func clearGPUCache() {
        self.gpuCache.value = nil
        self.gpuProcessesCache.value = nil
    }
    
    public override func updateLayer() {
        self.lineChart?.display()
    }
    
    // MARK: - Views
    
    private func initChart() -> NSView {
        let temperature = ValueField("—")
        temperature.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        self.cpuTemperature = temperature
        let card = PopupCardView(localizedString("CPU"), detail: temperature, titleColor: self.sectionTitleColor)

        let inset = Constants.Popup.margins
        let chart = LineChartView(
            color: self.chartColor, scale: self.lineChartScale, fixedScale: self.lineChartFixedScale,
            history: self.chartHistory, stackedColors: (lower: self.userColor, upper: self.systemColor),
            drawStackedOutline: false
        )
        card.addRow(chart)
        chart.heightAnchor.constraint(equalToConstant: 80).isActive = true
        self.lineChart = chart
        self.updateIdleChartColor()

        let legend = NSStackView()
        legend.orientation = .horizontal
        legend.distribution = .fillEqually
        legend.spacing = inset
        let (user, userDot, userValue) = self.makeLegendItem(localizedString("User"), color: self.userColor)
        self.userColorView = userDot
        self.userField = userValue
        legend.addArrangedSubview(user)
        let (system, systemDot, systemValue) = self.makeLegendItem(localizedString("System"), color: self.systemColor)
        self.systemColorView = systemDot
        self.systemField = systemValue
        legend.addArrangedSubview(system)
        card.addRow(legend)
        return card
    }

    private func updateIdleChartColor() {
        self.lineChart?.wantsLayer = true
        self.lineChart?.layer?.backgroundColor = self.idleColorState.key == SColor.lightGray.key
            ? nil : self.idleColor.withAlphaComponent(0.16).cgColor
    }

    private func makeLegendItem(_ title: String, color: NSColor) -> (NSStackView, ColorBlock, NSTextField) {
        let dot = ColorBlock(color: color, circular: true)
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11)
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = title
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let value = NSTextField(labelWithString: "—")
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let row = NSStackView(views: [dot, label, NSView(), value])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 4
        row.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return (row, dot, value)
    }

    private func initCores() -> NSView {
        let card = PopupCardView()
        let rows = NSStackView()
        rows.orientation = .vertical
        rows.alignment = .centerX
        rows.spacing = 4
        card.addRow(rows)
        self.coreRows = rows
        self.rebuildCoreGroups(count: 0)
        return card
    }

    private func coreColor(_ type: coreType) -> NSColor {
        switch type {
        case .efficiency: return self.eCoresColor
        case .performance: return self.pCoresColor
        case .super: return self.sCoresColor
        case .unknown: return .controlAccentColor
        }
    }

    private func rebuildCoreGroups(count: Int) {
        guard let rows = self.coreRows, self.coreCount != count else { return }
        self.coreCount = count
        self.coreGroups = []
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }

        guard count > 0 else {
            let placeholder = NSTextField(labelWithString: "—")
            placeholder.textColor = .secondaryLabelColor
            rows.addArrangedSubview(placeholder)
            if rows.window != nil { self.resizeToFitContent() }
            return
        }

        let types = Dictionary(self.coreTopology.map { (Int($0.id), $0.type) }, uniquingKeysWith: { first, _ in first })
        let groups = Dictionary(grouping: 0..<count) { types[$0] ?? .unknown }
        let ringRows = NSStackView()
        ringRows.orientation = .vertical
        ringRows.alignment = .centerX
        ringRows.spacing = 3
        rows.addArrangedSubview(ringRows)
        ringRows.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true

        var rings: [PieChartView] = []
        for (type, title) in [(coreType.efficiency, "Efficiency cores"), (.performance, "Performance cores"),
                              (.super, "Super cores"), (.unknown, "All cores")] {
            guard let indices = groups[type] else { continue }
            let name = type == .unknown && groups.count > 1 ? localizedString("Unknown") : localizedString(title)
            let color = self.coreColor(type)
            let (heading, swatch, summary) = self.makeLegendItem(name, color: color)
            rows.addArrangedSubview(heading)
            heading.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true

            let group = indices.map { index -> PieChartView in
                let ring = PieChartView(animation: false, lineCap: .butt, lineWidth: 2.5, trackColor: .separatorColor)
                ring.widthAnchor.constraint(equalToConstant: 16).isActive = true
                ring.heightAnchor.constraint(equalTo: ring.widthAnchor).isActive = true
                ring.setAccessibilityLabel("\(localizedString("CPU core")) \(index + 1)")
                return ring
            }
            rings.append(contentsOf: group)
            self.coreGroups.append((type, indices, swatch, summary, group))
        }
        for start in stride(from: 0, to: rings.count, by: 16) {
            let row = NSStackView(views: Array(rings.dropFirst(start).prefix(16)))
            row.distribution = .equalCentering
            row.spacing = 0
            ringRows.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: ringRows.widthAnchor).isActive = true
        }
        self.resizeToFitContent()
    }

    private func initAverage() -> NSView {
        let value = ValueField("—")
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        self.averageField = value
        return PopupCardView(localizedString("Average load"), detail: value, titleColor: self.sectionTitleColor)
    }

    private func initUptime() -> NSView {
        let value = ValueField(self.uptimeValue)
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        self.uptimeField = value
        return PopupCardView(localizedString("Uptime"), detail: value, titleColor: self.sectionTitleColor)
    }

    private func initProcesses() -> NSView {
        let card = PopupCardView(localizedString("Top processes"), titleColor: self.sectionTitleColor)
        guard self.numberOfProcesses > 0 else {
            card.isHidden = self.sections.contains { $0.enabled && $0.key != SectionKey.processes.rawValue }
            return card
        }
        let processes = ProcessesView(
            frame: CGRect(x: 0, y: 0, width: 264, height: 0),
            values: [(localizedString("Usage"), nil)], n: self.numberOfProcesses, showHeader: false, iconSize: 16
        )
        card.addRow(processes)
        self.processes = processes
        return card
    }

    private func initGPU() -> NSView {
        let detail = ValueField("0 FPS")
        detail.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let card = PopupCardView(localizedString("GPU"), detail: detail, titleColor: self.sectionTitleColor)
        self.gpuHeading = detail
        self.gpuCard = card

        let gauges = self.gpuLabels.map { label -> PieChartView in
            let ring = PieChartView(animation: false, lineCap: .butt, lineWidth: 4.5, trackColor: .separatorColor)
            ring.widthAnchor.constraint(equalToConstant: 58).isActive = true
            ring.heightAnchor.constraint(equalTo: ring.widthAnchor).isActive = true
            ring.setAccessibilityLabel(localizedString(label))
            ring.setCenterText("—", subtitle: localizedString(label))
            return ring
        }
        self.gpuGauges = gauges
        let row = NSStackView(views: gauges)
        row.distribution = .equalCentering
        row.spacing = 0
        card.addRow(row)
        return card
    }

    func gpuStatsCallback(_ value: CPU_GPUInfo) {
        self.apply(value, to: self.gpuCache, accepting: { self.isSectionEnabled(.gpu) && self.window?.isVisible == true }, render: self.renderGPUStats)
    }

    private func renderGPUStats(_ value: CPU_GPUInfo) {
        self.gpuHeading?.stringValue = value.fps.map { String(format: "%.0f FPS", $0) } ?? "— FPS"
        let temperatureFraction = value.temperature.map { min(1, max(0, ($0 - 20) / 80)) }
        let values: [(Double?, String)] = [
            (value.utilization, Self.percent(value.utilization)),
            (value.memoryUsage, Self.percent(value.memoryUsage)),
            (temperatureFraction, value.temperature.map { temperature($0) } ?? "—"),
            (value.frequencyFraction, value.frequencyGHz.map { String(format: "%.2f", $0) } ?? "—")
        ]
        for (index, ring) in self.gpuGauges.enumerated() {
            let (fraction, text) = values[index]
            ring.setSegments(fraction.map { [ColorValue($0, color: self.gpuColor)] } ?? [])
            ring.setCenterText(text, subtitle: localizedString(self.gpuLabels[index]))
        }
    }

    func gpuProcessesCallback(_ list: [TopProcess]) {
        self.apply(list, to: self.gpuProcessesCache, accepting: {
            self.isSectionEnabled(.gpu) && self.window?.isVisible == true && (list.isEmpty || self.numberOfGPUProcesses > 0)
        }, render: self.renderGPUProcesses)
    }

    private func renderGPUProcesses(_ list: [TopProcess]) {
        guard let card = self.gpuCard else { return }
        if list.isEmpty {
            if let processes = self.gpuProcesses {
                processes.removeFromSuperview()
                self.gpuProcesses = nil
                self.resizeToFitContent()
            }
            return
        }
        let list = list.prefix(max(self.numberOfGPUProcesses, 0))
        let processes: ProcessesView
        if let existing = self.gpuProcesses {
            processes = existing
        } else {
            processes = ProcessesView(
                frame: CGRect(x: 0, y: 0, width: 264, height: 0),
                values: [(localizedString("GPU load"), nil)], showHeader: false, iconSize: 16
            )
            self.gpuProcesses = processes
            card.addRow(processes)
        }
        let resize = processes.count != list.count
        processes.setNumberOfProcesses(list.count)
        for (index, process) in list.enumerated() {
            processes.set(index, process, [String(format: "%.1f%%", process.usage)])
        }
        if resize { self.resizeToFitContent() }
    }

    private static func percent(_ value: Double?) -> String {
        value.map { String(format: "%.0f%%", $0 * 100) } ?? "—"
    }

    // MARK: - Updates
    
    public func loadCallback(_ value: CPU_Load) {
        let date = Date()
        self.apply(value, to: self.loadCache, render: self.renderLoad)
        DispatchQueue.main.async {
            let sample = DoubleValue(value.totalUsage, at: date, lowerValue: value.userLoad)
            self.chartHistory.append(sample)
            self.lineChart?.historyUpdated()
        }
    }
    
    private func renderLoad(_ value: CPU_Load) {
        self.systemField?.stringValue = "\(Int(value.systemLoad.rounded(toPlaces: 2) * 100))%"
        self.userField?.stringValue = "\(Int(value.userLoad.rounded(toPlaces: 2) * 100))%"
        self.uptimeField?.stringValue = self.uptimeValue
        
        let samples = value.usagePerLogicalCPU ?? []
        self.rebuildCoreGroups(count: samples.count)
        for group in self.coreGroups {
            let color = self.coreColor(group.type)
            let values = group.indices.map { samples[$0] }
            let valid = values.compactMap { $0 }
            group.summary.stringValue = valid.isEmpty ? "—" : "\(Int((valid.reduce(0, +) / Double(valid.count) * 100).rounded()))%"
            group.swatch.set(color: color)

            for (offset, ring) in group.rings.enumerated() {
                let sample = values[offset]
                ring.setSegments(sample.map { [ColorValue($0, color: color)] } ?? [])
                let percent = Self.percent(sample)
                ring.setAccessibilityValue(percent)
                ring.toolTip = "\(localizedString("CPU core")) \(group.indices[offset] + 1)  \(percent)"
            }
        }

        self.lineChart?.display()
    }
    
    public func temperatureCallback(_ value: Double?) {
        self.apply(value, to: self.temperatureCache, render: self.renderTemperature)
    }
    
    private func renderTemperature(_ value: Double?) {
        let text = value.map { temperature($0) } ?? "—"
        self.cpuTemperature?.stringValue = text
    }
    
    public func processCallback(_ list: [TopProcess]?) {
        guard let list else { return }
        self.apply(list, to: self.processCache, render: self.renderProcesses)
    }
    
    private func renderProcesses(_ list: [TopProcess]) {
        if list.count != self.processes?.count { self.processes?.clear() }
        
        for i in 0..<list.count {
            let process = list[i]
            self.processes?.set(i, process, [String(format: "%.1f%%", process.usage)])
        }
    }
    
    public func numberOfProcessesUpdated() {
        self.reloadContent()
    }

    public func averageCallback(_ value: CPU_AverageLoad?) {
        guard let value else { return }
        self.apply(value, to: self.averageCache, render: self.renderAverage)
    }
    
    private func renderAverage(_ value: CPU_AverageLoad) {
        self.averageField?.stringValue = String(format: "%.2f %.2f %.2f", value.load1, value.load5, value.load15)
    }
    
    // MARK: - Settings
    
    public override func settings() -> NSView? {
        let view = SettingsContainerView()
        
        view.addArrangedSubview(PopupSectionEditorView(
            moduleKey: self.title, descriptors: Self.sectionDescriptors, items: self.sections
        ) { [weak self] in self?.updateSections($0) })

        view.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("CPU process format"), component: self.selectView(
                action: #selector(self.changeCPUProcessFormat),
                items: [KeyValue_t(key: "total", value: "0-100% (Total)"), KeyValue_t(key: "core", value: "0-N00% (Per core)")],
                selected: self.normalizeProcessUsage ? "total" : "core"
            )),
            PreferencesRow(localizedString("CPU process count"), component: self.selectView(
                action: #selector(self.changeCPUProcessCount),
                items: NumbersOfProcesses.map { KeyValue_t(key: "\($0)", value: "\($0)") },
                selected: "\(self.numberOfProcesses)"
            )),
            PreferencesRow(localizedString("GPU process count"), component: self.selectView(
                action: #selector(self.changeGPUProcessCount),
                items: GPUNumbersOfProcesses.map { KeyValue_t(key: "\($0)", value: "\($0)") },
                selected: "\(self.numberOfGPUProcesses)"
            ))
        ]))
        
        view.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Section title color"), component: self.colorSelectView(
                action: #selector(self.toggleSectionTitleColor), items: SColor.allColors, selected: self.sectionTitleColorState.key
            )),
            PreferencesRow(localizedString("GPU color"), component: self.colorSelectView(
                action: #selector(self.toggleGPUColor), items: SColor.allColors, selected: self.gpuColorState.key
            )),
            PreferencesRow(localizedString("System color"), component: self.colorSelectView(
                action: #selector(self.toggleSystemColor),
                items: SColor.allColors,
                selected: self.systemColorState.key
            )),
            PreferencesRow(localizedString("User color"), component: self.colorSelectView(
                action: #selector(self.toggleUserColor),
                items: SColor.allColors,
                selected: self.userColorState.key
            )),
            PreferencesRow(localizedString("Idle color"), component: self.colorSelectView(
                action: #selector(self.toggleIdleColor),
                items: SColor.allColors,
                selected: self.idleColorState.key
            ))
        ]))
        
        view.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Efficiency cores color"), component: self.colorSelectView(
                action: #selector(self.toggleECoresColor),
                items: SColor.allColors,
                selected: self.eCoresColorState.key
            )),
            PreferencesRow(localizedString("Performance cores color"), component: self.colorSelectView(
                action: #selector(self.togglePCoresColor),
                items: SColor.allColors,
                selected: self.pCoresColorState.key
            )),
            PreferencesRow(localizedString("Super cores color"), component: self.colorSelectView(
                action: #selector(self.toggleSCoresColor),
                items: SColor.allColors,
                selected: self.sCoresColorState.key
            ))
        ]))
        
        view.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Keyboard shortcut"), component: KeyboardShartcutView(
                callback: self.setKeyboardShortcut,
                value: self.keyboardShortcut
            ))
        ]))

        self.sliderView = self.sliderView(
            action: #selector(self.toggleLineChartFixedScale),
            value: Int(self.lineChartFixedScale * 100),
            initialValue: "\(Int(self.lineChartFixedScale * 100)) %"
        )
        self.chartPrefSection = PreferencesSection([
            PreferencesRow(localizedString("Chart color"), component: self.colorSelectView(
                action: #selector(self.toggleChartColor),
                items: SColor.allColors,
                selected: self.chartColorState.key
            )),
            PreferencesRow(localizedString("Chart history"), component: self.selectView(
                action: #selector(self.toggleLineChartHistory),
                items: LineChartHistory,
                selected: "\(self.lineChartHistory)"
            )),
            PreferencesRow(localizedString("Main chart scaling"), component: self.selectView(
                action: #selector(self.toggleLineChartScale),
                items: Scale.allCases,
                selected: self.lineChartScale.key
            )),
            PreferencesRow(localizedString("Scale value"), component: self.sliderView!)
        ])
        view.addArrangedSubview(self.chartPrefSection!)
        self.chartPrefSection?.setRowVisibility(3, newState: self.lineChartScale == .fixed)
        
        return view
    }
    
    @objc private func changeCPUProcessFormat(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        Store.shared.set(key: "\(self.title)_normalizeProcessUsage", value: key == "total")
        self.onProcessSettingsChanged(.cpuFormat)
        self.notifyProcessSettingsSync()
    }

    @objc private func changeCPUProcessCount(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let count = Int(key) else { return }
        Store.shared.set(key: "\(self.title)_processes", value: count)
        self.onProcessSettingsChanged(.cpuCount)
        self.notifyProcessSettingsSync()
    }

    @objc private func changeGPUProcessCount(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let count = Int(key) else { return }
        Store.shared.set(key: "\(self.title)_gpuProcesses", value: count)
        self.onProcessSettingsChanged(.gpuCount)
        self.notifyProcessSettingsSync()
    }

    private func notifyProcessSettingsSync() {
        NotificationCenter.default.post(name: .moduleSettingsSync, object: self, userInfo: ["module": self.title])
    }

    @objc private func toggleSectionTitleColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.sectionTitleColorState = SColor.fromString(key, defaultValue: .summaryBlue)
        Store.shared.set(key: "\(self.title)_sectionTitleColor", value: self.sectionTitleColorState.key)
        for case let card as PopupCardView in self.arrangedSubviews {
            card.sectionTitleColor = self.sectionTitleColor
        }
    }

    @objc private func toggleGPUColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.gpuColorState = SColor.fromString(key, defaultValue: .summaryBlue)
        Store.shared.set(key: "\(self.title)_gpuColor", value: self.gpuColorState.key)
        self.replay(self.gpuCache, render: self.renderGPUStats)
    }

    @objc private func toggleSystemColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.systemColorState = SColor.fromString(key, defaultValue: self.systemColorState)
        Store.shared.set(key: "\(self.title)_systemColor", value: self.systemColorState.key)
        self.systemColorView?.layer?.backgroundColor = (self.systemColorState.additional as? NSColor)?.cgColor
        self.lineChart?.setStackedColors(lower: self.userColor, upper: self.systemColor)
    }
    @objc private func toggleUserColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.userColorState = SColor.fromString(key, defaultValue: self.userColorState)
        Store.shared.set(key: "\(self.title)_userColor", value: self.userColorState.key)
        self.userColorView?.layer?.backgroundColor = (self.userColorState.additional as? NSColor)?.cgColor
        self.lineChart?.setStackedColors(lower: self.userColor, upper: self.systemColor)
    }
    @objc private func toggleIdleColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.idleColorState = SColor.fromString(key, defaultValue: self.idleColorState)
        Store.shared.set(key: "\(self.title)_idleColor", value: self.idleColorState.key)
        self.updateIdleChartColor()
    }
    @objc private func toggleChartColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.chartColorState = SColor.fromString(key, defaultValue: self.chartColorState)
        Store.shared.set(key: "\(self.title)_chartColor", value: self.chartColorState.key)
        if let color = self.chartColorState.additional as? NSColor {
            self.lineChart?.setColor(color)
        }
    }
    @objc private func toggleECoresColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.eCoresColorState = SColor.fromString(key, defaultValue: self.eCoresColorState)
        Store.shared.set(key: "\(self.title)_eCoresColor", value: self.eCoresColorState.key)
        self.replay(self.loadCache, render: self.renderLoad)
    }
    @objc private func togglePCoresColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.pCoresColorState = SColor.fromString(key, defaultValue: self.pCoresColorState)
        Store.shared.set(key: "\(self.title)_pCoresColor", value: self.pCoresColorState.key)
        self.replay(self.loadCache, render: self.renderLoad)
    }
    @objc private func toggleSCoresColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.sCoresColorState = SColor.fromString(key, defaultValue: self.sCoresColorState)
        Store.shared.set(key: "\(self.title)_sCoresColor", value: self.sCoresColorState.key)
        self.replay(self.loadCache, render: self.renderLoad)
    }
    @objc private func toggleLineChartHistory(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let value = Int(key) else { return }
        self.lineChartHistory = value
        self.chartHistory.resize(value)
        Store.shared.set(key: "\(self.title)_lineChartHistory", value: value)
        self.lineChart?.reinit(self.lineChartHistory)
    }
    @objc private func toggleLineChartScale(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String,
              let value = Scale.allCases.first(where: { $0.key == key }) else { return }
        self.chartPrefSection?.setRowVisibility(3, newState: value == .fixed)
        self.lineChartScale = value
        self.lineChart?.setScale(self.lineChartScale, fixedScale: self.lineChartFixedScale)
        Store.shared.set(key: "\(self.title)_lineChartScale", value: key)
        self.display()
    }
    @objc private func toggleLineChartFixedScale(_ sender: NSSlider) {
        let value = Int(sender.doubleValue)
        
        if let field = self.sliderView?.subviews.first(where: { $0 is NSTextField }), let view = field as? NSTextField {
            view.stringValue = "\(value) %"
        }
        
        self.lineChartFixedScale = sender.doubleValue / 100
        self.lineChart?.setScale(self.lineChartScale, fixedScale: self.lineChartFixedScale)
        Store.shared.set(key: "\(self.title)_lineChartFixedScale", value: value)
    }
}
