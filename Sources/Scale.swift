import Foundation

// The left half preserves linear attenuation. Equal distances on the right
// add equal decibels, with a small detent at unity.
enum Scale {
    static func position(_ value: Int, limit: Int) -> CGFloat {
        let amplitude = Double(value) / 100
        if limit == 100 { return CGFloat(amplitude) }
        if value <= 100 { return CGFloat(amplitude/2) }
        let range = log(Double(limit)/100)
        return CGFloat(0.5 + 0.5 * log(amplitude) / range)
    }
    static func value(_ fraction: CGFloat, limit: Int) -> Int {
        let t = Double(fraction)
        if limit == 100 { return Int((100*t).rounded()) }
        if abs(t-0.5) <= 0.012 { return 100 }
        if t < 0.5 { return Int((200*t).rounded()) }
        return Int((100 * pow(Double(limit)/100, 2*t-1)).rounded())
    }
}
