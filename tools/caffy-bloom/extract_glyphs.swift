#!/usr/bin/env swift
// Writes tools/caffy-bloom/glyphs.json: the outlines of the "caffy" wordmark,
// laid out by CoreText in Fascinate exactly as the app lays it out (kerning
// included), for generate.py to animate. Only needs rerunning if the font or
// the wordmark's text changes:
//
//     swift tools/caffy-bloom/extract_glyphs.swift
//
// Units are pixels at SIZE (the wordmark's 56 pt, times 4). y points down, with
// the baseline at y = 0 and the pen starting at x = 0.

import CoreText
import Foundation

let text = "caffy"
let size: CGFloat = 224

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let fontURL = here.appendingPathComponent("../../Caffy/Resources/Fonts/Fascinate-Regular.ttf").standardized
guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor],
      let descriptor = descriptors.first else {
    fatalError("Can't read \(fontURL.path)")
}
let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)

let attributed = NSAttributedString(string: text, attributes: [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
])
let line = CTLineCreateWithAttributedString(attributed)
var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)

func r(_ v: CGFloat) -> Double { (Double(v) * 100).rounded() / 100 }

var glyphs: [[String: Any]] = []
let runs = CTLineGetGlyphRuns(line) as! [CTRun]
for run in runs {
    let count = CTRunGetGlyphCount(run)
    var ids = [CGGlyph](repeating: 0, count: count)
    var positions = [CGPoint](repeating: .zero, count: count)
    var advances = [CGSize](repeating: .zero, count: count)
    CTRunGetGlyphs(run, CFRange(location: 0, length: count), &ids)
    CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
    CTRunGetAdvances(run, CFRange(location: 0, length: count), &advances)
    var indices = [CFIndex](repeating: 0, count: count)
    CTRunGetStringIndices(run, CFRange(location: 0, length: count), &indices)

    for i in 0..<count {
        let x = positions[i].x
        // Flip to y-down and place at the pen position.
        var transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x, ty: 0)
        guard let path = CTFontCreatePathForGlyph(font, ids[i], &transform) else { continue }
        var contours: [[[String: Any]]] = []
        path.applyWithBlock { element in
            let e = element.pointee
            let p = e.points
            func pt(_ k: Int) -> [Double] { [r(p[k].x), r(p[k].y)] }
            switch e.type {
            case .moveToPoint: contours.append([["op": "M", "p": [pt(0)]]])
            case .addLineToPoint: contours[contours.count - 1].append(["op": "L", "p": [pt(0)]])
            case .addQuadCurveToPoint: contours[contours.count - 1].append(["op": "Q", "p": [pt(0), pt(1)]])
            case .addCurveToPoint: contours[contours.count - 1].append(["op": "C", "p": [pt(0), pt(1), pt(2)]])
            case .closeSubpath: contours[contours.count - 1].append(["op": "Z", "p": []])
            @unknown default: break
            }
        }
        let box = path.boundingBoxOfPath
        let index = text.index(text.startIndex, offsetBy: indices[i])
        glyphs.append([
            "char": String(text[index]),
            "x": r(x),
            "advance": r(advances[i].width),
            "bounds": [r(box.minX), r(box.minY), r(box.maxX), r(box.maxY)],
            "contours": contours,
        ])
    }
}

let output: [String: Any] = [
    "text": text,
    "font": "Fascinate-Regular",
    "size": Double(size),
    "pointsPerPixel": 0.25,
    "ascent": r(ascent),
    "descent": r(descent),
    "leading": r(leading),
    "width": r(CGFloat(width)),
    "glyphs": glyphs,
]
let data = try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])
let out = here.appendingPathComponent("glyphs.json")
try data.write(to: out)
print("Wrote \(out.standardized.path)")
