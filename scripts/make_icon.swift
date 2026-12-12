#!/usr/bin/env swift
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Generates Resources/AppIcon.icns from vector-ish CoreGraphics artwork.

let masterSize = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func roundedPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

guard let context = CGContext(
    data: nil, width: masterSize, height: masterSize,
    bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { fatalError("context") }

let canvas = CGRect(x: 0, y: 0, width: masterSize, height: masterSize)
context.interpolationQuality = .high
context.setAllowsAntialiasing(true)

// Outer squircle with a small transparent margin, macOS style.
let inset: CGFloat = 52
let outerRect = canvas.insetBy(dx: inset, dy: inset)
let outer = roundedPath(outerRect, radius: 205)
context.saveGState()
context.addPath(outer)
context.clip()
let gradient = CGGradient(
    colorsSpace: colorSpace,
    colors: [color(0x37A4FF), color(0x5C6CFF), color(0x9A5CFF)] as CFArray,
    locations: [0, 0.52, 1]
)!
context.drawLinearGradient(
    gradient,
    start: CGPoint(x: outerRect.minX, y: outerRect.maxY),
    end: CGPoint(x: outerRect.maxX, y: outerRect.minY),
    options: []
)

// Soft highlight.
let highlight = CGGradient(
    colorsSpace: colorSpace,
    colors: [CGColor(red: 1, green: 1, blue: 1, alpha: 0.38), CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
    locations: [0, 1]
)!
context.drawRadialGradient(
    highlight,
    startCenter: CGPoint(x: outerRect.minX + 260, y: outerRect.maxY - 180), startRadius: 0,
    endCenter: CGPoint(x: outerRect.minX + 260, y: outerRect.maxY - 180), endRadius: 620,
    options: []
)
context.restoreGState()

// Back photo cards.
func drawCard(rect: CGRect, rotation: CGFloat, alpha: CGFloat, fill: CGColor) {
    context.saveGState()
    context.translateBy(x: rect.midX, y: rect.midY)
    context.rotate(by: rotation)
    let local = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)
    let path = roundedPath(local, radius: 58)
    context.addPath(path)
    context.setFillColor(fill)
    context.fillPath()
    context.addPath(path)
    context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
    context.setLineWidth(4)
    context.strokePath()
    context.restoreGState()
}

drawCard(rect: CGRect(x: 210, y: 280, width: 610, height: 500), rotation: 0.16,
         alpha: 1, fill: CGColor(red: 1, green: 1, blue: 1, alpha: 0.24))
drawCard(rect: CGRect(x: 205, y: 285, width: 640, height: 520), rotation: -0.14,
         alpha: 1, fill: CGColor(red: 1, green: 1, blue: 1, alpha: 0.35))

// Main photo card.
context.saveGState()
context.translateBy(x: 512, y: 500)
context.rotate(by: -0.012)
let cardRect = CGRect(x: -330, y: -235, width: 660, height: 470)
let cardPath = roundedPath(cardRect, radius: 42)
context.addPath(cardPath)
context.clip()
// sky
let sky = CGGradient(
    colorsSpace: colorSpace,
    colors: [color(0xFFE0B0), color(0xFF9A86), color(0xB06B9E)] as CFArray,
    locations: [0, 0.55, 1]
)!
context.drawLinearGradient(sky,
                           start: CGPoint(x: 0, y: 235),
                           end: CGPoint(x: 0, y: -60),
                           options: [])
// sun
context.setFillColor(color(0xFFF2C8, alpha: 0.95))
context.fillEllipse(in: CGRect(x: 90, y: 55, width: 96, height: 96))
// mountains
func mountain(_ points: [CGPoint], _ fill: CGColor) {
    let path = CGMutablePath()
    path.move(to: points[0])
    for point in points.dropFirst() { path.addLine(to: point) }
    path.closeSubpath()
    context.addPath(path)
    context.setFillColor(fill)
    context.fillPath()
}
mountain([
    CGPoint(x: -340, y: -60),
    CGPoint(x: -160, y: 110),
    CGPoint(x: 10, y: -30),
    CGPoint(x: 120, y: 40),
    CGPoint(x: 330, y: -60),
    CGPoint(x: -340, y: -60),
], color(0x4A5378, alpha: 0.9))
mountain([
    CGPoint(x: -340, y: -60),
    CGPoint(x: -80, y: 60),
    CGPoint(x: 80, y: -50),
    CGPoint(x: 230, y: 20),
    CGPoint(x: 340, y: -60),
    CGPoint(x: -340, y: -60),
], color(0x2B3453, alpha: 0.95))
// water
let water = CGGradient(
    colorsSpace: colorSpace,
    colors: [color(0xF7B27A, alpha: 0.95), color(0xC06C86, alpha: 0.95)] as CFArray,
    locations: [0, 1]
)!
context.drawLinearGradient(water,
                           start: CGPoint(x: 0, y: -60),
                           end: CGPoint(x: 0, y: -235),
                           options: [])
// reflection
for index in 0..<9 {
    let y = CGFloat(-90 - index * 15)
    context.setFillColor(color(0xFFE6B8, alpha: 0.18))
    context.fill(CGRect(x: CGFloat(-70 + index * 14), y: y, width: CGFloat(160 - index * 10), height: 4))
}
context.restoreGState()

// Card border, in the same rotated space as the card contents.
context.saveGState()
context.translateBy(x: 512, y: 500)
context.rotate(by: -0.012)
context.addPath(roundedPath(cardRect, radius: 42))
context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.55))
context.setLineWidth(6)
context.strokePath()
context.restoreGState()

// Subtle outer stroke.
context.addPath(outer)
context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
context.setLineWidth(3)
context.strokePath()

guard let image = context.makeImage() else { fatalError("image") }
let pngData = NSMutableData()
let destination = CGImageDestinationCreateWithData(
    pngData, UTType.png.identifier as CFString, 1, nil
)!
CGImageDestinationAddImage(destination, image, nil)
CGImageDestinationFinalize(destination)

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("Resources/AppIcon.iconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let masterURL = iconset.appendingPathComponent("master.png")
try (pngData as Data).write(to: masterURL)

let variants: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

func writeResized(_ source: CGImage, to url: URL, size: Int) {
    guard let ctx = CGContext(
        data: nil, width: size, height: size,
        bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return }
    ctx.interpolationQuality = .high
    ctx.draw(source, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let out = ctx.makeImage() else { return }
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, out, nil)
    CGImageDestinationFinalize(dest)
    try? (data as Data).write(to: url)
}

for (name, size) in variants {
    writeResized(image, to: iconset.appendingPathComponent(name), size: size)
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try task.run()
task.waitUntilExit()
print("AppIcon.icns generated (status \(task.terminationStatus))")
