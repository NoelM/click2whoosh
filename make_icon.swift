// Renders the bike layer of AppIcon.icon (Icon Composer format): the bicycle SF Symbol,
// white on transparent. macOS adds the orange fill and Liquid Glass from AppIcon.icon/icon.json.
// Run: swift make_icon.swift
import AppKit

let size = 1024
let s = CGFloat(size)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let symbol = NSImage(systemSymbolName: "bicycle", accessibilityDescription: nil)!
    .withSymbolConfiguration(.init(pointSize: 600, weight: .semibold))!
let cg = symbol.cgImage(forProposedRect: nil, context: nil, hints: nil)!
// The canvas is the whole icon tile: ~78% wide matches the glyph size of system icons.
let w = s * 0.78, h = w * symbol.size.height / symbol.size.width
let rect = CGRect(x: (s - w) / 2, y: (s - h) / 2, width: w, height: h)
let ctx = NSGraphicsContext.current!.cgContext
ctx.clip(to: rect, mask: cg) // symbol as a mask, painted white
ctx.setFillColor(.white)
ctx.fill(rect)

let out = URL(fileURLWithPath: "AppIcon.icon/Assets/bike.png")
try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
try rep.representation(using: .png, properties: [:])!.write(to: out)
