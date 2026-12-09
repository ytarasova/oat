// Draws Oat's app icon: a white bowl on the app's sky, with three grains in the macro colours.
// Usage: swift tools/make_icon.swift <output.png>. `make icon` runs it.
// The colours are DESIGN.md's sky-top, sky-bottom, protein, carbs and fibre.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
func colour(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
// No alpha channel: the App Store refuses an icon that has one.
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!

let sky = CGGradient(colorsSpace: space, colors: [colour(0x5E9BD6), colour(0xDCE9F5)] as CFArray, locations: [0, 1])!
context.drawLinearGradient(sky, start: CGPoint(x: 0, y: size), end: .zero, options: [])

// The bowl: the lower half of a circle. The origin is bottom-left, so angles pi to 2*pi pass through the bottom.
context.setShadow(offset: CGSize(width: 0, height: -24), blur: 60, color: CGColor(red: 0.06, green: 0.11, blue: 0.18, alpha: 0.22))
context.setFillColor(colour(0xFFFFFF))
context.addArc(center: CGPoint(x: 512, y: 500), radius: 300, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
context.closePath()
context.fillPath()
context.setShadow(offset: .zero, blur: 0, color: nil)

for (x, y, hex) in [(382, 628, 0xA8D672), (512, 700, 0xF2B36B), (642, 628, 0xC3A6E8)] as [(Int, Int, UInt32)] {
    context.setFillColor(colour(hex))
    context.fillEllipse(in: CGRect(x: x - 52, y: y - 52, width: 104, height: 104))
}

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let png = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(png, context.makeImage()!, nil)
precondition(CGImageDestinationFinalize(png), "could not write \(url.path)")
