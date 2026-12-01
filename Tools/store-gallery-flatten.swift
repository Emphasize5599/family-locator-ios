// flatten <in> <out>: opaque RGB PNG (no alpha), as App Store Connect expects. Also repaints the top 160 rows'
// centre from each row's left edge: that band is plain gradient in every panel, and the simulator sometimes lights
// up the Dynamic Island there during capture.
import AppKit
let a = CommandLine.arguments
let img = NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let w = img.width, h = img.height
var buf = [UInt8](repeating: 0, count: w * h * 4)
let c = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
for y in 0..<160 {           // memory row 0 is the top of the image
    let src = (y * w + 60) * 4
    for x in 300..<(w - 300) { let d = (y * w + x) * 4; for k in 0..<4 { buf[d + k] = buf[src + k] } }
}
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
