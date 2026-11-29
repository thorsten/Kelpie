// Draws the app icons: the button grid with its three state colors.
// Run from the repository root:  swift Scripts/make-icons.swift
import AppKit

func render(size: Int, mac: Bool) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let full = CGFloat(size)
    // macOS icons carry their own rounded shape with a margin; iPadOS masks a full square.
    let inset = mac ? full * 0.098 : 0
    let plate = NSRect(x: inset, y: inset, width: full - 2 * inset, height: full - 2 * inset)
    let platePath = mac
        ? NSBezierPath(roundedRect: plate, xRadius: plate.width * 0.225, yRadius: plate.width * 0.225)
        : NSBezierPath(rect: plate)
    NSGradient(
        starting: NSColor(white: 0.16, alpha: 1), ending: NSColor(white: 0.06, alpha: 1)
    )!.draw(in: platePath, angle: -90)

    let gray = NSColor(white: 0.30, alpha: 1)
    let green = NSColor(red: 0.16, green: 0.62, blue: 0.32, alpha: 1)
    let orange = NSColor(red: 0.90, green: 0.55, blue: 0.05, alpha: 1)
    // Top row first.
    let colors = [gray, green, gray, gray, gray, orange, green, gray, gray]
    let margin = plate.width * 0.17
    let gap = plate.width * 0.055
    let tile = (plate.width - 2 * margin - 2 * gap) / 3
    for (index, color) in colors.enumerated() {
        let column = CGFloat(index % 3)
        let row = CGFloat(2 - index / 3)
        let rect = NSRect(
            x: plate.minX + margin + column * (tile + gap),
            y: plate.minY + margin + row * (tile + gap),
            width: tile, height: tile
        )
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: tile * 0.24, yRadius: tile * 0.24).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func write(_ data: Data, _ path: String) {
    try! data.write(to: URL(fileURLWithPath: path))
}

let macSet = "KelpieMac/Assets.xcassets/AppIcon.appiconset"
var images: [String] = []
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    write(render(size: points * scale, mac: true), "\(macSet)/\(name)")
    images.append(#"    { "filename" : "\#(name)", "idiom" : "mac", "scale" : "\#(scale)x", "size" : "\#(points)x\#(points)" }"#)
}
write(Data("""
{
  "images" : [
\(images.joined(separator: ",\n"))
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}

""".utf8), "\(macSet)/Contents.json")

let padSet = "KelpiePad/Assets.xcassets/AppIcon.appiconset"
write(render(size: 1024, mac: false), "\(padSet)/icon_1024.png")
write(Data("""
{
  "images" : [
    { "filename" : "icon_1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}

""".utf8), "\(padSet)/Contents.json")

for catalog in ["KelpieMac/Assets.xcassets", "KelpiePad/Assets.xcassets"] {
    write(Data("""
    {
      "info" : { "author" : "xcode", "version" : 1 }
    }

    """.utf8), "\(catalog)/Contents.json")
}
print("icons written")
