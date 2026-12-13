import AppKit
import SwiftUI

let weChat = "com.tencent.xinWeChat"
let googleChrome = "com.google.Chrome"

struct Channel: Identifiable {
    let id: String
    var title: String
    var icon: NSImage?
    var status: String
    var failed: Bool
    var effective: Int
    var active: Bool
}

final class Model: ObservableObject {
    @Published var devices: [Device] = []
    @Published var channels: [Channel] = []
    @Published var enabled = true
    @Published var calling = false
    @Published var error = ""
    @Published var alertVolume = -1
    @Published var levels = UserDefaults.standard.dictionary(forKey: "levels") as? [String:Int] ?? [:]
    @Published var boost = UserDefaults.standard.string(forKey: "boost") ?? ""
    private var unmute: [String:Int] = [:]
    private let mixer: Mixer
    init(mixer: Mixer = Mixer()) { self.mixer = mixer }
    private var needsInventory = true
    private var scanStarted = Date.distantPast
    @Published var waitingForAudio = false
    private let audioQueue = DispatchQueue(label: "local.duomix.engine", qos: .userInitiated)
    private var busy = false
    private var pending = false
    private var revision = 0
    private var timer: Timer?
    private var iconCache: [String:NSImage] = [:]
    private var edited = Date.distantPast
    private var lastAlertCheck = Date.distantPast
    private let getAlert = NSAppleScript(source: "return alert volume of (get volume settings)")

    func start() {
        refresh()
        let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    func stop() {
        timer?.invalidate()
        // A system permission sheet may be blocking AudioDeviceStart. Private
        // routes are released by macOS at exit even if the prompt stays open.
        let finished = DispatchSemaphore(value: 0)
        audioQueue.async { [mixer] in mixer.stop(); finished.signal() }
        _ = finished.wait(timeout: .now() + 0.4)
    }
    func refresh() {
        if busy {
            pending = true
            if Date().timeIntervalSince(scanStarted) > 2 { waitingForAudio = true }
            return
        }
        if let app = NSApp, Date().timeIntervalSince(lastAlertCheck) > 4 && (app.isActive || lastAlertCheck == .distantPast) {
            lastAlertCheck = Date()
            var err: NSDictionary?
            if let result = getAlert?.executeAndReturnError(&err), err == nil, result.descriptorType == typeSInt32 ||
                (err == nil && result.descriptorType == typeSInt16) {
                alertVolume = Int(result.int32Value)
            }
        }
        busy = true
        scanStarted = Date()
        // Publish hardware and every track before attempting the saved mix.
        // Unity gain and no compensation guarantee that inventory opens no taps.
        let inventory = needsInventory
        let values = inventory ? [:] : levels.mapValues { NSNumber(value: $0) }
        let current = revision
        audioQueue.async { [self, boost, enabled] in
            mixer.refresh(values, boost: inventory ? "" : boost, enabled: enabled)
            let snapshot = mixer.tracks, hardware = [mixer.output, mixer.input], call = mixer.calling
            DispatchQueue.main.async { [self] in
                busy = false
                waitingForAudio = false
                if current == revision {
                    if inventory { needsInventory = false; pending = true }
                    calling = call
                    if Date().timeIntervalSince(edited) > 0.4 { devices = hardware }
                    var rows = snapshot.map { track -> Channel in
                        if !track.path.isEmpty && iconCache[track.path] == nil {
                            let image = NSWorkspace.shared.icon(forFile: track.path)
                            image.size = NSSize(width: 40, height: 40)
                            iconCache[track.path] = image
                        }
                        let connecting = inventory && enabled && track.playing &&
                            (levels[track.key] != nil || (call && boost == track.key))
                        return Channel(id: track.key, title: track.name, icon: iconCache[track.path],
                                       status: connecting ? "正在连接" : track.status, failed: track.failed,
                                       effective: track.effective, active: track.playing)
                    }
                    // Keep recently adjusted apps accessible while paused.
                    let old = channels.filter { row in
                        !rows.contains { $0.id == row.id } && (levels[row.id] != nil || boost == row.id)
                    }
                    for var row in old {
                        row.active = false
                        row.failed = false
                        row.status = "等待播放"
                        rows.append(row)
                    }
                    channels = rows
                }
                if pending { pending = false; refresh() }
            }
        }
    }
    private func changed() {
        revision += 1
        UserDefaults.standard.set(levels, forKey: "levels")
        UserDefaults.standard.set(boost, forKey: "boost")
        error = ""
        refresh()
    }
    func set(_ id: String, _ value: Int) {
        if value == 0, let previous = levels[id], previous > 0 { unmute[id] = previous }
        levels[id] = value == 100 ? nil : value
        changed()
    }
    func mute(_ id: String) {
        set(id, levels[id] == 0 ? (unmute[id] ?? 100) : 0)
    }
    func setBoost(_ id: String) { boost = id; changed() }
    func toggle() { enabled.toggle(); changed() }
    func reset() {
        levels = [:]
        unmute = [:]
        boost = ""
        changed()
    }
    func retry() {
        audioQueue.async { [self] in mixer.stop() }
        changed()
    }
    func adjustDevice(_ index: Int, _ value: Int = -1, mute: Int = -1) {
        let dev = devices[index]
        let identifier = dev.identifier
        if value >= 0 { dev.volume = value }
        if mute >= 0 { dev.muted = mute }
        objectWillChange.send()
        edited = Date()
        error = ""
        audioQueue.async { [self] in
            if !mixer.setDevice(identifier, input: index == 1, volume: value, mute: mute) {
                DispatchQueue.main.async { self.error = "设备拒绝了调节请求，请检查声音设置。" }
            }
        }
    }
    func setAlert(_ value: Int) {
        var err: NSDictionary?
        NSAppleScript(source: "set volume alert volume \(value)")?.executeAndReturnError(&err)
        if err == nil { alertVolume = value; error = "" }
        else { error = "请在系统声音设置中调节提示音。" }
        lastAlertCheck = Date()
    }
}
