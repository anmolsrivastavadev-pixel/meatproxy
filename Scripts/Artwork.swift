import AppKit

// A continuous waveform folded into a lowercase m.
for points in [16, 32, 128, 256, 512] {
    for factor in 1...2 {
        let n = points * factor
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let canvas = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = canvas
        let g = canvas.cgContext
        g.scaleBy(x: CGFloat(n)/100, y: CGFloat(n)/100)
        let tile = NSBezierPath(roundedRect: NSRect(x: 6,y: 6,width: 88,height: 88), xRadius: 21, yRadius: 21)
        NSGradient(starting: NSColor(srgbRed: 0.26,green: 0.15,blue: 0.52,alpha: 1),
                   ending: NSColor(srgbRed: 0.045,green: 0.025,blue: 0.12,alpha: 1))!.draw(in: tile, angle: -67)
        let mark = NSBezierPath()
        mark.move(to: .init(x: 21,y: 36))
        mark.line(to: .init(x: 30,y: 62))
        mark.curve(to: .init(x: 42,y: 62), controlPoint1: .init(x: 33,y: 72), controlPoint2: .init(x: 40,y: 72))
        mark.line(to: .init(x: 48,y: 36))
        mark.line(to: .init(x: 58,y: 62))
        mark.curve(to: .init(x: 71,y: 62), controlPoint1: .init(x: 61,y: 72), controlPoint2: .init(x: 68,y: 72))
        mark.line(to: .init(x: 78,y: 36))
        mark.lineWidth = 9
        mark.lineJoinStyle = .round
        mark.lineCapStyle = .round
        NSColor(srgbRed: 1,green: 0.61,blue: 0.49,alpha: 1).setStroke()
        mark.stroke()
        canvas.flushGraphics()
        let file = "icon_\(points)x\(points)" + (factor == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to:
            URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(file))
    }
}
