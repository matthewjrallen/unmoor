import AppKit
import CoreGraphics

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}
func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}
func paint(_ size: Int, name: String) throws {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let plate = rounded(92, 92, 840, 840, 193)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -11), blur: 22, color: color(0.0, 0.04, 0.1, 0.38))
    c.setFillColor(color(0.04, 0.12, 0.18)); c.addPath(plate); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(plate); c.clip()
    let gradient = CGGradient(colorsSpace: colorSpace,
                              colors: [color(0.12, 0.31, 0.37), color(0.039, 0.115, 0.182)] as CFArray,
                              locations: [0, 1])!
    c.drawLinearGradient(gradient, start: CGPoint(x: 145, y: 930), end: CGPoint(x: 738, y: 160),
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
    c.setLineWidth(5)
    c.setStrokeColor(color(0.64, 0.90, 0.90, 0.19))
    c.addPath(rounded(96, 96, 832, 832, 189)); c.strokePath()

    let light = color(0.83, 0.96, 0.93)
    let teal = color(0.35, 0.79, 0.73)
    let triangle = CGMutablePath()
    triangle.move(to: CGPoint(x: 496, y: 735))
    triangle.addLine(to: CGPoint(x: 302, y: 490))
    triangle.addLine(to: CGPoint(x: 690, y: 490))
    triangle.closeSubpath()
    c.setLineJoin(.round)
    c.setLineWidth(35)
    c.setStrokeColor(light); c.setFillColor(light)
    c.addPath(triangle); c.drawPath(using: .fillStroke)
    c.setFillColor(teal)
    c.addPath(rounded(275, 309, 442, 116, 40)); c.fillPath()
    c.setFillColor(color(0.08, 0.25, 0.30))
    c.addPath(rounded(326, 354, 224, 24, 12)); c.fillPath()
    c.setFillColor(light)
    c.fillEllipse(in: CGRect(x: 622, y: 349, width: 33, height: 33))
    let sparkle = CGMutablePath()
    let x: CGFloat = 737, y: CGFloat = 692
    sparkle.move(to: CGPoint(x: x, y: y + 66))
    sparkle.addQuadCurve(to: CGPoint(x: x + 66, y: y), control: CGPoint(x: x + 10, y: y + 11))
    sparkle.addQuadCurve(to: CGPoint(x: x, y: y - 66), control: CGPoint(x: x + 10, y: y - 11))
    sparkle.addQuadCurve(to: CGPoint(x: x - 66, y: y), control: CGPoint(x: x - 10, y: y - 11))
    sparkle.addQuadCurve(to: CGPoint(x: x, y: y + 66), control: CGPoint(x: x - 10, y: y + 11))
    c.setFillColor(teal); c.addPath(sparkle); c.fillPath()

    let image = NSBitmapImageRep(cgImage: c.makeImage()!)
    try image.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
}

for base in [16, 32, 128, 256, 512] {
    try paint(base, name: "icon_\(base)x\(base).png")
    try paint(base * 2, name: "icon_\(base)x\(base)@2x.png")
}
