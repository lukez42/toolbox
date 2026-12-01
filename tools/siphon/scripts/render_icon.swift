#!/usr/bin/env swift
// Reproducible pure-CoreGraphics generator for Siphon's Apple squircle logo & .icns bundle.
// Run from tools/siphon/:  swift scripts/render_icon.swift

import Cocoa
import CoreGraphics

let size: CGFloat = 1024
let margin: CGFloat = 100
let inner: CGFloat = size - 2 * margin
let squircleR: CGFloat = inner * 0.2237
let cs = CGColorSpaceCreateDeviceRGB()
let gradOpts: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]

func makeGrad(_ stops: [(CGFloat, [CGFloat])]) -> CGGradient {
    let colors = stops.map { CGColor(colorSpace: cs, components: $0.1)! } as CFArray
    let locs = stops.map { $0.0 }
    return CGGradient(colorsSpace: cs, colors: colors, locations: locs)!
}

func makeDropPath(cx: CGFloat = 512, bottomY: CGFloat = 226, topY: CGFloat = 808, halfW: CGFloat = 242) -> CGMutablePath {
    let p = CGMutablePath()
    let midY = bottomY + halfW * 0.96
    let tipR: CGFloat = 14
    p.move(to: CGPoint(x: cx - tipR * 0.65, y: topY - tipR * 0.9))
    p.addQuadCurve(to: CGPoint(x: cx + tipR * 0.65, y: topY - tipR * 0.9), control: CGPoint(x: cx, y: topY + 4))
    p.addCurve(to: CGPoint(x: cx + halfW, y: midY),
               control1: CGPoint(x: cx + halfW * 0.40, y: topY - 122),
               control2: CGPoint(x: cx + halfW * 1.02, y: midY + 130))
    p.addCurve(to: CGPoint(x: cx, y: bottomY),
               control1: CGPoint(x: cx + halfW, y: bottomY + (midY - bottomY) * 0.36),
               control2: CGPoint(x: cx + halfW * 0.56, y: bottomY))
    p.addCurve(to: CGPoint(x: cx - halfW, y: midY),
               control1: CGPoint(x: cx - halfW * 0.56, y: bottomY),
               control2: CGPoint(x: cx - halfW, y: bottomY + (midY - bottomY) * 0.36))
    p.addCurve(to: CGPoint(x: cx - tipR * 0.65, y: topY - tipR * 0.9),
               control1: CGPoint(x: cx - halfW * 1.02, y: midY + 130),
               control2: CGPoint(x: cx - halfW * 0.40, y: topY - 122))
    p.closeSubpath()
    return p
}

func makeExactHalfCirclesPath(cx: CGFloat = 512, midY: CGFloat = 458, lobeR: CGFloat = 130, tiltCCWDeg: CGFloat = 15, closeBottom: Bool) -> CGMutablePath {
    let raw = CGMutablePath()
    let outerX = lobeR * 2.0
    if closeBottom {
        raw.move(to: CGPoint(x: -outerX, y: -460))
        raw.addLine(to: CGPoint(x: -outerX, y: 0))
    } else {
        raw.move(to: CGPoint(x: -outerX, y: 0))
    }
    raw.addArc(center: CGPoint(x: -lobeR, y: 0), radius: lobeR, startAngle: .pi, endAngle: 0, clockwise: true)
    raw.addArc(center: CGPoint(x: lobeR, y: 0), radius: lobeR, startAngle: .pi, endAngle: 0, clockwise: false)
    if closeBottom {
        raw.addLine(to: CGPoint(x: outerX, y: -460))
        raw.closeSubpath()
    }
    let rad = tiltCCWDeg * CGFloat.pi / 180.0
    var xform = CGAffineTransform(translationX: cx, y: midY).rotated(by: rad)
    return raw.mutableCopy(using: &xform)!
}

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
)!

let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = nsCtx
let cg = nsCtx.cgContext
cg.setAllowsAntialiasing(true)
cg.setShouldAntialias(true)

let sqRect = CGRect(x: margin, y: margin, width: inner, height: inner)
let sqPath = CGPath(roundedRect: sqRect, cornerWidth: squircleR, cornerHeight: squircleR, transform: nil)

cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -16), blur: 32, color: CGColor(colorSpace: cs, components: [0, 0, 0, 0.44])!)
cg.addPath(sqPath)
cg.setFillColor(CGColor(colorSpace: cs, components: [0, 0, 0, 1])!)
cg.fillPath()
cg.restoreGState()

cg.saveGState()
cg.addPath(sqPath)
cg.clip()

let bgGrad = makeGrad([
    (0.00, [0.032, 0.065, 0.140, 1.0]),
    (0.55, [0.052, 0.120, 0.230, 1.0]),
    (1.00, [0.082, 0.190, 0.335, 1.0]),
])
cg.drawLinearGradient(bgGrad, start: CGPoint(x: 512, y: margin), end: CGPoint(x: 512, y: size - margin), options: gradOpts)

let glowCyan = makeGrad([
    (0.0, [0.16, 0.86, 0.82, 0.22]),
    (0.55, [0.08, 0.48, 0.64, 0.06]),
    (1.0, [0.0, 0.0, 0.0, 0.0]),
])
cg.drawRadialGradient(glowCyan, startCenter: CGPoint(x: 535, y: 585), startRadius: 0, endCenter: CGPoint(x: 535, y: 585), endRadius: 340, options: [.drawsAfterEndLocation])

let glowGold = makeGrad([
    (0.0, [0.99, 0.76, 0.32, 0.20]),
    (0.55, [0.90, 0.56, 0.16, 0.05]),
    (1.0, [0.0, 0.0, 0.0, 0.0]),
])
cg.drawRadialGradient(glowGold, startCenter: CGPoint(x: 480, y: 340), startRadius: 0, endCenter: CGPoint(x: 480, y: 340), endRadius: 310, options: [.drawsAfterEndLocation])

let drop = makeDropPath()
cg.saveGState()
cg.addPath(drop)
cg.setShadow(offset: CGSize(width: 0, height: -24), blur: 48, color: CGColor(colorSpace: cs, components: [0.0, 0.02, 0.08, 0.72])!)
cg.setFillColor(CGColor(colorSpace: cs, components: [0.05, 0.12, 0.20, 1.0])!)
cg.fillPath()
cg.restoreGState()

cg.saveGState()
cg.addPath(drop)
cg.clip()

let yinGrad = makeGrad([
    (0.00, [0.030, 0.50, 0.59, 1.0]),
    (0.45, [0.095, 0.77, 0.76, 1.0]),
    (0.82, [0.355, 0.94, 0.89, 1.0]),
    (1.00, [0.700, 0.99, 0.96, 1.0]),
])
cg.drawLinearGradient(yinGrad, start: CGPoint(x: 540, y: 340), end: CGPoint(x: 495, y: 810), options: gradOpts)

let topSheen = makeGrad([
    (0.0, [1.0, 1.0, 1.0, 0.25]),
    (0.55, [1.0, 1.0, 1.0, 0.05]),
    (1.0, [1.0, 1.0, 1.0, 0.0]),
])
cg.drawRadialGradient(topSheen, startCenter: CGPoint(x: 472, y: 700), startRadius: 0, endCenter: CGPoint(x: 472, y: 700), endRadius: 210, options: [])

let midY: CGFloat = 458
let lobeR: CGFloat = 130
let tiltCCW: CGFloat = 15
let yangPath = makeExactHalfCirclesPath(cx: 512, midY: midY, lobeR: lobeR, tiltCCWDeg: tiltCCW, closeBottom: true)

cg.saveGState()
cg.addPath(yangPath)
cg.clip()

let yangGrad = makeGrad([
    (0.00, [0.89, 0.55, 0.16, 1.0]),
    (0.35, [0.98, 0.76, 0.35, 1.0]),
    (0.74, [1.00, 0.91, 0.66, 1.0]),
    (1.00, [1.00, 0.98, 0.89, 1.0]),
])
cg.drawLinearGradient(yangGrad, start: CGPoint(x: 580, y: 226), end: CGPoint(x: 410, y: 580), options: gradOpts)

let goldBounce = makeGrad([
    (0.0, [1.0, 0.98, 0.88, 0.38]),
    (0.55, [1.0, 0.88, 0.56, 0.08]),
    (1.0, [1.0, 0.85, 0.50, 0.0]),
])
cg.drawRadialGradient(goldBounce, startCenter: CGPoint(x: 405, y: 440), startRadius: 0, endCenter: CGPoint(x: 405, y: 440), endRadius: 215, options: [])
cg.restoreGState()

let depthShade = makeGrad([
    (0.0, [0.02, 0.05, 0.12, 0.0]),
    (0.75, [0.02, 0.05, 0.12, 0.0]),
    (1.0, [0.02, 0.05, 0.12, 0.22]),
])
cg.drawRadialGradient(depthShade, startCenter: CGPoint(x: 485, y: 530), startRadius: 0, endCenter: CGPoint(x: 485, y: 530), endRadius: 340, options: [.drawsAfterEndLocation])

let seam = makeExactHalfCirclesPath(cx: 512, midY: midY, lobeR: lobeR, tiltCCWDeg: tiltCCW, closeBottom: false)
cg.saveGState()
cg.addPath(seam)
cg.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.54])!)
cg.setLineWidth(4.0)
cg.setLineCap(.round)
cg.setLineJoin(.round)
cg.strokePath()
cg.restoreGState()

let rad = tiltCCW * CGFloat.pi / 180.0
let leftCenter  = CGPoint(x: 512 - lobeR * cos(rad), y: midY - lobeR * sin(rad))
let rightCenter = CGPoint(x: 512 + lobeR * cos(rad), y: midY + lobeR * sin(rad))
let textPt  = CGPoint(x: leftCenter.x + 14,  y: 446)
let audioPt = CGPoint(x: rightCenter.x - 14, y: 468)

cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -2), blur: 6, color: CGColor(colorSpace: cs, components: [1.0, 0.97, 0.88, 0.45])!)
cg.setFillColor(CGColor(colorSpace: cs, components: [0.045, 0.125, 0.245, 0.90])!)
let topW: CGFloat = 114, botW: CGFloat = 76, lh: CGFloat = 22, gapY: CGFloat = 16
let leftX = textPt.x - topW / 2 + 5
let r1 = CGRect(x: leftX, y: textPt.y + gapY / 2, width: topW, height: lh)
let r2 = CGRect(x: leftX, y: textPt.y - gapY / 2 - lh, width: botW, height: lh)
cg.addPath(CGPath(roundedRect: r1, cornerWidth: lh / 2, cornerHeight: lh / 2, transform: nil))
cg.addPath(CGPath(roundedRect: r2, cornerWidth: lh / 2, cornerHeight: lh / 2, transform: nil))
cg.fillPath()
cg.restoreGState()

cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: CGColor(colorSpace: cs, components: [0.01, 0.22, 0.28, 0.34])!)
cg.setFillColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.98])!)
let bw: CGFloat = 23
for (dx, bh) in [(-40.0, 50.0), (0.0, 98.0), (40.0, 64.0)] as [(CGFloat, CGFloat)] {
    let r = CGRect(x: audioPt.x + dx - bw / 2, y: audioPt.y - bh / 2, width: bw, height: bh)
    cg.addPath(CGPath(roundedRect: r, cornerWidth: bw / 2, cornerHeight: bw / 2, transform: nil))
    cg.fillPath()
}
cg.restoreGState()

cg.addPath(drop)
cg.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.36])!)
cg.setLineWidth(5.5)
cg.strokePath()
cg.restoreGState()

cg.addPath(sqPath)
cg.setStrokeColor(CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.18])!)
cg.setLineWidth(3.0)
cg.strokePath()
cg.restoreGState()
NSGraphicsContext.restoreGraphicsState()

let png = rep.representation(using: .png, properties: [:])!
let outPng = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("assets/siphon_icon.png")
try! png.write(to: outPng)
print("Generated:", outPng.path)
