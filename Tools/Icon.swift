import AppKit

// Draw at each target resolution. Coordinates use a 1024 pt square, y up.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let isSwitch = CommandLine.arguments.contains("--switch")
func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}
func wash(_ path: NSBezierPath, _ colors: [Int], angle: CGFloat = 90) {
    NSGradient(colors: colors.map { color($0) })!.draw(in: path, angle: angle)
}
func draw(_ size: Int) {
    let tile = rect(92, 92, 840, 840, 190)
    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    wash(tile, isSwitch ? [0x09212f, 0x036463, 0x12ad99] : [0x0e1232, 0x262566, 0x4d52bf], angle: 72)
    let light = isSwitch ? 0x49ffbc : 0xff7945
    let glow = NSGradient(starting: color(light, 0.88), ending: color(light, 0))!
    let pt = CGPoint(x: 512, y: 403)
    glow.draw(fromCenter: pt, radius: 0, toCenter: pt, radius: 486, options: [])
    let rim = rect(95, 95, 834, 834, 187)
    rim.lineWidth = 6
    color(0xffffff, 0.19).setStroke()
    rim.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // Five rays make the silhouette readable even in Finder's list view.
    let small = size <= 32
    let rays = NSBezierPath()
    for i in 0...4 {
        let angle = CGFloat(i) * .pi / 5 + .pi / 10
        func point(_ radius: CGFloat) -> CGPoint {
            CGPoint(x: 512 + cos(angle) * radius, y: 438 + sin(angle) * radius)
        }
        rays.move(to: point(small ? 245 : 233))
        rays.line(to: point(i == 2 ? 341 : 321))
    }
    rays.lineWidth = small ? 67 : 51
    rays.lineCapStyle = .round
    color(isSwitch ? 0xcffff0 : 0xffedb2).setStroke()
    rays.stroke()
    let sun = NSBezierPath()
    sun.appendArc(withCenter: CGPoint(x: 512, y: 433), radius: small ? 158 : 164,
                  startAngle: 0, endAngle: 180)
    sun.close()
    wash(sun, isSwitch ? [0x2ce6ce, 0xeaffdf] : [0xff962e, 0xffda59, 0xfff2b1])

    // A silver lid, dark seam and recessed thumb cutout.
    let body = rect(195, 263, 634, 132, 56)
    color(0x080e28, 0.48).setFill()
    rect(195, 247, 634, 133, 62).fill()
    wash(body, [0xa9b7e7, 0xf3f5ff, 0xbccaf8, 0xfafaff], angle: 8)
    wash(rect(191, 345, 642, 52, 26), [0xd9dcff, 0xffffff])
    if !small {
        NSGraphicsContext.saveGraphicsState()
        body.addClip()
        color(0x192050).setFill()
        rect(182, 328, 660, 15, 2).fill()
        rect(429, 304, 166, 37, 18).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        draw(n)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
