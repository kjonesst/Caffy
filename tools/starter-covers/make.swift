// Draws the album covers onboarding shows until Apple's chart arrives, and
// whenever it can't: seven made-up albums, StarterCover1 to StarterCover7,
// from Ken's own photos. No real album or artist is in them.
//
//     swift tools/starter-covers/make.swift <folder>
//
// The folder holds the full-size photos: noodles.jpg, latte.jpg, cake.jpg,
// window.jpg and sunset.jpg. They aren't in the repo. The covers are drawn
// fresh, so nothing from the photos' metadata is kept.
import AppKit
import CoreImage

let side = 480.0
let repo = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardized
let output = repo.appending(path: "Caffy/Assets.xcassets/Starter")

guard CommandLine.arguments.count == 2 else {
    print("Usage: swift tools/starter-covers/make.swift <folder of photos>")
    exit(1)
}
let photos = URL(filePath: CommandLine.arguments[1])

for font in ["Fascinate-Regular", "ShantellSans-Bold"] {
    let url = repo.appending(path: "Caffy/Resources/Fonts/\(font).ttf")
    guard CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) else { fatalError("Can't load \(font)") }
}

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
}
let ink = color(0x1F1D1B), cream = color(0xF3E6CC), mustard = color(0xF0B23E)
let red = color(0xE6533C), teal = color(0x1F6F6B), navy = color(0x1D2A4A), pink = color(0xF4B8C4)

let context = CIContext()

/// A square of a photo, from its top left, optionally printed in two inks.
func photo(_ name: String, x: Double, y: Double, side crop: Double, inks: (dark: NSColor, light: NSColor)? = nil) -> NSImage {
    guard var image = CIImage(contentsOf: photos.appending(path: "\(name).jpg")) else { fatalError("No \(name).jpg") }
    let area = CGRect(x: x, y: image.extent.height - y - crop, width: crop, height: crop)
    image = image.cropped(to: area)
    if let inks {
        image = image
            .applyingFilter("CIPhotoEffectNoir")
            .applyingFilter("CIFalseColor", parameters: ["inputColor0": CIColor(color: inks.dark)!, "inputColor1": CIColor(color: inks.light)!])
    }
    return NSImage(cgImage: context.createCGImage(image, from: area)!, size: NSSize(width: side, height: side))
}

let whole = NSRect(x: 0, y: 0, width: side, height: side)

/// Text with its top left at `x`, `top`, both from the cover's top left.
func text(_ string: String, _ font: String, _ size: Double, _ color: NSColor, x: Double, top: Double, spacing: Double = 0.92) {
    let style = NSMutableParagraphStyle()
    style.lineHeightMultiple = spacing
    let string = NSAttributedString(string: string, attributes: [
        .font: NSFont(name: font, size: size)!, .foregroundColor: color, .paragraphStyle: style,
    ])
    let height = string.boundingRect(with: whole.size, options: .usesLineFragmentOrigin).height
    string.draw(with: NSRect(x: x, y: side - top - height, width: side - x, height: height), options: .usesLineFragmentOrigin)
}
let display = "Fascinate-Regular", hand = "ShantellSans-Bold"

let covers: [() -> Void] = [
    // Seat 23A
    {
        photo("window", x: 540, y: 720, side: 660).draw(in: whole)
        text("Seat\n23A", display, 118, mustard, x: 26, top: 14)
    },
    // Rabbit in the Foam
    {
        photo("latte", x: 60, y: 720, side: 1000, inks: (teal, cream)).draw(in: whole)
        text("Rabbit in the Foam", hand, 43, ink, x: 20, top: 414)
    },
    // Extra Noodles
    {
        mustard.setFill(); whole.fill()
        let bowl = NSRect(x: 62, y: 22, width: 356, height: 356)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: bowl).addClip()
        photo("noodles", x: 255, y: 1030, side: 700).draw(in: bowl)
        NSGraphicsContext.restoreGraphicsState()
        let rim = NSBezierPath(ovalIn: bowl)
        rim.lineWidth = 9; ink.setStroke(); rim.stroke()
        text("EXTRA NOODLES", hand, 50, ink, x: 24, top: 18)
    },
    // Low Sun Radio
    {
        photo("sunset", x: 480, y: 800, side: 1000, inks: (color(0x5A1220), mustard)).draw(in: whole)
        text("Low Sun\nRadio", display, 92, cream, x: 26, top: 250)
    },
    // Sugar Nest
    {
        photo("cake", x: 230, y: 480, side: 860).draw(in: whole)
        pink.setFill(); NSRect(x: 0, y: 0, width: side, height: 104).fill()
        text("Sugar Nest", display, 74, red, x: 22, top: 380)
    },
    // Wing Light
    {
        photo("sunset", x: 380, y: 0, side: 1100, inks: (navy, pink)).draw(in: whole)
        text("Wing\nLight", display, 126, cream, x: 26, top: 14)
    },
    // Crumbs for Two
    {
        photo("cake", x: 130, y: 1080, side: 760, inks: (ink, red)).draw(in: whole)
        text("crumbs\nfor two", hand, 84, cream, x: 26, top: 300, spacing: 0.8)
    },
]

for (index, draw) in covers.enumerated() {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!.retagging(with: .sRGB)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw()
    NSGraphicsContext.current?.flushGraphics()

    let name = "StarterCover\(index + 1)"
    let folder = output.appending(path: "\(name).imageset")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.82])!
    try jpeg.write(to: folder.appending(path: "\(name).jpg"))
    let contents = #"{"images":[{"filename":"\#(name).jpg","idiom":"universal"}],"info":{"author":"xcode","version":1}}"#
    try Data((contents + "\n").utf8).write(to: folder.appending(path: "Contents.json"))
    print(name, jpeg.count / 1024, "KB")
}
