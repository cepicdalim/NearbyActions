import AppKit
import SwiftUI
import ServiceManagement
import ProximityCore

struct MainView: View {
    @ObservedObject var monitor: Monitor
    @State private var expanded = true
    @State private var manualDelay = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(monitor.presence == .present ? Color.green : monitor.presence == .away ? Color.red : Color.orange).frame(width: 9, height: 9)
                VStack(alignment: .leading) {
                    Text(monitor.devices.first(where: { $0.id == monitor.selected })?.name ?? (monitor.selected == nil ? "Select a device" : "Selected device")).font(.headline)
                    Text(monitor.selected == nil || monitor.bluetooth != "Bluetooth on" ? monitor.bluetooth : monitor.filtered == nil || monitor.presence == .unknown ? "Waiting for signal" : monitor.presence == .present ? "Device is nearby" : "Device is away").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let signal = monitor.filtered { Text("\(Int(signal)) dBm").monospacedDigit().foregroundStyle(.secondary) }
            }
            SignalGraph(monitor: monitor).frame(height: 110)
            Button { expanded.toggle() } label: {
                HStack { Text("Device List").font(.headline); Spacer(); Image(systemName: expanded ? "chevron.up" : "chevron.down") }
            }.buttonStyle(.plain)
            if expanded {
                ScrollView {
                    VStack(spacing: 0) {
                        if monitor.devices.isEmpty { Text("\(monitor.bluetooth). No named devices found.").foregroundStyle(.secondary).padding() }
                        ForEach(monitor.devices.sorted { $0.signal == $1.signal ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending : $0.signal > $1.signal }) { device in
                            Button { monitor.selected = monitor.selected == device.id ? nil : device.id } label: {
                                HStack { Image(systemName: monitor.selected == device.id ? "checkmark.circle.fill" : "circle"); Text(device.name).lineLimit(1); Spacer(); Text("\(device.signal) dBm").foregroundStyle(.secondary).monospacedDigit() }.padding(.vertical, 5).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(height: 120)
            }
            Divider()
            HStack {
                Text("Settings Profile").font(.headline); Spacer()
                Menu(monitor.profileName) { ForEach(monitor.profiles) { profile in Button(profile.name) { monitor.apply(profile) } } }
            }
            HStack { Text(monitor.settings.autoAdjust ? "Aggressiveness" : "Threshold"); Spacer(); Text(monitor.settings.autoAdjust && monitor.learningCount < 20 ? "Learning \(monitor.learningCount)/20" : "\(Int(monitor.settings.autoAdjust ? monitor.effectiveThreshold : monitor.settings.threshold)) dBm").foregroundStyle(.secondary) }
            if monitor.settings.autoAdjust { Slider(value: $monitor.settings.aggressiveness, in: 0...1) } else { Slider(value: $monitor.settings.threshold, in: -100 ... -30, step: 1) }
            HStack {
                Text("Action delay"); Spacer()
                if manualDelay { TextField("Seconds", value: $monitor.settings.delay, format: .number).frame(width: 70) } else { Text("\(Int(monitor.settings.delay)) sec").foregroundStyle(.secondary) }
                Button { manualDelay.toggle(); monitor.settings.delay = min(10800, max(1, monitor.settings.delay)) } label: { Image(systemName: manualDelay ? "slider.horizontal.3" : "number") }.help("Toggle custom delay")
            }
            if !manualDelay { Slider(value: $monitor.settings.delay, in: 1...90, step: 1) }
            Divider()
            HStack {
                Button { monitor.showSettings.toggle() } label: { Image(systemName: "gearshape") }.help("Settings")
                if !monitor.feedback.isEmpty { Text(monitor.feedback).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(); Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }.padding(16).frame(width: 360)
            .onChange(of: monitor.settings.delay) { _, value in
                if !value.isFinite || value < 1 || value > 10800 { monitor.settings.delay = value.isFinite ? min(10800, max(1, value)) : 15 }
            }
            .sheet(isPresented: $monitor.showSettings) { SettingsView(monitor: monitor) }
    }
}

struct SignalGraph: View {
    @ObservedObject var monitor: Monitor
    var body: some View {
        Canvas { context, size in
            let threshold = monitor.settings.autoAdjust ? monitor.effectiveThreshold : monitor.settings.threshold
            func y(_ value: Double) -> CGFloat { size.height * CGFloat(min(1, max(0, (-30 - value) / 80))) }
            if monitor.settings.showBand {
                let top = y(threshold + monitor.settings.returnOffset), bottom = y(threshold - monitor.settings.awayOffset)
                context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: max(0, bottom - top))), with: .color(.orange.opacity(0.08)))
            }
            var line = Path(); line.move(to: CGPoint(x: 0, y: y(threshold))); line.addLine(to: CGPoint(x: size.width, y: y(threshold)))
            context.stroke(line, with: .color(.orange), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            let now = Date()
            var signal = Path()
            for (index, point) in monitor.history.enumerated() {
                let x = size.width * CGFloat(1 - min(40, max(0, now.timeIntervalSince(point.time))) / 40)
                if index == 0 { signal.move(to: CGPoint(x: x, y: y(point.value))) } else { signal.addLine(to: CGPoint(x: x, y: y(point.value))) }
            }
            context.stroke(signal, with: .color(.blue), lineWidth: 2)
        }.background(Color.primary.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius: 4)).accessibilityLabel("Signal strength graph")
    }
}

struct SettingsView: View {
    @ObservedObject var monitor: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var newProfile = ""
    @State private var login = SMAppService.mainApp.status == .enabled
    var body: some View {
        VStack {
            HStack { Text("Settings").font(.title2.bold()); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }.padding([.top, .horizontal])
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle("Launch at Login", isOn: $login).onChange(of: login) { _, enabled in
                        do { if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { monitor.feedback = error.localizedDescription; login = SMAppService.mainApp.status == .enabled }
                    }
                    Divider(); Text("Shortcut Actions").font(.headline)
                    action("Device Went Away", action: $monitor.settings.away)
                    action("Device Is Back", action: $monitor.settings.back)
                    Toggle("Ignore Sudden Signal Loss", isOn: $monitor.settings.ignoreSuddenLoss)
                    Divider(); Text("Advanced Settings").font(.headline)
                    Picker("Detection mode", selection: $monitor.settings.preset) { ForEach(["Responsive", "Balanced", "Stable"], id: \.self) { Text($0) } }
                    Toggle("Auto-adjust threshold", isOn: $monitor.settings.autoAdjust).onChange(of: monitor.settings.autoAdjust) { _, _ in monitor.reset() }
                    if monitor.settings.autoAdjust {
                        settingSlider("Minimum threshold", value: $monitor.settings.minimum, range: -85 ... -45, suffix: " dBm")
                        settingSlider("Maximum threshold", value: $monitor.settings.maximum, range: -80 ... -30, suffix: " dBm")
                    }
                    settingSlider("Away threshold offset", value: $monitor.settings.awayOffset, range: 0...15, suffix: " dBm")
                    settingSlider("Return threshold offset", value: $monitor.settings.returnOffset, range: 0...15, suffix: " dBm")
                    Toggle("Show hysteresis zone", isOn: $monitor.settings.showBand)
                    settingSlider("Shortcut cooldown", value: $monitor.settings.cooldown, range: 1...180, suffix: " sec")
                    Toggle("Enable schedule", isOn: $monitor.settings.scheduleEnabled)
                    if monitor.settings.scheduleEnabled {
                        Picker("Mode", selection: $monitor.settings.scheduleMode) { Text("Pause actions").tag("Pause actions"); Text("Allow actions").tag("Allow actions") }
                        timePicker("Start", minutes: $monitor.settings.scheduleStart)
                        timePicker("End", minutes: $monitor.settings.scheduleEnd)
                    }
                    Divider(); Text("Settings Profiles").font(.headline)
                    ForEach(monitor.profiles) { profile in
                        HStack {
                            Text(profile.name); Spacer()
                            if profile.id == monitor.activeProfile { Button("Save") { monitor.saveProfile() } }
                            Button("Apply") { monitor.apply(profile) }
                            Menu {
                                Button("Duplicate") { monitor.duplicate(profile) }
                                if !profile.protected { Button("Delete", role: .destructive) { monitor.profiles.removeAll { $0.id == profile.id }; if monitor.activeProfile == profile.id { monitor.activeProfile = nil } } }
                            } label: { Image(systemName: "ellipsis") }
                        }
                    }
                    HStack { TextField("New profile name", text: $newProfile); Button("Create") { monitor.addProfile(newProfile); newProfile = "" }.disabled(newProfile.trimmingCharacters(in: .whitespaces).isEmpty) }
                    if !monitor.feedback.isEmpty { Text(monitor.feedback).font(.caption).foregroundStyle(.secondary) }
                }.padding()
            }
        }.frame(width: 480, height: 650)
            .onChange(of: monitor.settings.minimum) { _, value in if value > monitor.settings.maximum - 5 { monitor.settings.maximum = value + 5 } }
            .onChange(of: monitor.settings.maximum) { _, value in if value < monitor.settings.minimum + 5 { monitor.settings.minimum = value - 5 } }
    }
    func action(_ title: String, action: Binding<ActionSettings>) -> some View {
        VStack(alignment: .leading) {
            Toggle(title, isOn: action.enabled)
            HStack { TextField("Shortcut name", text: action.name); Button { monitor.runShortcut(action.wrappedValue.name) } label: { Image(systemName: "play.fill") }.help("Run shortcut") }
            Toggle("Skip when screen is locked", isOn: action.skipLocked).font(.caption)
        }
    }
    func settingSlider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String) -> some View {
        VStack { HStack { Text(label); Spacer(); Text("\(Int(value.wrappedValue))\(suffix)").foregroundStyle(.secondary) }; Slider(value: value, in: range, step: 1) }
    }
    func timePicker(_ label: String, minutes: Binding<Int>) -> some View {
        let date = Binding<Date>(get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(minutes.wrappedValue) * 60) }, set: { date in let c = Calendar.current.dateComponents([.hour, .minute], from: date); minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) })
        return DatePicker(label, selection: date, displayedComponents: .hourAndMinute)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var status: NSStatusItem!
    private var popover: NSPopover!
    private var monitor: Monitor!
    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor = Monitor()
        popover = NSPopover(); popover.behavior = .transient; popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: MainView(monitor: monitor))
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: "Nearby Actions")
        status.button?.target = self; status.button?.action = #selector(toggle)
    }
    @objc private func toggle() {
        if popover.isShown { popover.performClose(nil) } else if let button = status.button { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY); NSApp.activate(ignoringOtherApps: true) }
    }
    func popoverWillShow(_ notification: Notification) { monitor.setVisible(true) }
    func popoverDidClose(_ notification: Notification) { monitor.setVisible(false) }
}