import AppKit
import CoreBluetooth
import CoreGraphics
import Foundation
import os
import ProximityCore

struct ActionSettings: Codable, Equatable {
    var enabled = false
    var name = ""
    var skipLocked = false
}

struct Settings: Codable, Equatable {
    var threshold = -65.0
    var delay = 15.0
    var awayOffset = 3.0
    var returnOffset = 3.0
    var cooldown = 15.0
    var preset = "Balanced"
    var ignoreSuddenLoss = false
    var autoAdjust = false
    var minimum = -85.0
    var maximum = -40.0
    var aggressiveness = 0.5
    var showBand = true
    var scheduleEnabled = false
    var scheduleMode = "Pause actions"
    var scheduleStart = 540
    var scheduleEnd = 1020
    var away = ActionSettings()
    var back = ActionSettings()
}

struct Profile: Codable, Identifiable {
    var id: UUID
    var name: String
    var settings: Settings
    var protected: Bool
}

struct Device: Identifiable {
    let id: UUID
    var name: String
    var signal: Int
    var seen: Date
}

struct SignalPoint: Identifiable {
    let id = UUID()
    let time: Date
    let value: Double
}

final class Monitor: NSObject, ObservableObject, CBCentralManagerDelegate {
    @Published var settings: Settings { didSet { persist() } }
    @Published var profiles: [Profile] { didSet { persist() } }
    @Published var activeProfile: UUID? { didSet { persist() } }
    @Published var devices: [Device] = []
    @Published var selected: UUID? { didSet { UserDefaults.standard.set(selected?.uuidString, forKey: "device"); reset(); updateScan() } }
    @Published var bluetooth = "Starting Bluetooth"
    private(set) var presence: Presence = .unknown
    private(set) var filtered: Double?
    private(set) var history: [SignalPoint] = []
    @Published var feedback = ""
    private(set) var learningCount = 0
    private(set) var effectiveThreshold: Double = -65
    @Published var showSettings = false
    private var central: CBCentralManager!
    private var engine = PresenceEngine()
    private var signalFilter = SignalFilter()
    private var lastSeen: Date?
    private var lastUpdate: Date?
    private var samples: [Double] = []
    private var actionCooldown = ActionCooldown()
    private var timer: Timer?
    private var scanAllowsDuplicates: Bool?
    private var sleeping = false
    private var isVisible = false
    private var discoveredDevices: [UUID: Device] = [:]
    private var devicesChanged = false
    private var lastSignalLog: Date?
    private let logger = Logger(subsystem: "local.nearbyactions.app", category: "Bluetooth")

    override init() {
        let defaults = UserDefaults.standard
        settings = defaults.data(forKey: "settings").flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
        profiles = defaults.data(forKey: "profiles").flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
        activeProfile = defaults.string(forKey: "profile").flatMap(UUID.init(uuidString:))
        selected = defaults.string(forKey: "device").flatMap(UUID.init(uuidString:))
        super.init()
        if profiles.isEmpty {
            let profile = Profile(id: UUID(), name: "Default", settings: settings, protected: true)
            profiles = [profile]
            activeProfile = profile.id
        }
        central = CBCentralManager(delegate: self, queue: .main)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    private func persist() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: "settings") }
        if let data = try? JSONEncoder().encode(profiles) { defaults.set(data, forKey: "profiles") }
        defaults.set(activeProfile?.uuidString, forKey: "profile")
    }

    @objc private func willSleep() { sleeping = true; reset(preservePresence: true); updateScan() }
    @objc private func didWake() { sleeping = false; reset(preservePresence: true); updateScan() }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            if selected == nil { discoveredDevices.removeAll() }
            devices = Array(discoveredDevices.values)
            devicesChanged = false
        }
        updateScan()
    }

    private func updateScan() {
        guard let central else { return }
        let shouldScan = ScanPolicy.shouldScan(isPoweredOn: central.state == .poweredOn, isSleeping: sleeping, isVisible: isVisible, hasSelection: selected != nil)
        let allowDuplicates = ScanPolicy.allowDuplicates(hasSelection: selected != nil)
        if shouldScan {
            if !central.isScanning || scanAllowsDuplicates != allowDuplicates {
                central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: allowDuplicates])
                scanAllowsDuplicates = allowDuplicates
                logger.notice("Scanning started, selected: \(self.selected != nil), duplicates: \(allowDuplicates)")
            }
            if timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
                timer?.tolerance = 0.2
            }
        } else {
            if central.isScanning { central.stopScan() }
            scanAllowsDuplicates = nil
            timer?.invalidate()
            timer = nil
        }
    }

    func reset(preservePresence: Bool = false) {
        if isVisible { objectWillChange.send() }
        if preservePresence { engine.cancelPending() } else { engine.reset() }
        signalFilter.reset(); actionCooldown.cancelPending(); presence = engine.presence; filtered = nil; lastSeen = nil; lastUpdate = nil
        lastSignalLog = nil
        samples = []; learningCount = 0; history = []
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        logger.notice("Bluetooth state: \(central.state.rawValue), authorization: \(CBCentralManager.authorization.rawValue)")
        switch central.state {
        case .poweredOn:
            bluetooth = "Bluetooth on"
            updateScan()
        case .poweredOff: bluetooth = "Bluetooth is off"; reset(preservePresence: true); updateScan()
        case .unauthorized: bluetooth = "Bluetooth access denied"; reset(preservePresence: true); updateScan()
        case .unsupported: bluetooth = "Bluetooth is unsupported"; reset(preservePresence: true); updateScan()
        default: bluetooth = "Bluetooth unavailable"; reset(preservePresence: true); updateScan()
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let isSelected = selected == peripheral.identifier
        guard ScanPolicy.shouldProcess(isVisible: isVisible, isSelected: isSelected) else { return }
        let raw = RSSI.intValue
        guard raw < 0, raw >= -127 else { return }
        let now = Date()
        let advertisedName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? peripheral.name.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let existingName = discoveredDevices[peripheral.identifier]?.name
        if let name = advertisedName ?? existingName {
            let device = Device(id: peripheral.identifier, name: name, signal: raw, seen: now)
            discoveredDevices[device.id] = device
            devicesChanged = true
        }
        if isSelected && !sleeping {
            if lastSignalLog.map({ now.timeIntervalSince($0) >= 30 }) ?? true {
                logger.notice("Selected device signal: \(raw) dBm, presence: \(self.presence.rawValue, privacy: .public)")
                lastSignalLog = now
            }
            lastSeen = now
            if lastUpdate.map({ now.timeIntervalSince($0) >= 1 }) ?? true { ingest(Double(raw), now: now) }
        }
    }

    private func ingest(_ raw: Double, now: Date) {
        if isVisible { objectWillChange.send() }
        let noise: Double = settings.preset == "Responsive" ? 4 : settings.preset == "Stable" ? 25 : 10
        let value = signalFilter.update(raw, noise: noise, now: now)
        filtered = value; lastUpdate = now
        history.append(SignalPoint(time: now, value: value))
        history.removeAll { now.timeIntervalSince($0.time) > 40 }
        if settings.autoAdjust && (samples.count < 20 || presence == .present) {
            samples.append(value)
            let limit = Int(40 + settings.aggressiveness * 160)
            if samples.count > limit { samples.removeFirst(samples.count - limit) }
        }
        learningCount = min(samples.count, 20)
        effectiveThreshold = settings.threshold
        if settings.autoAdjust && samples.count >= 20 {
            let sorted = samples.sorted()
            let index = Int(Double(sorted.count - 1) * (0.1 + settings.aggressiveness * 0.2))
            effectiveThreshold = min(settings.maximum, max(settings.minimum, sorted[index] - 8))
        }
        evaluate(value, now: now)
    }

    private func evaluate(_ signal: Double, now: Date) {
        let event = engine.update(signal: signal, threshold: effectiveThreshold, awayOffset: settings.awayOffset, returnOffset: settings.returnOffset, delay: settings.delay, now: now)
        if presence != engine.presence {
            if isVisible { objectWillChange.send() }
            presence = engine.presence
        }
        if let event {
            logger.notice("Presence changed: \(event.rawValue, privacy: .public), signal: \(signal), threshold: \(self.effectiveThreshold)")
            actionCooldown.cancelPending()
            trigger(event, now: now)
        }
    }

    private func tick() {
        let now = Date()
        let stale = selected == nil ? [] : discoveredDevices.values.filter { now.timeIntervalSince($0.seen) > 60 && $0.id != selected }.map(\.id)
        if !stale.isEmpty {
            for id in stale { discoveredDevices.removeValue(forKey: id) }
            devicesChanged = true
        }
        if isVisible && devicesChanged {
            devices = Array(discoveredDevices.values)
            devicesChanged = false
        }
        guard !sleeping, central.state == .poweredOn, let seen = lastSeen, let value = filtered else { return }
        let age = now.timeIntervalSince(seen)
        if age > 60 {
            if settings.ignoreSuddenLoss && value > effectiveThreshold - settings.awayOffset { reset(); return }
            evaluate(-110, now: now)
        } else if age <= 10 { evaluate(value, now: now) }
        else { engine.cancelPending() }
        if (presence == .away || age <= 10), let event = actionCooldown.ready(currentPresence: presence, now: now, cooldown: settings.cooldown) {
            trigger(event, now: now)
        }
    }

    private func scheduleAllows(_ now: Date) -> Bool {
        guard settings.scheduleEnabled else { return true }
        let components = Calendar.current.dateComponents([.hour, .minute], from: now)
        let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        let inside = settings.scheduleStart <= settings.scheduleEnd ? minute >= settings.scheduleStart && minute < settings.scheduleEnd : minute >= settings.scheduleStart || minute < settings.scheduleEnd
        return settings.scheduleMode == "Allow actions" ? inside : !inside
    }

    private func trigger(_ event: Presence, now: Date) {
        let action = event == .away ? settings.away : settings.back
        guard action.enabled else { feedback = "Shortcut skipped: action is disabled"; logger.notice("Shortcut skipped: action disabled"); return }
        guard !action.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { feedback = "Shortcut skipped: no shortcut name"; logger.notice("Shortcut skipped: no name"); return }
        guard scheduleAllows(now) else { feedback = "Shortcut skipped: outside schedule"; logger.notice("Shortcut skipped: schedule"); return }
        guard actionCooldown.request(event, now: now, cooldown: settings.cooldown) else {
            feedback = "Shortcut waiting for cooldown"
            logger.notice("Shortcut deferred: cooldown")
            return
        }
        if action.skipLocked {
            guard let session = CGSessionCopyCurrentDictionary() as? [String: Any], let locked = session["CGSSessionScreenIsLocked"] as? Bool else {
                feedback = "Shortcut skipped: screen lock state is unknown"
                logger.notice("Shortcut skipped: lock state unknown")
                return
            }
            guard !locked else {
                feedback = "Shortcut skipped: screen is locked"
                logger.notice("Shortcut skipped: screen locked")
                return
            }
        }
        actionCooldown.record(event, now: now)
        runShortcut(action.name)
    }

    func runShortcut(_ name: String) {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { feedback = "Enter a shortcut name"; return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] process in
            DispatchQueue.main.async {
                self?.logger.notice("Shortcut finished with status: \(process.terminationStatus)")
                self?.feedback = process.terminationStatus == 0 ? "Shortcut completed: \(name)" : "Shortcut failed: \(name)"
            }
        }
        do { try process.run(); logger.notice("Shortcut started"); feedback = "Running: \(name)" } catch { logger.error("Could not start shortcut: \(error.localizedDescription)"); feedback = "Could not run shortcut: \(error.localizedDescription)" }
    }

    var profileName: String {
        guard let profile = profiles.first(where: { $0.id == activeProfile }) else { return "Custom" }
        return profile.settings == settings ? profile.name : "\(profile.name) (modified)"
    }
    func apply(_ profile: Profile) { settings = profile.settings; activeProfile = profile.id; reset() }
    func saveProfile() { if let index = profiles.firstIndex(where: { $0.id == activeProfile }) { profiles[index].settings = settings } }
    func addProfile(_ name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let profile = Profile(id: UUID(), name: clean, settings: settings, protected: false)
        profiles.append(profile); activeProfile = profile.id
    }
    func duplicate(_ profile: Profile) {
        let copy = Profile(id: UUID(), name: profile.name + " Copy", settings: profile.settings, protected: false)
        profiles.append(copy)
    }
}