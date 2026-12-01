//
//  PieChart.swift
//  Kit
//
//  Created by Serhiy Mytrovtsiy on 30/11/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa

public class PieChart: WidgetWrapper {
    public static func defaultSource(for title: String) -> String {
        switch title {
        case "RAM": return "pressure"
        case "CPU": return "total"
        default: return "total"
        }
    }

    public static func sourceOptions(for title: String) -> [KeyValue_t] {
        switch title {
        case "CPU":
            return [
                KeyValue_t(key: "total", value: "CPU total usage"),
                KeyValue_t(key: "split", value: "CPU split usage"),
                KeyValue_t(key: "eCores", value: "Efficiency cores"),
                KeyValue_t(key: "pCores", value: "Performance cores")
            ]
        case "RAM":
            return [
                KeyValue_t(key: "pressure", value: "Memory pressure"),
                KeyValue_t(key: "total", value: "RAM total usage"),
                KeyValue_t(key: "split", value: "RAM split usage"),
                KeyValue_t(key: "swap", value: "Swap used")
            ]
        default:
            return []
        }
    }

    private var labelState: Bool = false
    private var monochromeState: Bool = false
    public var sourceState: String {
        let fallback = Self.defaultSource(for: self.title)
        let saved = Store.shared.string(key: "\(self.title)_\(self.type.rawValue)_source", defaultValue: fallback)
        let options = Self.sourceOptions(for: self.title)
        return options.contains(where: { $0.key == saved }) ? saved : fallback
    }
    
    private let chart: PieChartView
    private var labelView: NSView? = nil
    
    private let size: CGFloat = Constants.Widget.height - (Constants.Widget.margin.y*2) + (Constants.Widget.margin.x*2)
    
    public init(title: String, config: NSDictionary?, preview: Bool = false) {
        var widgetTitle: String = title
        if config != nil {
            if let titleFromConfig = config!["Title"] as? String {
                widgetTitle = titleFromConfig
            }
        }
        
        let isSummary = widgetTitle == "CPU" || widgetTitle == "RAM"
        self.chart = PieChartView(
            filled: true, animation: false, lineCap: .butt,
            outerBorderColor: isSummary ? NSColor(name: nil) { appearance in
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return dark ? .white.withAlphaComponent(0.50) : .black.withAlphaComponent(0.50)
            } : nil,
            outerBorderWidth: isSummary ? 1.0 : 0,
            outerBorderGap: isSummary ? 1.0 : 0,
            trackColor: isSummary ? .clear : nil
        )

        super.init(.pieChart, title: widgetTitle, frame: CGRect(
            x: Constants.Widget.margin.x,
            y: Constants.Widget.margin.y,
            width: self.size,
            height: Constants.Widget.height - (Constants.Widget.margin.y*2)
        ))
        
        self.canDrawConcurrently = true
        
        if preview {
            if self.title == "CPU" {
                let color = SColor.fromString(
                    Store.shared.string(key: "CPU_userColor", defaultValue: SColor.summaryBlue.key),
                    defaultValue: .summaryBlue
                ).additional as? NSColor
                self.chart.setSegments([ColorValue(0.44, color: color)])
            } else if self.title == "RAM" {
                self.chart.setSegments([ColorValue(0.56, color: SColor.summaryBlue.additional as? NSColor)])
            } else if self.title == "Disk" {
                self.chart.setSegments([
                    ColorValue(0.86, color: NSColor.systemBlue)
                ])
            }
        } else {
            self.labelState = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_label", defaultValue: self.labelState)
            self.monochromeState = Store.shared.bool(key: "\(self.title)_\(self.type.rawValue)_monochrome", defaultValue: self.monochromeState)
        }
        
        self.draw()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func draw() {
        let x: CGFloat = self.labelState ? 8 + Constants.Widget.spacing : 0
        
        self.labelView = WidgetLabelView(self.title, height: self.frame.height)
        self.labelView!.isHidden = !self.labelState
        
        self.addSubview(self.labelView!)
        self.addSubview(self.chart)
        
        let diameter = (self.title == "CPU" || self.title == "RAM") ? min(18, self.frame.height) : self.frame.height
        self.chart.frame = NSRect(x: x + (self.size - diameter) / 2, y: (self.frame.height - diameter) / 2, width: diameter, height: diameter)
        
        self.setFrameSize(NSSize(width: self.size + x, height: self.frame.size.height))
        self.setWidth(self.size + x)
    }
    
    public func setValue(_ list: [ColorValue]) {
        var segments = list
        
        if self.monochromeState {
            for i in 0..<segments.count {
                if let color = segments[i].color {
                    segments[i].color = color.grayscaled()
                }
            }
        }
        
        DispatchQueue.main.async(execute: {
            self.chart.setSegments(segments)
        })
    }
    
    // MARK: - Settings
    
    public override func settings() -> NSView {
        let view = SettingsContainerView()
        var rows: [PreferencesRow] = []

        let options = Self.sourceOptions(for: self.title)
        if !options.isEmpty {
            rows.append(PreferencesRow(localizedString("Pie chart metric"), component: self.selectView(
                action: #selector(self.toggleSource),
                items: options,
                selected: self.sourceState
            )))
        }

        rows.append(contentsOf: [
            PreferencesRow(localizedString("Label"), component: self.switchView(
                action: #selector(self.toggleLabel),
                state: self.labelState
            )),
            PreferencesRow(localizedString("Monochrome accent"), component: self.switchView(
                action: #selector(self.toggleMonochrome),
                state: self.monochromeState
            ))
        ])

        view.addArrangedSubview(PreferencesSection(rows))
        return view
    }

    @objc private func toggleSource(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        let options = Self.sourceOptions(for: self.title)
        guard options.contains(where: { $0.key == key }) else { return }
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_source", value: key)
        NotificationCenter.default.post(name: .pieChartSourceChanged, object: self, userInfo: ["module": self.title])
    }
    
    @objc private func toggleLabel(_ sender: NSControl) {
        self.labelState = controlState(sender)
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_label", value: self.labelState)
        
        let x: CGFloat = self.labelState ? 8 + Constants.Widget.spacing : 0
        self.labelView!.isHidden = !self.labelState
        self.chart.setFrameOrigin(NSPoint(x: x + (self.size - self.chart.frame.width) / 2, y: self.chart.frame.minY))
        self.setWidth(self.labelState ? self.size+x : self.size)
    }
    
    @objc private func toggleMonochrome(_ sender: NSControl) {
        self.monochromeState = controlState(sender)
        Store.shared.set(key: "\(self.title)_\(self.type.rawValue)_monochrome", value: self.monochromeState)
    }
}
