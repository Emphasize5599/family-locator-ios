// flatten <in> <out>: opaque RGB PNG for App Store Connect. Remove the simulator's own camera
// overlay from the empty sky when it appears, leaving the camera artwork inside the device alone.
import AppKit
let a = CommandLine.arguments
let source = NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let searchArtwork = a.count == 4 && a[3] == "--search"
let img: CGImage
if searchArtwork {
    // StoreSearchArtwork fits a centered 3:2 canvas into the simulator viewport.
    let unit = min(source.width / 3, source.height / 2)
    let crop = CGRect(x: (source.width - unit * 3) / 2, y: (source.height - unit * 2) / 2,
                      width: unit * 3, height: unit * 2)
    img = source.cropping(to: crop)!
} else {
    img = source
}
let w = searchArtwork ? 3840 : img.width
let h = searchArtwork ? 2560 : img.height
var buf = [UInt8](repeating: 0, count: w * h * 4)
let c = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
c.interpolationQuality = .high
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
