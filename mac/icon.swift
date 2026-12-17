// Chats icon: dark rounded tile, green chat bubble with typing dots.
import Cocoa
let S = 1024, cs = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func col(_ h: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255)/255, green: CGFloat(h >> 8 & 255)/255, blue: CGFloat(h & 255)/255, alpha: a) }
let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
c.addPath(tile); c.clip()
c.drawLinearGradient(CGGradient(colorsSpace: cs, colors: [col(0x0d1b16), col(0x05080b)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
let b = CGMutablePath()
b.addRoundedRect(in: CGRect(x: 230, y: 330, width: 564, height: 420), cornerWidth: 190, cornerHeight: 190)
b.move(to: CGPoint(x: 330, y: 380)); b.addLine(to: CGPoint(x: 270, y: 250)); b.addLine(to: CGPoint(x: 440, y: 345)); b.closeSubpath()
c.saveGState(); c.setShadow(offset: .zero, blur: 60, color: col(0x00ff66, 0.55)); c.addPath(b); c.setFillColor(col(0x00e65c)); c.fillPath(); c.restoreGState()
c.addPath(b); c.clip()
c.drawLinearGradient(CGGradient(colorsSpace: cs, colors: [col(0x5cffa0), col(0x00b84a)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: 750), end: CGPoint(x: 0, y: 250), options: [])
c.resetClip()
for i in 0..<3 { c.setFillColor(col(0x05080b, 0.9)); c.fillEllipse(in: CGRect(x: 365 + CGFloat(i) * 110, y: 500, width: 74, height: 74)) }
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "icon-1024.png"))
