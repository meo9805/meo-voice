import AppKit

let root = URL(fileURLWithPath: ".build/AppIcon.iconset")
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
  for k in [1, 2] {
    let n = s * k
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let g = NSGraphicsContext.current!.cgContext
    g.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let b = NSBezierPath(
      roundedRect: NSRect(x: 83, y: 83, width: 858, height: 858), xRadius: 210, yRadius: 210)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.21)
    shadow.shadowBlurRadius = CGFloat(n) * 0.027
    shadow.shadowOffset = NSSize(width: 0, height: -CGFloat(n) * 0.014)
    shadow.set()
    NSColor.white.setFill()
    b.fill()
    NSShadow().set()
    NSGradient(colors: [
      NSColor(srgbRed: 1, green: 0.56, blue: 0.35, alpha: 1),
      NSColor(srgbRed: 0.92, green: 0.24, blue: 0.14, alpha: 1),
    ])!.draw(in: b, angle: -70)
    let violet = NSColor(srgbRed: 0.88, green: 0.26, blue: 0.13, alpha: 1)
    func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
      c.setFill()
      NSBezierPath(
        roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: w / 2, yRadius: w / 2
      ).fill()
    }
    let cat = NSBezierPath()
    cat.move(to: NSPoint(x: 223, y: 501))
    cat.curve(
      to: NSPoint(x: 246, y: 781), controlPoint1: NSPoint(x: 206, y: 642),
      controlPoint2: NSPoint(x: 216, y: 784))
    cat.curve(
      to: NSPoint(x: 410, y: 683), controlPoint1: NSPoint(x: 278, y: 789),
      controlPoint2: NSPoint(x: 359, y: 718))
    cat.curve(
      to: NSPoint(x: 614, y: 683), controlPoint1: NSPoint(x: 479, y: 699),
      controlPoint2: NSPoint(x: 544, y: 699))
    cat.curve(
      to: NSPoint(x: 778, y: 781), controlPoint1: NSPoint(x: 666, y: 718),
      controlPoint2: NSPoint(x: 746, y: 789))
    cat.curve(
      to: NSPoint(x: 801, y: 501), controlPoint1: NSPoint(x: 808, y: 784),
      controlPoint2: NSPoint(x: 818, y: 642))
    cat.curve(
      to: NSPoint(x: 512, y: 258), controlPoint1: NSPoint(x: 823, y: 338),
      controlPoint2: NSPoint(x: 703, y: 258))
    cat.curve(
      to: NSPoint(x: 223, y: 501), controlPoint1: NSPoint(x: 321, y: 258),
      controlPoint2: NSPoint(x: 201, y: 338))
    cat.close()
    g.saveGState()
    g.setShadow(
      offset: CGSize(width: 0, height: -14), blur: 22,
      color: violet.withAlphaComponent(0.55).cgColor)
    NSColor.white.setFill()
    cat.fill()
    g.restoreGState()
    let dark = NSColor(srgbRed: 0.17, green: 0.13, blue: 0.36, alpha: 1)
    for x: CGFloat in [356, 620] { pill(x, 465, 48, 94, dark) }
    for (i, h) in [42, 83, 131, 77, 42].enumerated() {
      pill(CGFloat(428 + i * 36), 400 - CGFloat(h) / 2, 24, CGFloat(h), violet)
    }
    if n >= 64 {
      for x: CGFloat in [298, 650] {
        pill(x, 422, 76, 25, NSColor(srgbRed: 1, green: 0.66, blue: 0.72, alpha: 1))
      }
    }
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(s)x\(s)" + (k == 1 ? "" : "@2x") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: root.appendingPathComponent(name))
  }
}
