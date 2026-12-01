//
//  popup.swift
//  Memory
//
//  Created by Serhiy Mytrovtsiy on 18/04/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

internal class Popup: PopupWrapper {

    enum SectionKey: String, CaseIterable {
        case overview = "ram-overview"
        case details = "ram-details"
        case history = "ram-history"
        case processes = "ram-processes"
        case swap = "ram-swap"
        case launcher = "ram-launcher"
    }

    internal static var sectionDescriptors: [PopupSectionDescriptor] {
        let blue = SColor.summaryBlue.additional as? NSColor ?? .systemBlue
        let cyan = SColor.summaryCyan.additional as? NSColor ?? .systemCyan
        let red = SColor.summaryRed.additional as? NSColor ?? .systemRed
        let purple = SColor.summaryPurple.additional as? NSColor ?? .systemPurple
        let gray = SColor.summaryGray.additional as? NSColor ?? .systemGray
        return [
            PopupSectionDescriptor(key: SectionKey.overview.rawValue, title: localizedString("Memory")) {
                PopupSectionPreview.rings([(0.34, blue, "34%"), (0.64, cyan, "64%")], size: 30)
            },
            PopupSectionDescriptor(key: SectionKey.details.rawValue, title: localizedString("Details")) {
                PopupSectionPreview.legend([
                    (localizedString("App"), cyan), (localizedString("Wired"), red),
                    (localizedString("Compressed"), purple), (localizedString("Free"), gray)
                ])
            },
            PopupSectionDescriptor(key: SectionKey.history.rawValue, title: localizedString("Usage history")) {
                PopupSectionPreview.chart(color: blue)
            },
            PopupSectionDescriptor(key: SectionKey.processes.rawValue, title: localizedString("Top processes")) {
                PopupSectionPreview.processes(["812 MB", "264 MB"])
            },
            PopupSectionDescriptor(key: SectionKey.swap.rawValue, title: localizedString("Swap used")) {
                PopupSectionPreview.progressBar(value: 0.8, text: "2.4 GB / 3.0 GB", color: blue)
            },
            PopupSectionDescriptor(key: SectionKey.launcher.rawValue, title: localizedString("Launcher")) {
                PopupSectionPreview.launcher()
            }
        ]
    }

    private var sections: [PopupSectionItem] = []
    var onSectionsChanged: () -> Void = {}
    var onProcessSettingsChanged: () -> Void = { }

    private var sectionTitleColorState: SColor = .summaryBlue
    private var sectionTitleColor: NSColor { self.sectionTitleColorState.additional as? NSColor ?? .systemBlue }

    func isSectionEnabled(_ key: SectionKey) -> Bool {
        self.sections.contains { $0.key == key.rawValue && $0.enabled }
    }

    private func updateSections(_ items: [PopupSectionItem]) {
        self.sections = items
        self.reloadContent()
        self.onSectionsChanged()
    }

    override var showsStandardHeader: Bool { false }
    private let chartHistory = LineChartData(capacity: 180)
    
    
    private var usageField: NSTextField? = nil
    private var freeField: NSTextField? = nil
    
    private var appField: NSTextField? = nil
    private var wiredField: NSTextField? = nil
    private var compressedField: NSTextField? = nil
    private var swapField: NSTextField? = nil
    private var swapBar: PopupProgressBarView? = nil
    private var pressureField: NSTextField? = nil
    
    private var appColorView: NSView? = nil
    private var wiredColorView: NSView? = nil
    private var compressedColorView: NSView? = nil
    private var freeColorView: NSView? = nil
    private var sliderView: NSView? = nil
    
    private var chart: LineChartView? = nil
    private var usageRing: PieChartView? = nil
    private var pressureRing: PieChartView? = nil
    private let processesCache = PopupCache<[TopProcess]>()
    
    private let loadCache = PopupCache<RAM_Usage>()
    
    private var processes: ProcessesView? = nil
    
    private var numberOfProcesses: Int {
        Store.shared.int(key: "\(self.title)_processes", defaultValue: 8)
    }
    
    private var lineChartHistory: Int = 180
    private var lineChartScale: Scale = .none
    private var lineChartFixedScale: Double = 1
    private var chartPrefSection: PreferencesSection? = nil
    
    private var appColorState: SColor = .summaryCyan
    private var appColor: NSColor { self.appColorState.additional as? NSColor ?? .systemCyan }
    private var wiredColorState: SColor = .summaryRed
    private var wiredColor: NSColor { self.wiredColorState.additional as? NSColor ?? NSColor.systemBlue }
    private var compressedColorState: SColor = .summaryPurple
    private var compressedColor: NSColor { self.compressedColorState.additional as? NSColor ?? NSColor.lightGray }
    private var freeColorState: SColor = .summaryGray
    private var freeColor: NSColor { self.freeColorState.additional as? NSColor ?? NSColor.systemBlue }
    private var chartColorState: SColor = .summaryBlue
    private var chartColor: NSColor { self.chartColorState.additional as? NSColor ?? NSColor.systemBlue }
    
    public init(_ module: ModuleType) {
        super.init(module, frame: NSRect(x: 0, y: 0, width: 284, height: 0))
        
        self.orientation = .vertical
        self.distribution = .fill
        self.spacing = 7

        self.sections = PopupSectionLayout.load(moduleKey: self.title, defaults: Self.sectionDescriptors)
        self.sectionTitleColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_sectionTitleColor", defaultValue: self.sectionTitleColorState.key))
        
        self.appColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_appColor", defaultValue: self.appColorState.key), defaultValue: self.appColorState)
        self.wiredColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_wiredColor", defaultValue: self.wiredColorState.key), defaultValue: self.wiredColorState)
        self.compressedColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_compressedColor", defaultValue: self.compressedColorState.key), defaultValue: self.compressedColorState)
        self.freeColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_freeColor", defaultValue: self.freeColorState.key), defaultValue: self.freeColorState)
        self.chartColorState = SColor.fromString(Store.shared.string(key: "\(self.title)_chartColor", defaultValue: self.chartColorState.key), defaultValue: self.chartColorState)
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
            case .overview: card = self.initDashboard()
            case .details: card = self.initDetails()
            case .history: card = self.initChart()
            case .processes: card = self.initProcesses()
            case .swap: card = self.initSwap()
            case .launcher: card = PopupLauncherBar(module: .RAM)
            }
            self.addSection(card)
        }
        self.resizeToFitContent()
    }
    
    public override func unloadContent() {
        self.usageField = nil
        self.freeField = nil
        self.appField = nil
        self.wiredField = nil
        self.compressedField = nil
        self.swapField = nil
        self.swapBar = nil
        self.pressureField = nil
        self.appColorView = nil
        self.wiredColorView = nil
        self.compressedColorView = nil
        self.freeColorView = nil
        self.chart = nil
        self.usageRing = nil
        self.pressureRing = nil
        self.processes = nil
    }
    
    public override func appear() {
        self.replay(self.processesCache, render: self.renderProcesses)
        self.replay(self.loadCache, render: self.renderLoad)
    }
    
    public override func disappear() {
        self.processes?.setLock(false)
    }
    
    public override func updateLayer() {
        self.chart?.display()
    }
    
    // MARK: - Views
    
    private func initDashboard() -> NSView {
        let card = PopupCardView(localizedString("Memory"), titleColor: self.sectionTitleColor)
        let row = NSStackView()
        row.distribution = .fillEqually
        row.alignment = .top

        let (usage, usageRing, usageStatus) = self.makeGauge(localizedString("Memory usage"), caption: localizedString("Memory"))
        self.usageRing = usageRing
        self.usageField = usageStatus

        let (pressure, pressureRing, pressureStatus) = self.makeGauge(localizedString("Memory pressure"), caption: localizedString("Pressure"))
        self.pressureRing = pressureRing
        self.pressureField = pressureStatus
        row.addArrangedSubview(pressure)
        row.addArrangedSubview(usage)
        card.addRow(row)
        return card
    }

    private func makeGauge(_ title: String, caption: String) -> (NSStackView, PieChartView, NSTextField) {
        let gauge = NSStackView()
        gauge.orientation = .vertical
        gauge.alignment = .centerX
        gauge.spacing = 4

        let ring = PieChartView(animation: false, lineCap: .butt, lineWidth: 7, trackColor: .separatorColor)
        ring.setCenterText("—", subtitle: caption)
        ring.toolTip = title
        ring.setAccessibilityLabel(title)
        ring.widthAnchor.constraint(equalToConstant: 96).isActive = true
        ring.heightAnchor.constraint(equalTo: ring.widthAnchor).isActive = true

        let status = ValueField("—")
        status.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        status.textColor = .secondaryLabelColor
        status.alignment = .center
        status.lineBreakMode = .byTruncatingTail

        gauge.addArrangedSubview(ring)
        gauge.addArrangedSubview(status)
        status.widthAnchor.constraint(equalTo: gauge.widthAnchor).isActive = true
        return (gauge, ring, status)
    }

    private func initChart() -> NSView {
        let card = PopupCardView(localizedString("Usage history"), titleColor: self.sectionTitleColor)
        let chart = LineChartView(color: self.chartColor, scale: self.lineChartScale, fixedScale: self.lineChartFixedScale, history: self.chartHistory)
        chart.heightAnchor.constraint(equalToConstant: 58).isActive = true
        self.chart = chart
        card.addRow(chart)
        return card
    }

    private func initDetails() -> NSView {
        let card = PopupCardView(localizedString("Details"), titleColor: self.sectionTitleColor)
        (self.appColorView, self.appField) = card.addValueRow(localizedString("App"), color: self.appColor)
        (self.wiredColorView, self.wiredField) = card.addValueRow(localizedString("Wired"), color: self.wiredColor)
        (self.compressedColorView, self.compressedField) = card.addValueRow(localizedString("Compressed"), color: self.compressedColor)
        (self.freeColorView, self.freeField) = card.addValueRow(localizedString("Free"), color: self.freeColor)
        return card
    }

    private func initSwap() -> NSView {
        let value = ValueField("—")
        value.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        value.textColor = .labelColor
        self.swapField = value

        let card = PopupCardView(localizedString("Swap used"), detail: value, titleColor: self.sectionTitleColor)
        let bar = PopupProgressBarView(color: self.chartColor, height: 6)
        self.swapBar = bar
        card.addRow(bar)
        return card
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

    // MARK: - Updates
    
    public func loadCallback(_ value: RAM_Usage) {
        let date = Date()
        self.apply(value, to: self.loadCache, render: self.renderLoad)
        DispatchQueue.main.async {
            guard let usage = value.measuredUsage else { return }
            let sample = DoubleValue(usage, at: date)
            self.chartHistory.append(sample)
            self.chart?.historyUpdated()
        }
    }
    
    private func renderLoad(_ value: RAM_Usage) {
        let usage = value.measuredUsage
        self.appField?.stringValue = self.memoryText(value.app)
        self.wiredField?.stringValue = self.memoryText(value.wired)
        self.compressedField?.stringValue = self.memoryText(value.compressed)
        self.freeField?.stringValue = usage == nil ? "—" : self.memoryText(value.free)
        let swapSummary = self.swapText(value.swap)
        self.swapField?.stringValue = swapSummary
        self.swapField?.toolTip = swapSummary
        let swapFraction = value.swap.measuredUsage ?? 0
        self.swapBar?.setProgress(swapFraction)
        self.swapBar?.toolTip = "\(localizedString("Swap used")): \(swapSummary)"

        let measurement = usage.map { _ in "\(self.memoryText(value.used)) / \(self.memoryText(value.total))" } ?? "—"
        self.usageField?.stringValue = measurement
        self.usageField?.toolTip = measurement
        let categories = [(value.app, self.appColor), (value.wired, self.wiredColor), (value.compressed, self.compressedColor)]
            .filter { $0.0.isFinite && $0.0 > 0 }
        let categoryTotal = categories.reduce(0) { $0 + $1.0 }
        let segments = usage.map { usage in
            categories.map { ColorValue($0.0 / categoryTotal * usage, color: $0.1) }
        } ?? []
        self.renderRing(self.usageRing, title: localizedString("Memory usage"), caption: localizedString("Memory"), fraction: usage, segments: segments)

        let pressure = value.pressure.fraction
        let level = value.pressure.measuredLevel
        if pressure == nil {
            self.pressureField?.stringValue = localizedString("Unavailable")
        } else {
            self.pressureField?.stringValue = level.map { localizedString($0.rawValue.capitalized) } ?? localizedString("Unknown")
        }
        let pressureColor: NSColor
        switch level {
        case .normal: pressureColor = self.appColor
        case .warning, .critical: pressureColor = level?.pressureColor() ?? .secondaryLabelColor
        case nil: pressureColor = .secondaryLabelColor
        }
        self.renderRing(
            self.pressureRing, title: localizedString("Memory pressure"), caption: localizedString("Pressure"), fraction: pressure,
            segments: pressure.map { [ColorValue($0, color: pressureColor)] } ?? []
        )

        self.chart?.display()
    }

    private func memoryText(_ bytes: Double) -> String {
        guard let bytes = Int64(exactly: bytes), bytes >= 0 else { return "—" }
        return Units(bytes: bytes).getReadableMemory(style: .memory)
    }

    private func swapText(_ swap: Swap) -> String {
        let used = self.memoryText(swap.used)
        guard swap.total.isFinite, swap.total > 0 else { return used }
        let total = self.memoryText(swap.total)
        guard used != "—", total != "—" else { return "—" }
        return "\(used) / \(total)"
    }

    private func renderRing(_ ring: PieChartView?, title: String, caption: String, fraction: Double?, segments: [ColorValue]) {
        guard let ring else { return }
        let value = fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
        ring.setCenterText(value, subtitle: caption)
        ring.setSegments(segments)
        let description = fraction == nil ? localizedString("Unavailable") : value
        ring.setAccessibilityValue(description)
        ring.toolTip = "\(title): \(description)"
    }

    public func processCallback(_ list: [TopProcess]) {
        self.apply(list, to: self.processesCache, render: self.renderProcesses)
    }
    
    private func renderProcesses(_ list: [TopProcess]) {
        if list.count != self.processes?.count { self.processes?.clear() }
        
        for i in 0..<list.count {
            let process = list[i]
            self.processes?.set(i, process, [Units(bytes: Int64(process.usage)).getReadableMemory(style: .memory)])
        }
    }
    
    public func numberOfProcessesUpdated() {
        self.reloadContent()
    }
    
    // MARK: - Settings
    
    public override func settings() -> NSView? {
        let view = SettingsContainerView()
        
        view.addArrangedSubview(PopupSectionEditorView(
            moduleKey: self.title, descriptors: Self.sectionDescriptors, items: self.sections
        ) { [weak self] in self?.updateSections($0) })

        view.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Memory process count"), component: self.selectView(
                action: #selector(self.changeProcessCount),
                items: NumbersOfProcesses.map { KeyValue_t(key: "\($0)", value: "\($0)") },
                selected: "\(self.numberOfProcesses)"
            )),
            PreferencesRow(localizedString("Combined processes"), component: self.switchView(
                action: #selector(self.changeCombinedProcesses),
                state: Store.shared.bool(key: "\(self.title)_combinedProcesses", defaultValue: false)
            ))
        ]))
        
        view.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Section title color"), component: self.colorSelectView(
                action: #selector(self.toggleSectionTitleColor), items: SColor.allColors, selected: self.sectionTitleColorState.key
            )),
            PreferencesRow(localizedString("App color"), component: self.colorSelectView(
                action: #selector(self.toggleAppColor),
                items: SColor.allColors,
                selected: self.appColorState.key
            )),
            PreferencesRow(localizedString("Wired color"), component: self.colorSelectView(
                action: #selector(self.toggleWiredColor),
                items: SColor.allColors,
                selected: self.wiredColorState.key
            )),
            PreferencesRow(localizedString("Compressed color"), component: self.colorSelectView(
                action: #selector(self.toggleCompressedColor),
                items: SColor.allColors,
                selected: self.compressedColorState.key
            )),
            PreferencesRow(localizedString("Free color"), component: self.colorSelectView(
                action: #selector(self.toggleFreeColor),
                items: SColor.allColors,
                selected: self.freeColorState.key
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
        self.chartPrefSection?.setRowVisibility(3, newState: self.lineChartScale == .fixed)
        view.addArrangedSubview(self.chartPrefSection!)
        
        return view
    }
    
    @objc private func changeProcessCount(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let count = Int(key) else { return }
        Store.shared.set(key: "\(self.title)_processes", value: count)
        self.processSettingsChanged()
    }

    @objc private func changeCombinedProcesses(_ sender: NSControl) {
        Store.shared.set(key: "\(self.title)_combinedProcesses", value: controlState(sender))
        self.processSettingsChanged()
    }

    private func processSettingsChanged() {
        self.onProcessSettingsChanged()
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

    @objc private func toggleAppColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.appColorState = SColor.fromString(key, defaultValue: self.appColorState)
        Store.shared.set(key: "\(self.title)_appColor", value: self.appColorState.key)
        if let color = self.appColorState.additional as? NSColor {
            self.appColorView?.layer?.backgroundColor = color.cgColor
        }
        self.replay(self.loadCache, render: self.renderLoad)
    }
    @objc private func toggleWiredColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.wiredColorState = SColor.fromString(key, defaultValue: self.wiredColorState)
        Store.shared.set(key: "\(self.title)_wiredColor", value: self.wiredColorState.key)
        if let color = self.wiredColorState.additional as? NSColor {
            self.wiredColorView?.layer?.backgroundColor = color.cgColor
        }
        self.replay(self.loadCache, render: self.renderLoad)
    }
    @objc private func toggleCompressedColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.compressedColorState = SColor.fromString(key, defaultValue: self.compressedColorState)
        Store.shared.set(key: "\(self.title)_compressedColor", value: self.compressedColorState.key)
        if let color = self.compressedColorState.additional as? NSColor {
            self.compressedColorView?.layer?.backgroundColor = color.cgColor
        }
        self.replay(self.loadCache, render: self.renderLoad)
    }
    @objc private func toggleFreeColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.freeColorState = SColor.fromString(key, defaultValue: self.freeColorState)
        Store.shared.set(key: "\(self.title)_freeColor", value: self.freeColorState.key)
        if let color = self.freeColorState.additional as? NSColor {
            self.freeColorView?.layer?.backgroundColor = color.cgColor
        }
        self.replay(self.loadCache, render: self.renderLoad)
    }
    @objc private func toggleChartColor(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.chartColorState = SColor.fromString(key, defaultValue: self.chartColorState)
        Store.shared.set(key: "\(self.title)_chartColor", value: self.chartColorState.key)
        if let color = self.chartColorState.additional as? NSColor {
            self.chart?.setColor(color)
            self.swapBar?.setFillColor(color)
        }
    }
    @objc private func toggleLineChartHistory(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let value = Int(key) else { return }
        self.lineChartHistory = value
        self.chartHistory.resize(value)
        Store.shared.set(key: "\(self.title)_lineChartHistory", value: value)
        self.chart?.reinit(self.lineChartHistory)
    }
    @objc private func toggleLineChartScale(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String,
              let value = Scale.allCases.first(where: { $0.key == key }) else { return }
        self.chartPrefSection?.setRowVisibility(3, newState: value == .fixed)
        self.lineChartScale = value
        self.chart?.setScale(self.lineChartScale, fixedScale: self.lineChartFixedScale)
        Store.shared.set(key: "\(self.title)_lineChartScale", value: key)
        self.display()
    }
    @objc private func toggleLineChartFixedScale(_ sender: NSSlider) {
        let value = Int(sender.doubleValue)
        
        if let field = self.sliderView?.subviews.first(where: { $0 is NSTextField }), let view = field as? NSTextField {
            view.stringValue = "\(value) %"
        }
        
        self.lineChartFixedScale = sender.doubleValue / 100
        self.chart?.setScale(self.lineChartScale, fixedScale: self.lineChartFixedScale)
        Store.shared.set(key: "\(self.title)_lineChartFixedScale", value: value)
    }
}
