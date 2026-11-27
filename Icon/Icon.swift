import AppKit

// toyl's icon: a bold lowercase "t" in Times New Roman, white on black. Drawn at 1024 points;
// make.sh makes the .icns from it.

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let context = NSGraphicsContext.current!.cgContext

// The tile, on Apple's icon grid: 824 square, corners about 185.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: tile, xRadius: 186, yRadius: 186)
context.saveGState()
let shadow = NSShadow()
shadow.shadowColor = NSColor(white: 0, alpha: 0.3)
shadow.shadowBlurRadius = 28
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
NSColor.black.setFill()
shape.fill()
context.restoreGState()

// The letter, centred on its own outline (not its line's), so it sits in the middle of the tile.
guard let font = NSFont(name: "TimesNewRomanPS-BoldMT", size: 720) else { fatalError("no Times New Roman bold") }
var glyph = CGGlyph(0)
var letter = UniChar(("t" as Unicode.Scalar).value)
CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1)
guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { fatalError("no outline for t") }
let box = outline.boundingBoxOfPath
context.translateBy(x: size / 2 - box.midX, y: size / 2 - box.midY)
context.addPath(outline)
context.setFillColor(NSColor.white.cgColor)
context.fillPath()

image.unlockFocus()

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "toyl.png"
guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("couldn't draw the icon") }
try! png.write(to: URL(fileURLWithPath: output))
print("drew \(output)")
