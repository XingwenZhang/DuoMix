import Foundation
@main enum ScaleTests {
    static func main() {
        for limit in [100,600] {
            var last = -1
            for x in 0...1000 {
                let value = Scale.value(CGFloat(x)/1000, limit: limit)
                precondition(value >= last && value <= limit)
                last = value
            }
            precondition(last == limit)
        }
        precondition(Scale.value(0.5, limit:600) == 100)
        precondition(Scale.value(0.5, limit:100) == 50)
        for value in [0,30,54,78,100,130,200,300,400,500,600] {
            precondition(Scale.value(Scale.position(value,limit:600), limit:600) == value)
        }
        print("PASS: hardware and app slider mappings, midpoint and extended gain")
    }
}
