//
//  main.swift
//  CPU
//
//  Created by Serhiy Mytrovtsiy on 09/04/2020.
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

public struct CPU_Load: Codable, RemoteType {
    public var totalUsage: Double = 0
    var usagePerCore: [Double] = []
    var usagePerLogicalCPU: [Double?]? = nil
    var usageECores: Double? = nil
    var usagePCores: Double? = nil
    var usageSCores: Double? = nil
    
    var systemLoad: Double = 0
    var userLoad: Double = 0
    var idleLoad: Double = 0
    
    private enum CodingKeys: String, CodingKey {
        case totalUsage, usagePerCore, usageECores, usagePCores, usageSCores
        case systemLoad, userLoad, idleLoad
    }

    public func remote() -> String? {
        var string = "1,1,\((self.totalUsage * 10000).rounded() / 10000),\(self.usagePerCore.count)"
        for c in self.usagePerCore {
            string += ",\((c * 10000).rounded() / 10000)"
        }
        string += "$"
        return string
    }
}

public struct CPU_Frequency: Codable {
    var value: Double? = nil
    var eCore: Double? = nil
    var pCore: Double? = nil
    var sCore: Double? = nil
}

public struct CPU_Limit: Codable {
    var scheduler: Int = 0
    var cpus: Int = 0
    var speed: Int = 0
}

public struct CPU_AverageLoad: Codable, RemoteType {
    var load1: Double = 0
    var load5: Double = 0
    var load15: Double = 0
    
    public func remote() -> String? {
        let string = "1,1,\(self.load1),\(self.load5),\(self.load15)$"
        return string
    }
}

public class CPU: Module {
    private let popupView: Popup
    private let settingsView: Settings
    private let portalView: Portal
    private let notificationsView: Notifications
    private let previewView: Preview
    
    private var loadReader: LoadReader? = nil
    private var processReader: ProcessReader? = nil
    private var gpuStatsReader: GPUStatsReader? = nil
    #if arch(arm64)
    private var gpuProcessReader: GPUProcessReader? = nil
    #endif
    private var temperatureReader: TemperatureReader? = nil
    private var frequencyReader: FrequencyReader? = nil
    private var averageLoadReader: AverageLoadReader? = nil
    
    private var usagePerCoreState: Bool {
        Store.shared.bool(key: "\(self.config.name)_usagePerCore", defaultValue: false)
    }
    private var splitValueState: Bool {
        Store.shared.bool(key: "\(self.config.name)_splitValue", defaultValue: false)
    }
    private var groupByClustersState: Bool {
        Store.shared.bool(key: "\(self.config.name)_clustersGroup", defaultValue: false)
    }
    private var systemColor: NSColor {
        let color = SColor.summaryPink
        let key = Store.shared.string(key: "\(self.config.name)_systemColor", defaultValue: color.key)
        if let c = SColor.fromString(key).additional as? NSColor {
            return c
        }
        return color.additional as! NSColor
    }
    private var userColor: NSColor { self.userColor(defaultColor: .summaryBlue) }

    private func userColor(defaultColor color: SColor) -> NSColor {
        let key = Store.shared.string(key: "\(self.config.name)_userColor", defaultValue: color.key)
        if let c = SColor.fromString(key).additional as? NSColor {
            return c
        }
        return color.additional as! NSColor
    }
    
    private var eCoresColor: NSColor {
        let color = SColor.summaryPink
        let key = Store.shared.string(key: "\(self.config.name)_eCoresColor", defaultValue: color.key)
        if let c = SColor.fromString(key).additional as? NSColor {
            return c
        }
        return color.additional as! NSColor
    }
    private var pCoresColor: NSColor {
        let color = SColor.summaryBlue
        let key = Store.shared.string(key: "\(self.config.name)_pCoresColor", defaultValue: color.key)
        if let c = SColor.fromString(key).additional as? NSColor {
            return c
        }
        return color.additional as! NSColor
    }
    private var sCoresColor: NSColor {
        let color = SColor.orange
        let key = Store.shared.string(key: "\(self.config.name)_sCoresColor", defaultValue: color.key)
        if let c = SColor.fromString(key).additional as? NSColor {
            return c
        }
        return color.additional as! NSColor
    }
    
    private var systemWidgetsUpdatesState: Bool {
        self.userDefaults?.bool(forKey: "systemWidgetsUpdates_state") ?? false
    }
    
    public init() {
        self.settingsView = Settings(.CPU)
        self.popupView = Popup(.CPU)
        self.portalView = Portal(.CPU, height: 120)
        self.notificationsView = Notifications(.CPU)
        self.previewView = Preview(.CPU)
        
        super.init(
            moduleType: .CPU,
            popup: self.popupView,
            settings: self.settingsView,
            portal: self.portalView,
            notifications: self.notificationsView,
            preview: self.previewView
        )
        guard self.available else { return }
        
        self.loadReader = LoadReader(.CPU) { [weak self] value in
            self?.loadCallback(value)
        }
        self.processReader = ProcessReader(.CPU) { [weak self] value in
            self?.popupView.processCallback(value)
            self?.previewView.processCallback(value)
        }
        self.gpuStatsReader = GPUStatsReader(.CPU, popup: true) { [weak self] value in
            if let value { self?.popupView.gpuStatsCallback(value) }
        }
        #if arch(arm64)
        self.gpuProcessReader = GPUProcessReader(.CPU, popup: true) { [weak self] value in
            if let value { self?.popupView.gpuProcessesCallback(value) }
        }
        #endif
        self.averageLoadReader = AverageLoadReader(.CPU, popup: true) { [weak self] value in
            self?.popupView.averageCallback(value)
            self?.previewView.averageCallback(value)
        }
        self.temperatureReader = TemperatureReader(.CPU, popup: true) { [weak self] value in
            self?.popupView.temperatureCallback(value)
        }
        
        #if arch(arm64)
        self.frequencyReader = FrequencyReader(.CPU) { [weak self] value in
            self?.previewView.frequencyCallback(value)
        }
        #endif
        
        self.settingsView.callback = { [weak self] in
            self?.loadReader?.read()
        }
        self.settingsView.callbackWhenUpdateNumberOfProcesses = { [weak self] in
            self?.updateCPUProcessSettings(.cpuCount)
        }
        self.popupView.onSectionsChanged = { [weak self] enabledLoad in
            guard let self else { return }
            self.refreshReaderVisibility()
            if enabledLoad {
                DispatchQueue.global(qos: .background).async { [weak self] in
                    self?.averageLoadReader?.read()
                }
            }
        }
        self.popupView.onProcessSettingsChanged = { [weak self] setting in
            guard let self else { return }
            if setting == .gpuCount {
                self.refreshReaderVisibility()
                #if arch(arm64)
                if Store.shared.int(key: "CPU_gpuProcesses", defaultValue: 3) > 0 {
                    DispatchQueue.global(qos: .background).async { [weak self] in
                        self?.gpuProcessReader?.read()
                    }
                } else {
                    self.popupView.gpuProcessesCallback([])
                }
                #endif
            } else {
                self.updateCPUProcessSettings(setting)
            }
        }
        self.settingsView.setInterval = { [weak self] value in
            self?.loadReader?.setInterval(value)
        }
        self.settingsView.setTopInterval = { [weak self] value in
            self?.processReader?.setInterval(value)
        }
        
        var readers: [Reader_p?] = [
            self.loadReader,
            self.processReader,
            self.temperatureReader,
            self.frequencyReader,
            self.averageLoadReader,
            self.gpuStatsReader
        ]
        #if arch(arm64)
        readers.append(self.gpuProcessReader)
        #endif
        self.setReaders(readers)

        NotificationCenter.default.addObserver(forName: .pieChartSourceChanged, object: nil, queue: .main) { [weak self] notification in
            guard (notification.userInfo?["module"] as? String) == "CPU" else { return }
            DispatchQueue.global(qos: .background).async { [weak self] in
                self?.loadReader?.read()
            }
        }
    }
    
    override public func isReaderNeededForPopup(_ reader: Reader_p) -> Bool {
        switch reader {
        case is GPUStatsReader:
            return self.popupView.isSectionEnabled(.gpu)
        #if arch(arm64)
        case is GPUProcessReader:
            return self.popupView.isSectionEnabled(.gpu) && Store.shared.int(key: "CPU_gpuProcesses", defaultValue: 3) > 0
        #endif
        case is ProcessReader:
            return self.popupView.isSectionEnabled(.processes) && Store.shared.int(key: "CPU_processes", defaultValue: 5) > 0
        case is TemperatureReader:
            return self.popupView.isSectionEnabled(.cpu)
        case is AverageLoadReader:
            return self.popupView.isSectionEnabled(.load)
        default:
            return true
        }
    }

    private func updateCPUProcessSettings(_ setting: Popup.ProcessSetting) {
        self.refreshReaderVisibility()
        if setting == .cpuCount {
            self.popupView.numberOfProcessesUpdated()
            self.previewView.numberOfProcessesUpdated()
        }
        if Store.shared.int(key: "CPU_processes", defaultValue: 5) > 0 {
            DispatchQueue.global(qos: .background).async { [weak self] in
                self?.processReader?.read()
            }
        } else {
            self.popupView.processCallback([])
        }
    }

    private func loadCallback(_ raw: CPU_Load?) {
        guard let value = raw, self.enabled else { return }
        
        self.popupView.loadCallback(value)
        self.portalView.callback(value)
        self.notificationsView.loadCallback(value)
        self.previewView.loadCallback(value)
        self.summaryCallback(value.totalUsage)
        
        self.menuBar.widgets.filter{ $0.isActive }.forEach { [self] (w: SWidget) in
            switch w.item {
            case let widget as Mini: widget.setValue(value.totalUsage)
            case let widget as LineChart: widget.setValue(value.totalUsage)
            case let widget as BarChart:
                var val: [[ColorValue]] = [[ColorValue(value.totalUsage)]]
                let cores = SystemKit.shared.device.info.cpu?.cores ?? []
                
                if self.usagePerCoreState {
                    if widget.colorState == .cluster {
                        val = []
                        for (i, v) in value.usagePerCore.enumerated() {
                            let core = cores.first(where: {$0.id == i })
                            let color = core?.type == .efficiency ? self.eCoresColor : core?.type == .super ? self.sCoresColor : self.pCoresColor
                            val.append([ColorValue(v, color: color)])
                        }
                    } else {
                        val = value.usagePerCore.map({ [ColorValue($0)] })
                    }
                } else if self.splitValueState {
                    val = [[
                        ColorValue(value.systemLoad, color: self.systemColor),
                        ColorValue(value.userLoad, color: self.userColor)
                    ]]
                } else if self.groupByClustersState {
                    var clusters: [[ColorValue]] = []
                    var clustersPlain: [[ColorValue]] = []
                    
                    if let e = value.usageECores {
                        clusters.append([ColorValue(e, color: self.eCoresColor)])
                        clustersPlain.append([ColorValue(e)])
                    }
                    if let p = value.usagePCores {
                        clusters.append([ColorValue(p, color: self.pCoresColor)])
                        clustersPlain.append([ColorValue(p)])
                    }
                    if let s = value.usageSCores {
                        clusters.append([ColorValue(s, color: self.sCoresColor)])
                        clustersPlain.append([ColorValue(s)])
                    }
                    
                    if !clusters.isEmpty {
                        val = widget.colorState == .cluster ? clusters : clustersPlain
                    }
                }
                widget.setValue(val)
            case let widget as PieChart:
                widget.setValue(Self.pieChartSegments(
                    for: value,
                    source: widget.sourceState,
                    summaryColor: self.userColor(defaultColor: .summaryBlue),
                    userColor: self.userColor,
                    systemColor: self.systemColor,
                    eCoresColor: self.eCoresColor,
                    pCoresColor: self.pCoresColor
                ))
            case let widget as Tachometer:
                widget.setValue([
                    ColorValue(value.systemLoad, color: self.systemColor),
                    ColorValue(value.userLoad, color: self.userColor)
                ])
            default: break
            }
        }
        
        if self.systemWidgetsUpdatesState {
            SystemWidgetUpdates.shared.update(value, key: "CPU@LoadReader", kinds: [CPU_entry.kind, "UnitedWidget"], defaults: self.userDefaults)
        }
    }

    internal static func pieChartSegments(
        for value: CPU_Load,
        source: String,
        summaryColor: NSColor,
        userColor: NSColor,
        systemColor: NSColor,
        eCoresColor: NSColor,
        pCoresColor: NSColor
    ) -> [ColorValue] {
        switch source {
        case "split":
            return [
                ColorValue(value.userLoad, color: userColor),
                ColorValue(value.systemLoad, color: systemColor)
            ]
        case "eCores":
            return [ColorValue(value.usageECores ?? value.totalUsage, color: summaryColor)]
        case "pCores":
            return [ColorValue(value.usagePCores ?? value.totalUsage, color: summaryColor)]
        default:
            return [ColorValue(value.totalUsage, color: summaryColor)]
        }
    }
}
