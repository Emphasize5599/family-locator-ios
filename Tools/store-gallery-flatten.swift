// flatten <in> <out>: opaque RGB PNG for App Store Connect. Remove the simulator's own camera
// overlay from the empty sky when it appears, leaving the camera artwork inside the device alone.
import AppKit
let a = CommandLine.arguments
let img = NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let w = img.width, h = img.height
var buf = [UInt8](repeating: 0, count: w * h * 4)
let c = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
let cameraBounds: (x: Range<Int>, y: Range<Int>)?
switch (w, h) {
case (1320, 2868): cameraBounds = (460..<860, 34..<160)
case (1398, 2034): cameraBounds = (1188..<1320, 78..<210)
default: cameraBounds = nil
}
if let cameraBounds {
    for y in cameraBounds.y {
        // Memory row zero is the top of the image. The sky has the same color across each row.
        let source = (y * w + 60) * 4
        for x in cameraBounds.x {
            let destination = (y * w + x) * 4
            for component in 0..<4 { buf[destination + component] = buf[source + component] }
        }
    }
}
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
