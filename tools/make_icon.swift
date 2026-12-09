// Draws Oat's app icon: the letter O as a ring of four arcs in the macro colours, on a white disc, on the app's sky.
// Usage: swift tools/make_icon.swift <output.png>. `make icon` runs it.
// The arc colours are DESIGN.md's protein, carbs, fat and fibre, deepened so each stands clear of white.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024.0
func colour(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
// No alpha channel: the App Store refuses an icon that has one.
let context = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let centre = CGPoint(x: size / 2, y: size / 2)

// Sky: deeper than the app's own, so the white disc has something to sit on. The origin is bottom-left.
let sky = CGGradient(colorsSpace: space, colors: [colour(0x2F6FBF), colour(0x7FB8EC), colour(0xCFE6FA)] as CFArray, locations: [0, 0.6, 1])!
context.drawLinearGradient(sky, start: CGPoint(x: 0, y: size), end: CGPoint(x: size * 0.25, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

// A soft glow behind the disc, like light through cloud.
let glow = CGGradient(colorsSpace: space, colors: [colour(0xFFFFFF, alpha: 0.55), colour(0xFFFFFF, alpha: 0)] as CFArray, locations: [0, 1])!
context.drawRadialGradient(glow, startCenter: centre, startRadius: 300, endCenter: centre, endRadius: 520, options: [])

// The disc.
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -28), blur: 70, color: colour(0x0F1B2D, alpha: 0.28))
context.setFillColor(colour(0xFFFFFF))
context.fillEllipse(in: CGRect(x: centre.x - 352, y: centre.y - 352, width: 704, height: 704))
context.restoreGState()
let sheen = CGGradient(colorsSpace: space, colors: [colour(0xFFFFFF), colour(0xEAF3FC)] as CFArray, locations: [0, 1])!
context.saveGState()
context.addEllipse(in: CGRect(x: centre.x - 352, y: centre.y - 352, width: 704, height: 704))
context.clip()
context.drawLinearGradient(sheen, start: CGPoint(x: 0, y: centre.y + 352), end: CGPoint(x: 0, y: centre.y - 352), options: [])
context.restoreGState()

// The O: four arcs with round ends and a gap between, starting at the top and running clockwise.
// Lengths differ, as a day's nutrients do.
let arcs: [(UInt32, Double)] = [(0x7DBE3C, 0.34), (0xF0A040, 0.26), (0x4A90DE, 0.22), (0xA57FE0, 0.18)]
// The round ends reach half a line width past each arc, so the gap must be wider than one line width of the circle.
let radius = 214.0, width = 80.0, gap = 0.1
context.setLineWidth(width)
context.setLineCap(.round)
var turn = 0.0
for (hex, share) in arcs {
    // Angles run anticlockwise from the right; a quarter turn is the top, and subtracting moves clockwise.
    let start = .pi / 2 - (turn + gap / 2) * 2 * .pi, end = .pi / 2 - (turn + share - gap / 2) * 2 * .pi
    context.setStrokeColor(colour(hex))
    context.addArc(center: centre, radius: radius, startAngle: start, endAngle: end, clockwise: true)
    context.strokePath()
    turn += share
}

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let png = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(png, context.makeImage()!, nil)
precondition(CGImageDestinationFinalize(png), "could not write \(url.path)")
