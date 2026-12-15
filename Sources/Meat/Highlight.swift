import AppKit

final class TargetOverlay: NSView {
    var target = CGPoint.zero
    var caption = ""
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let ring = NSBezierPath(ovalIn: NSRect(x: target.x - 19, y: target.y - 19, width: 38, height: 38))
        NSColor.systemBlue.withAlphaComponent(0.18).setFill()
        ring.fill()
        NSColor.white.setStroke()
        ring.lineWidth = 7
        ring.stroke()
        NSColor.systemBlue.setStroke()
        ring.lineWidth = 4
        ring.stroke()
        guard !caption.isEmpty else { return }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let title = NSAttributedString(string: caption, attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: NSColor.white, .paragraphStyle: paragraph
        ])
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let size = title.boundingRect(with: CGSize(width: 216, height: 36), options: options).integral.size
        let x = min(max(120, target.x), bounds.width - 120)
        let y = target.y < 85 ? target.y + 54 : target.y - 54
        let rect = CGRect(x: x - size.width / 2, y: y - 18, width: size.width, height: 36)
        let box = rect.insetBy(dx: -10, dy: (36 - min(36, size.height)) / 2 - 6)
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10).fill()
        title.draw(with: box.insetBy(dx: 10, dy: 6), options: options)
    }
}
