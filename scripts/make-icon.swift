// Draws the Bublex Wall app icon at every size the asset catalog needs.
//
//   swift scripts/make-icon.swift BublexWall/Resources/Assets.xcassets/AppIcon.appiconset
//
// The artwork is the Bublex mark (ink bubble, indigo bubble, highlight, gold spark)
// on the Bublex light tile, with courses of brick drawn into the ink bubble.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <AppIcon.appiconset>\n".utf8))
    exit(1)
}
let output = URL(fileURLWithPath: arguments[1])

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func render(pixels: Int) -> Data {
    let size = CGFloat(pixels)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Work in a 1024 top-left artboard, like the mark's own 40-unit drawing.
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: size / 1024, y: -size / 1024)

    // Tile: the macOS icon grid leaves a 100 px margin around an 824 px rounded square.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x17162A, 0.28))
    context.addPath(tilePath)
    context.setFillColor(color(0xEFEEF4))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(tilePath)
    context.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [color(0xF7F6FB), color(0xE9E7F2)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    context.restoreGState()

    // The mark, 40 units mapped onto 600 px, centred on the tile.
    let k: CGFloat = 15
    let origin = CGPoint(x: 512 - 20.5 * k, y: 512 - 19.5 * k)
    func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> CGRect {
        CGRect(x: origin.x + (cx - r) * k, y: origin.y + (cy - r) * k, width: 2 * r * k, height: 2 * r * k)
    }
    let big = circle(17, 21, 14)
    context.setFillColor(color(0x17162A))
    context.fillEllipse(in: big)

    context.saveGState()
    context.addEllipse(in: big)
    context.clip()
    context.setStrokeColor(color(0xFFFFFF, 0.2))
    context.setLineWidth(0.8 * k)
    let rowHeight: CGFloat = 5.6, brick: CGFloat = 9.4
    var y: CGFloat = 7 + rowHeight
    while y < 35 {
        context.move(to: CGPoint(x: origin.x + 3 * k, y: origin.y + y * k))
        context.addLine(to: CGPoint(x: origin.x + 31 * k, y: origin.y + y * k))
        y += rowHeight
    }
    y = 7
    var row = 0
    while y < 35 {
        var x: CGFloat = 3 + (row % 2 == 0 ? brick / 2 : 0)
        while x < 31 {
            context.move(to: CGPoint(x: origin.x + x * k, y: origin.y + y * k))
            context.addLine(to: CGPoint(x: origin.x + x * k, y: origin.y + (y + rowHeight) * k))
            x += brick
        }
        y += rowHeight
        row += 1
    }
    context.strokePath()
    context.restoreGState()

    context.setFillColor(color(0x4F46E5))
    context.fillEllipse(in: circle(29.5, 9.5, 6.5))
    context.setFillColor(color(0xFFFFFF))
    context.fillEllipse(in: circle(12, 17, 3.2))
    context.setFillColor(color(0xF2B13A))
    context.fillEllipse(in: circle(35, 21, 2.4))

    let image = NSBitmapImageRep(cgImage: context.makeImage()!)
    return image.representation(using: .png, properties: [:])!
}

let sizes: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32), ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256), ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
]
for entry in sizes {
    try render(pixels: entry.pixels).write(to: output.appendingPathComponent(entry.name))
    print("wrote \(entry.name)")
}
