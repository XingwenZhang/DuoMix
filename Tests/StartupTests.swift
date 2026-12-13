import Foundation

// Block the second scan as if macOS had left the permission sheet open.
final class WaitingMixer: Mixer {
    let release = DispatchSemaphore(value: 0)
    var scans = 0
    override func refresh(_ levels: [String: NSNumber], boost: String, enabled: Bool) {
        scans += 1
        if scans == 1 {
            precondition(levels.isEmpty && boost.isEmpty)
        } else {
            precondition(levels["com.tencent.xinWeChat"]?.intValue == 78)
            _ = release.wait(timeout: .now() + 5)
        }
        super.refresh([:], boost: "", enabled: false)
    }
}
@main enum StartupTests {
    static func main() {
        let engine = WaitingMixer()
        let model = Model(mixer: engine)
        model.levels = [weChat: 78]
        model.boost = googleChrome
        model.start()
        let deadline = Date().addingTimeInterval(4)
        while !model.waitingForAudio && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        precondition(model.waitingForAudio)
        precondition(model.devices.count == 2 && model.channels.count >= 3)
        precondition(model.channels.first?.id == weChat && model.levels[weChat] == 78)
        engine.release.signal()
        model.stop()
        print("PASS: hardware and app sliders remain available during a blocked permission request")
    }
}
