// Writes PDFs and a picture with text in it for the interface tests.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])

func draw(_ text: String, at point: CGPoint, size: CGFloat, in context: CGContext) {
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    (text as NSString).draw(at: point, withAttributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.black])
}

for (name, pages) in [("Chapter 1", 2), ("Chapter 2", 1), ("Chapter 10", 3)] {
    var box = CGRect(x: 0, y: 0, width: 420, height: 595)
    let context = CGContext(folder.appendingPathComponent(name + ".pdf") as CFURL, mediaBox: &box, nil)!
    for page in 1...pages {
        context.beginPDFPage(nil)
        draw("\(name), page \(page)", at: CGPoint(x: 40, y: 500), size: 28, in: context)
        context.endPDFPage()
    }
    context.closePDF()
}

let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 300, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let context = NSGraphicsContext(bitmapImageRep: image)!.cgContext
context.setFillColor(.white)
context.fill(CGRect(x: 0, y: 0, width: 900, height: 300))
draw("Meeting moved to Friday", at: CGPoint(x: 50, y: 170), size: 52, in: context)
draw("Room 204, second floor", at: CGPoint(x: 50, y: 70), size: 52, in: context)
try! image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("sign.png"))
