import AppKit
import CoreText

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let red = CGColor(srgbRed: 0.87, green: 0.07, blue: 0.16, alpha: 1)
let blue = CGColor(srgbRed: 0.02, green: 0.40, blue: 0.80, alpha: 1)
let lettering = CTLineCreateWithAttributedString(NSAttributedString(string: "NIIM", attributes: [
    .font: NSFont.systemFont(ofSize: 182, weight: .heavy),
    .foregroundColor: NSColor(cgColor: red)!,
    .kern: 7.0
]))
let textBounds = CTLineGetBoundsWithOptions(lettering, .useGlyphPathBounds)

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                bytesPerRow: pixels * 4, space: colorSpace,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let factor = CGFloat(pixels) / 1024
        context.scaleBy(x: factor, y: factor)
        context.setShouldSubpixelQuantizeFonts(false)
        context.setShouldSmoothFonts(false)

        let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                          cornerWidth: 176, cornerHeight: 176, transform: nil)
        context.setFillColor(CGColor.white)
        context.setStrokeColor(CGColor(srgbRed: 0.91, green: 0.91, blue: 0.91, alpha: 1))
        context.setLineWidth(4)
        context.addPath(tile)
        context.drawPath(using: .fillStroke)

        context.textPosition = CGPoint(x: 397 - textBounds.midX, y: 512 - textBounds.midY)
        CTLineDraw(lettering, context)

        let badge = CGPath(roundedRect: CGRect(x: 653, y: 337, width: 207, height: 350),
                           cornerWidth: 103, cornerHeight: 103, transform: nil)
        context.setFillColor(blue)
        context.addPath(badge)
        context.fillPath()
        context.setStrokeColor(CGColor.white)
        context.setLineWidth(pixels <= 32 ? 36 : 24)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.move(to: CGPoint(x: 694, y: 583))
        for point in [(805, 443), (742, 380), (742, 644), (805, 581), (694, 441)] {
            context.addLine(to: CGPoint(x: point.0, y: point.1))
        }
        context.strokePath()

        let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try data.write(to: directory.appendingPathComponent(name))
    }
}
