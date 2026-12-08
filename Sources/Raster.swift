import AppKit
import ImageIO
import PDFKit
import PrintRaster

struct RenderedPage {
    let image: CGImage
    let label: Label
}

enum Raster {
    static let width = 568
    static let height = 354

    static func render(_ url: URL) throws -> [RenderedPage] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        if try handle.read(upToCount: 5) == Data("%PDF-".utf8) { return try renderPDF(PDFDocument(url: url)) }
        return try renderImage(CGImageSourceCreateWithURL(url as CFURL, nil))
    }

    static func render(_ data: Data, isPDF: Bool) throws -> [RenderedPage] {
        if isPDF { return try renderPDF(PDFDocument(data: data)) }
        return try renderImage(CGImageSourceCreateWithData(data as CFData, nil))
    }

    static func render(_ files: [URL]) throws -> [RenderedPage] {
        var pages: [RenderedPage] = []
        for url in files {
            pages += try render(url)
            guard pages.count <= 30 else { throw PrintFailure("The job can contain up to 30 labels.") }
        }
        guard !pages.isEmpty else { throw PrintFailure("The print job is empty.") }
        return pages
    }

    private static func renderPDF(_ document: PDFDocument?) throws -> [RenderedPage] {
        guard let document, (1...30).contains(document.pageCount) else {
            throw PrintFailure("Choose a PDF with 1 to 30 pages.")
        }
        return try (0..<document.pageCount).map { index in
            guard let page = document.page(at: index)?.pageRef, let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { throw PrintFailure("Could not render the PDF page.") }
            // Render vector strokes and glyphs on the print grid, without gray edge pixels.
            context.setAllowsAntialiasing(false)
            context.setShouldAntialias(false)
            context.setAllowsFontSmoothing(false)
            context.interpolationQuality = .none
            let canvas = CGRect(x: 0, y: 0, width: width, height: height)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(canvas)
            let bounds = page.getBoxRect(.mediaBox)
            let size = page.rotationAngle % 180 == 0 ? bounds.size : CGSize(width: bounds.height, height: bounds.width)
            let target = try fit(size)
            context.translateBy(x: target.minX, y: target.minY)
            context.scaleBy(x: target.width / size.width, y: target.height / size.height)
            let pageRect = CGRect(origin: .zero, size: size)
            context.concatenate(page.getDrawingTransform(.mediaBox, rect: pageRect, rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(page)
            return try pack(context, protectEdges: false)
        }
    }

    private static func renderImage(_ source: CGImageSource?) throws -> [RenderedPage] {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800
        ]
        guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            throw PrintFailure("Choose a PDF or a supported image.")
        }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        let box = try fit(CGSize(width: image.width, height: image.height), printable: true)
        context.draw(image, in: box)
        return [try pack(context)]
    }

    static func renderSpool(_ url: URL) throws -> [RenderedPage] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        if try handle.read(upToCount: 5) == Data("%PDF-".utf8) { return try render(url) }
        try handle.seek(toOffset: 0)
        guard let raster = cupsRasterOpen(handle.fileDescriptor, CUPS_RASTER_READ) else {
            throw PrintFailure("Could not open the print raster.")
        }
        defer { cupsRasterClose(raster) }
        var pages: [RenderedPage] = []
        var header = cups_page_header2_t()
        while cupsRasterReadHeader2(raster, &header) != 0 {
            guard pages.count < 30 else { throw PrintFailure("The job can contain up to 30 pages.") }
            let w = Int(header.cupsWidth), h = Int(header.cupsHeight)
            let rowBytes = Int(header.cupsBytesPerLine)
            let colors = Int(header.cupsNumColors)
            let bits = Int(header.cupsBitsPerColor)
            guard (1...5000).contains(w), (1...5000).contains(h), (1...20000).contains(rowBytes),
                  header.cupsColorOrder == CUPS_ORDER_CHUNKED,
                  (colors == 1 && (bits == 1 || bits == 8) || colors == 3 && bits == 8),
                  rowBytes >= (w * colors * bits + 7) / 8 else {
                throw PrintFailure("Unsupported macOS print raster format.")
            }
            var grayscale = [UInt8](repeating: 255, count: w * h)
            var row = [UInt8](repeating: 0, count: rowBytes)
            for y in 0..<h {
                guard cupsRasterReadPixels(raster, &row, UInt32(rowBytes)) == rowBytes else {
                    throw PrintFailure("The print job contains an incomplete page.")
                }
                for x in 0..<w {
                    if colors == 3 {
                        let i = x * 3
                        grayscale[y * w + x] = UInt8((Int(row[i]) * 54 + Int(row[i + 1]) * 183 + Int(row[i + 2]) * 19) / 256)
                    } else {
                        let value = bits == 1 ? ((row[x / 8] >> (7 - x % 8)) & 1) * 255 : row[x]
                        grayscale[y * w + x] = header.cupsColorSpace == CUPS_CSPACE_K ? 255 - value : value
                    }
                }
            }
            let space = CGColorSpaceCreateDeviceGray()
            guard let provider = CGDataProvider(data: Data(grayscale) as CFData),
                  let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8,
                    bytesPerRow: w, space: space, bitmapInfo: [], provider: provider,
                    decode: nil, shouldInterpolate: false, intent: .defaultIntent),
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width, space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
                throw PrintFailure("Could not create the label raster.")
            }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .none
            context.draw(image, in: try fit(CGSize(width: w, height: h)))
            pages.append(try pack(context))
        }
        guard !pages.isEmpty else { throw PrintFailure("The print job is empty.") }
        return pages
    }

    private static func fit(_ size: CGSize, printable: Bool = false) throws -> CGRect {
        guard size.width > 0, size.height > 0 else { throw PrintFailure("The page has no dimensions.") }
        let paperWidth = printable ? CGFloat(width) : 50.0 / 25.4 * 300
        let scale = min(paperWidth / size.width, CGFloat(height) / size.height)
        let w = size.width * scale, h = size.height * scale
        return CGRect(x: (CGFloat(width) - w) / 2, y: (CGFloat(height) - h) / 2, width: w, height: h)
    }

    private static func pack(_ context: CGContext, protectEdges: Bool = true) throws -> RenderedPage {
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else {
            throw PrintFailure("Could not read the page image.")
        }
        let thresholds = [8, 136, 40, 168, 200, 72, 232, 104, 56, 184, 24, 152, 248, 120, 216, 88]
        let stride = width / 8
        var packed = [UInt8](repeating: 0, count: stride * height)
        for y in 0..<height {
            for x in 0..<width {
                let value = Int(pixels[y * width + x])
                let black: Bool
                if value == 0 { black = true }
                else if value == 255 { black = false }
                else if !protectEdges { black = value < thresholds[(y % 4) * 4 + x % 4] }
                else {
                    // Raster jobs can arrive with anti-aliased edges already baked in.
                    // Keep those high-contrast boundaries solid, and dither continuous tones.
                    var low = value
                    var high = value
                    for row in max(0, y - 1)...min(height - 1, y + 1) {
                        for column in max(0, x - 1)...min(width - 1, x + 1) {
                            let neighbor = Int(pixels[row * width + column])
                            low = min(low, neighbor)
                            high = max(high, neighbor)
                        }
                    }
                    let strongEdge = high - low >= 112 && (low <= 32 || high >= 224)
                    let threshold = strongEdge ? 144 : thresholds[(y % 4) * 4 + x % 4]
                    black = value < threshold
                }
                if black {
                    packed[y * stride + x / 8] |= 0x80 >> (x % 8)
                }
            }
        }

        // Decode the exact bytes sent to the printer. The preview only scales this raster.
        var preview = [UInt8](repeating: 255, count: width * height)
        for (index, byte) in packed.enumerated() {
            for bit in 0..<8 where byte & (0x80 >> bit) != 0 { preview[index * 8 + bit] = 0 }
        }
        guard let provider = CGDataProvider(data: Data(preview) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            throw PrintFailure("Could not create a preview.")
        }
        return RenderedPage(image: image, label: Label(width: width, height: height, bitmap: packed))
    }
}
