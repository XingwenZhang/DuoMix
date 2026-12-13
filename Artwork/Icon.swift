import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    let parts = [16,8,0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: parts + [a])!
}
func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
}
func draw(_ size: Int, destination: URL) {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size)/1024
    ctx.scaleBy(x:scale, y:scale)
    let base = CGMutablePath()
    // Continuous corners, inset to match adjacent macOS application icons.
    for i in 0...720 {
        let t = Double(i) * Double.pi/360
        func edge(_ v:Double) -> Double { 512 + 412 * pow(abs(v), 0.423) * (v < 0 ? -1 : 1) }
        let point = CGPoint(x:edge(cos(t)),y:edge(sin(t)))
        if i == 0 { base.move(to: point) } else { base.addLine(to:point) }
    }
    base.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width:0,height:-13*scale), blur:22*scale, color:rgb(0x131737,0.34))
    ctx.addPath(base)
    ctx.setFillColor(rgb(0x4144EE))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(base)
    ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(0x9755FF), rgb(0x5247F2),rgb(0x1978F9),rgb(0x21CBFA)]),
        start:CGPoint(x:195,y:970),end:CGPoint(x:815,y:37),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    ctx.drawRadialGradient(gradient([rgb(0xBCB8FF,0.4),rgb(0x797BFF,0)]),
        startCenter:CGPoint(x:490,y:965),startRadius:1,endCenter:CGPoint(x:490,y:965),endRadius:635,options:[])
    ctx.addPath(base)
    ctx.setLineWidth(12)
    ctx.setStrokeColor(rgb(0xFFFFFF,0.24))
    ctx.strokePath()
    let small = size < 48
    let heights: [CGFloat] = small ? [174,404,558,370,160] : [142,338,492,284,548,362,160]
    let pitch: CGFloat = small ? 124 : 93
    let w: CGFloat = small ? 76 : 60
    let glyph = CGMutablePath()
    for (i,h) in heights.enumerated() {
        let x = 512+CGFloat(i-heights.count/2)*pitch
        let rect = CGRect(x:x-w/2,y:512-h/2,width:w,height:h)
        glyph.addRoundedRect(in:rect,cornerWidth:w/2,cornerHeight:w/2)
    }
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width:0,height:-8*scale),blur:12*scale,color:rgb(0x101277,0.32))
    ctx.setFillColor(rgb(0xffffff))
    ctx.addPath(glyph)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(glyph)
    ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(0xFFFFFF),rgb(0xFFFFFF),rgb(0xCEF7FF)]),
        start:CGPoint(x:490,y:785),end:CGPoint(x:490,y:235),options:[])
    let dest = CGImageDestinationCreateWithURL(destination as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(dest,ctx.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
}
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16,32,128,256,512] {
    for multiplier in [1,2] {
        let suffix = multiplier == 2 ? "@2x" : ""
        draw(points*multiplier,destination:dir.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
    }
}

// A modern ICNS container stores the PNG representations without re-encoding.
func chunk(_ kind: String, _ payload: Data) -> Data {
    var result = Data(kind.utf8)
    var size = UInt32(payload.count + 8).bigEndian
    withUnsafeBytes(of: &size) { result.append(contentsOf: $0) }
    result.append(payload)
    return result
}
let types = ["icp4","ic11","icp5","ic12","ic07","ic13","ic08","ic14","ic09","ic10"]
var reps = Data()
for (i, points) in [16,32,128,256,512].enumerated() {
    for m in 0...1 {
        let suffix = m == 1 ? "@2x" : ""
        let file = dir.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        reps.append(chunk(types[2*i+m],try Data(contentsOf:file)))
    }
}
try chunk("icns",reps).write(to:URL(fileURLWithPath:CommandLine.arguments[2]),options:.atomic)
