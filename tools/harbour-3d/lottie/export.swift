// Draws a Lottie animation frame by frame, with Caffy's own Lottie package,
// into transparent PNGs for Blender. See render.sh.
//
//     lottie-export <animation.json> <folder>
import AppKit
import Lottie

guard CommandLine.arguments.count == 3 else { print("Usage: lottie-export <animation.json> <folder>"); exit(1) }
let source = URL(filePath: CommandLine.arguments[1]), folder = URL(filePath: CommandLine.arguments[2])

MainActor.assumeIsolated {
    guard let animation = LottieAnimation.filepath(source.path) else { print("Can't read \(source.path)"); exit(1) }
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let layer = LottieAnimationLayer(animation: animation, configuration: LottieConfiguration(renderingEngine: .mainThread, reducedMotionOption: .standardMotion))
    let size = animation.bounds.size
    layer.frame = CGRect(origin: .zero, size: size)
    layer.setNeedsLayout(); layer.layoutIfNeeded()
    for inner in layer.sublayers ?? [] {                     // sit exactly on the frame
        inner.anchorPoint = .zero; inner.position = .zero; inner.bounds = CGRect(origin: .zero, size: size)
    }
    let count = Int(animation.endFrame - animation.startFrame)
    for i in 0..<count {
        layer.currentFrame = animation.startFrame + Double(i)
        layer.forceDisplayUpdate()
        CATransaction.flush()
        let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1)   // Lottie counts down from the top
        layer.render(in: context)
        let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        try! png.write(to: folder.appending(path: String(format: "%04d.png", i + 1)))
    }
    print("\(source.deletingPathExtension().lastPathComponent): \(count) frames, \(Int(size.width)) x \(Int(size.height))")
}
