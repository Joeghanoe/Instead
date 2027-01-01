#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-png-path>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let size: CGFloat = 1024

let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: Int(size),
    height: Int(size),
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// macOS icon safe inset (~100px on 1024 canvas -> 824x824 squircle)
let inset: CGFloat = 100
let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let cornerRadius: CGFloat = 185
let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

// Soft drop shadow beneath the icon tile
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 42, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
ctx.addPath(cardPath)
ctx.setFillColor(CGColor(red: 0.06, green: 0.16, blue: 0.24, alpha: 1.0))
ctx.fillPath()
ctx.restoreGState()

// Clip to rounded icon tile
ctx.saveGState()
ctx.addPath(cardPath)
ctx.clip()

// Deep teal-to-indigo Liquid Glass gradient backdrop
let bgColors = [
    CGColor(red: 0.07, green: 0.35, blue: 0.44, alpha: 1.0),
    CGColor(red: 0.06, green: 0.20, blue: 0.35, alpha: 1.0),
    CGColor(red: 0.10, green: 0.11, blue: 0.27, alpha: 1.0)
] as CFArray
if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
    ctx.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: cardRect.minX, y: cardRect.maxY),
        end: CGPoint(x: cardRect.maxX, y: cardRect.minY),
        options: []
    )
}

// Soft ambient cyan glow in top-left
let glowColors = [
    CGColor(red: 0.32, green: 0.88, blue: 0.86, alpha: 0.38),
    CGColor(red: 0.32, green: 0.88, blue: 0.86, alpha: 0.0)
] as CFArray
if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
    ctx.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: cardRect.minX + 180, y: cardRect.maxY - 140),
        startRadius: 10,
        endCenter: CGPoint(x: cardRect.minX + 180, y: cardRect.maxY - 140),
        endRadius: 480,
        options: []
    )
}

// Subtle bottom-right violet tint
let violetColors = [
    CGColor(red: 0.45, green: 0.38, blue: 0.96, alpha: 0.28),
    CGColor(red: 0.45, green: 0.38, blue: 0.96, alpha: 0.0)
] as CFArray
if let violet = CGGradient(colorsSpace: colorSpace, colors: violetColors, locations: [0.0, 1.0]) {
    ctx.drawRadialGradient(
        violet,
        startCenter: CGPoint(x: cardRect.maxX - 140, y: cardRect.minY + 140),
        startRadius: 10,
        endCenter: CGPoint(x: cardRect.maxX - 140, y: cardRect.minY + 140),
        endRadius: 420,
        options: []
    )
}

// Inner frosted glass pane
let innerRect = cardRect.insetBy(dx: 76, dy: 96)
let innerPath = CGPath(roundedRect: innerRect, cornerWidth: 112, cornerHeight: 112, transform: nil)
ctx.saveGState()
ctx.addPath(innerPath)
ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.11))
ctx.fillPath()
ctx.addPath(innerPath)
ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.28))
ctx.setLineWidth(4)
ctx.strokePath()
ctx.restoreGState()

// Minimal bullet list rows (3 crisp bullets + rounded bars)
let rowYs: [CGFloat] = [624, 512, 400]
let barWidths: [CGFloat] = [330, 260, 200]
let bulletX: CGFloat = 310
let barStartX: CGFloat = 376
let bulletRadius: CGFloat = 22
let barHeight: CGFloat = 38

for i in 0..<3 {
    let cy = rowYs[i]
    let alpha: CGFloat = i == 0 ? 0.96 : (i == 1 ? 0.80 : 0.62)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 12, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.22))

    // Bullet dot
    let dotRect = CGRect(x: bulletX - bulletRadius, y: cy - bulletRadius, width: bulletRadius * 2, height: bulletRadius * 2)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: alpha))
    ctx.fillEllipse(in: dotRect)

    // Rounded bar
    let barRect = CGRect(x: barStartX, y: cy - barHeight / 2, width: barWidths[i], height: barHeight)
    let barPath = CGPath(roundedRect: barRect, cornerWidth: barHeight / 2, cornerHeight: barHeight / 2, transform: nil)
    ctx.addPath(barPath)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: alpha))
    ctx.fillPath()
    ctx.restoreGState()
}

// Top specular glass rim highlight
ctx.saveGState()
ctx.addPath(cardPath)
ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.34))
ctx.setLineWidth(6)
ctx.strokePath()
ctx.restoreGState()

ctx.restoreGState()

guard let cgImage = ctx.makeImage() else {
    fputs("Failed to create CGImage\n", stderr)
    exit(1)
}

let rep = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

try pngData.write(to: URL(fileURLWithPath: outputPath))
print("Generated icon PNG: \(outputPath)")
