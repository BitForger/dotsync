// Regenerates every DotSync brand asset from one set of measurements.
//
//   swift branding/generate.swift /path/to/Sora.ttf
//
// Sora (SIL Open Font License): https://fonts.google.com/specimen/Sora
// The wordmark is converted to outlines, so nothing needs the font afterwards.

import AppKit
import CoreText

guard CommandLine.arguments.count == 2 else {
    print("usage: swift branding/generate.swift /path/to/Sora.ttf")
    exit(1)
}
let branding = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let iconBundle = branding.deletingLastPathComponent().appending(path: "dotsync/AppIcon.icon")
let assets = branding.deletingLastPathComponent().appending(path: "dotsync/Assets.xcassets")

// MARK: - Geometry (origin at the centre of the mark, y pointing down)

let halfWidth: CGFloat = 165   // centre to a fold, horizontally
let step: CGFloat = 75         // each band falls or rises by 2 * step
let band: CGFloat = 176        // ribbon width
let markSize = CGSize(width: 2 * halfWidth + band, height: 6 * step + band)

let p1 = CGPoint(x: halfWidth, y: -3 * step)
let p2 = CGPoint(x: -halfWidth, y: -step)
let p3 = CGPoint(x: halfWidth, y: step)
let p4 = CGPoint(x: -halfWidth, y: 3 * step)

func capsule(_ a: CGPoint, _ b: CGPoint, width: CGFloat = band) -> CGPath {
    let line = CGMutablePath()
    line.move(to: a)
    line.addLine(to: b)
    return line.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1).normalized()
}
let top = capsule(p1, p2), middle = capsule(p2, p3), bottom = capsule(p3, p4)

/// The three bands separated by open channels, for single-colour use.
func cutMark(gap: CGFloat) -> CGPath {
    let result = CGMutablePath()
    result.addPath(top)
    result.addPath(middle.subtracting(capsule(p1, p2, width: band + 2 * gap)))
    result.addPath(bottom.subtracting(capsule(p2, p3, width: band + 2 * gap)))
    return result
}

func place(_ path: CGPath, scale: CGFloat, at centre: CGPoint) -> CGPath {
    var t = CGAffineTransform(translationX: centre.x, y: centre.y).scaledBy(x: scale, y: scale)
    return path.copy(using: &t)!
}

// MARK: - SVG

func n(_ v: CGFloat) -> String {
    let s = String(format: "%.2f", Double(v))
    return s.replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
}
func d(_ path: CGPath) -> String {
    var out = ""
    path.applyWithBlock { e in
        let p = e.pointee.points
        func xy(_ i: Int) -> String { "\(n(p[i].x)) \(n(p[i].y))" }
        switch e.pointee.type {
        case .moveToPoint: out += "M\(xy(0))"
        case .addLineToPoint: out += "L\(xy(0))"
        case .addQuadCurveToPoint: out += "Q\(xy(0)) \(xy(1))"
        case .addCurveToPoint: out += "C\(xy(0)) \(xy(1)) \(xy(2))"
        case .closeSubpath: out += "Z"
        @unknown default: break
        }
    }
    return out
}
func svg(_ w: CGFloat, _ h: CGFloat, _ body: String) -> String {
    """
    <svg xmlns="http://www.w3.org/2000/svg" width="\(n(w))" height="\(n(h))" viewBox="0 0 \(n(w)) \(n(h))" role="img" aria-label="DotSync">
    \(body)
    </svg>

    """
}

struct Band {
    let name: String, path: CGPath, from: CGPoint, to: CGPoint
    let stops: [(CGFloat, String)]
}
// Back to front. Each lower band darkens where it passes under the one above.
let bands = [
    Band(name: "bottom", path: bottom, from: p3, to: p4,
         stops: [(0.1, "#0B4FA3"), (0.5, "#1F86E0"), (1, "#3FB0FA")]),
    Band(name: "middle", path: middle, from: p2, to: p3,
         stops: [(0.1, "#0E6DB4"), (0.5, "#2BA6EA"), (1, "#62D2FB")]),
    Band(name: "top", path: top, from: p2, to: p1,
         stops: [(0, "#7DFFE0"), (0.5, "#5CF0E2"), (1, "#25C3DB")]),
]
func colour(_ b: Band, scale: CGFloat, at c: CGPoint) -> String {
    func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: c.x + p.x * scale, y: c.y + p.y * scale) }
    let a = pt(b.from), z = pt(b.to)
    let stops = b.stops.map { "<stop offset=\"\(n($0.0))\" stop-color=\"\($0.1)\"/>" }.joined()
    return """
      <defs><linearGradient id="\(b.name)" gradientUnits="userSpaceOnUse" x1="\(n(a.x))" y1="\(n(a.y))" x2="\(n(z.x))" y2="\(n(z.y))">\(stops)</linearGradient></defs>
      <path fill="url(#\(b.name))" d="\(d(place(b.path, scale: scale, at: c)))"/>
    """
}
func colourMark(scale: CGFloat, at c: CGPoint) -> String {
    bands.map { colour($0, scale: scale, at: c) }.joined(separator: "\n")
}

let font: CTFont = {
    let url = URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL
    let base = (CTFontManagerCreateFontDescriptorsFromURL(url) as! [CTFontDescriptor])[0]
    let wght = 0x77676874 as CFNumber
    return CTFontCreateWithFontDescriptor(
        CTFontDescriptorCreateCopyWithVariation(base, wght, 600), 100, nil)
}()
/// Text outlines with the baseline at y = 0, starting at x = 0.
func text(_ string: String, size: CGFloat, tracking: CGFloat = 0) -> CGPath {
    let f = CTFontCreateCopyWithAttributes(font, size, nil, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): f,
        NSAttributedString.Key(kCTKernAttributeName as String): tracking * size,
    ]))
    let out = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        for i in 0..<CTRunGetGlyphCount(run) {
            var g = CGGlyph(), p = CGPoint()
            CTRunGetGlyphs(run, CFRange(location: i, length: 1), &g)
            CTRunGetPositions(run, CFRange(location: i, length: 1), &p)
            if let glyph = CTFontCreatePathForGlyph(f, g, nil) {
                out.addPath(glyph, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: p.x, ty: 0))
            }
        }
    }
    return out
}
func filled(_ path: CGPath, _ fill: String, dx: CGFloat, dy: CGFloat) -> String {
    var t = CGAffineTransform(translationX: dx, y: dy)
    return "  <path fill=\"\(fill)\" d=\"\(d(path.copy(using: &t)!))\"/>"
}

func write(_ string: String, _ url: URL) {
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! string.write(to: url, atomically: true, encoding: .utf8)
}
func png(_ source: String, _ name: String, _ w: Int, _ h: Int) {
    let image = NSImage(data: Data(source.utf8))!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
    try! rep.representation(using: .png, properties: [:])!.write(to: branding.appending(path: name))
}

// MARK: - Mark

let centre = CGPoint(x: 256, y: 256)
let mark = svg(512, 512, colourMark(scale: 0.74, at: centre))
write(mark, branding.appending(path: "mark.svg"))
png(mark, "mark.png", 1024, 1024)
write(svg(512, 512, "  <path fill=\"currentColor\" d=\"\(d(place(cutMark(gap: 20), scale: 0.74, at: centre)))\"/>"),
      branding.appending(path: "mark-mono.svg"))

// MARK: - App icon (Icon Composer document; the system adds the shape and lighting)

let navy = (top: "#24477A", bottom: "#081731")
func srgb(_ hex: String) -> String {
    let v = Int(hex.dropFirst(), radix: 16)!
    return "srgb:" + [v >> 16, v >> 8 & 255, v & 255].map { String(format: "%.5f", Double($0) / 255) }
        .joined(separator: ",") + ",1.00000"
}
let iconCentre = CGPoint(x: 512, y: 512), iconScale: CGFloat = 1.0
for b in bands {
    write(svg(1024, 1024, colour(b, scale: iconScale, at: iconCentre)),
          iconBundle.appending(path: "Assets/\(b.name).svg"))
}
let layers = bands.reversed().map {
    "        { \"glass\" : false, \"image-name\" : \"\($0.name).svg\", \"name\" : \"\($0.name)\" }"
}.joined(separator: ",\n")
write("""
{
  "fill" : {
    "linear-gradient" : [ "\(srgb(navy.top))", "\(srgb(navy.bottom))" ]
  },
  "groups" : [
    {
      "layers" : [
\(layers)
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
      "translucency" : { "enabled" : false, "value" : 0.5 }
    }
  ],
  "supported-platforms" : { "squares" : [ "macOS" ] }
}

""", iconBundle.appending(path: "icon.json"))

// MARK: - Menu bar templates (18 pt)

let menuScale = 16 / markSize.height
let menuMark = place(cutMark(gap: 34), scale: menuScale, at: CGPoint(x: 9, y: 9))
func circle(_ c: CGPoint, _ r: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
}
let badge = CGPoint(x: 14, y: 14)
let attention = CGMutablePath()
attention.addPath(menuMark.subtracting(circle(badge, 4.7)))
attention.addPath(circle(badge, 3.2))

// The asset compiler ignores fill-opacity on a path without an explicit fill.
for (file, asset, path, opacity) in [
    ("menubar", "MenuBarReady", menuMark, ""),
    ("menubar-attention", "MenuBarAttention", attention, ""),
    ("menubar-offline", "MenuBarOffline", menuMark, " fill=\"#000\" fill-opacity=\"0.4\""),
] {
    let source = svg(18, 18, "  <path\(opacity) d=\"\(d(path))\"/>")
    write(source, branding.appending(path: "\(file).svg"))
    let imageSet = assets.appending(path: "\(asset).imageset")
    write(source, imageSet.appending(path: "\(file).svg"))
    write("""
    {
      "images" : [
        {
          "filename" : "\(file).svg",
          "idiom" : "universal"
        }
      ],
      "info" : {
        "author" : "xcode",
        "version" : 1
      },
      "properties" : {
        "preserves-vector-representation" : true,
        "template-rendering-intent" : "template"
      }
    }

    """, imageSet.appending(path: "Contents.json"))
}

// MARK: - Logo lockups

let word = text("DotSync", size: 150, tracking: -0.02)
let wordBox = word.boundingBoxOfPath
let logoHeight: CGFloat = 240, markScale: CGFloat = 208 / markSize.height
let markWidth = markSize.width * markScale
let wordX = 16 + markWidth + 44
let logoWidth = (wordX + wordBox.maxX + 16).rounded(.up)
let capHeight = CTFontGetCapHeight(CTFontCreateCopyWithAttributes(font, 150, nil, nil))
for (name, ink) in [("logo-light", "#0B1F3F"), ("logo-dark", "#F2F7FF")] {
    let body = colourMark(scale: markScale, at: CGPoint(x: 16 + markWidth / 2, y: logoHeight / 2))
        + "\n" + filled(word, ink, dx: wordX, dy: logoHeight / 2 + capHeight / 2)
    write(svg(logoWidth, logoHeight, body), branding.appending(path: "\(name).svg"))
}

// MARK: - GitHub social preview

let tagline = text("Your dotfiles, in sync across your Macs.", size: 32)
let bigWord = text("DotSync", size: 128, tracking: -0.02)
let textX: CGFloat = 498
let social = svg(1280, 640, """
  <defs><linearGradient id="bg" gradientUnits="userSpaceOnUse" x1="640" y1="0" x2="640" y2="640"><stop offset="0" stop-color="\(navy.top)"/><stop offset="1" stop-color="\(navy.bottom)"/></linearGradient></defs>
  <rect width="1280" height="640" fill="url(#bg)"/>
\(colourMark(scale: 0.62, at: CGPoint(x: 268, y: 320)))
\(filled(bigWord, "#F2F7FF", dx: textX, dy: 335))
\(filled(tagline, "#A9C4E6", dx: textX + 6, dy: 408))
""")
write(social, branding.appending(path: "social-preview.svg"))
png(social, "social-preview.png", 1280, 640)
print("Wrote \(branding.path) and \(iconBundle.path)")
