import AppKit

// A few words on the same glass the system puts behind a menu. 
final class HintBox: HintPanel {
    private let label: NSTextField

    private static let margin: CGFloat = 14
    private static let textWidth: CGFloat = 226

    init(text: String) {
        label = NSTextField(wrappingLabelWithString: text)
        super.init()
        label.font = .menuFont(ofSize: 0)
        label.textColor = .labelColor
        label.isSelectable = false
        let content = NSView()
        content.addSubview(label)
        let glass = NSGlassEffectView()
        // The one system menus have.
        glass.cornerRadius = 12
        glass.contentView = content
        contentView = glass

        let text = label.sizeThatFits(NSSize(width: Self.textWidth, height: .greatestFiniteMagnitude))
        let size = CGSize(width: ceil(text.width) + Self.margin * 2, height: ceil(text.height) + 16)
        setContentSize(size)
        glass.frame = CGRect(origin: .zero, size: size)
        content.frame = glass.bounds
        label.frame = CGRect(x: Self.margin, y: 8, width: ceil(text.width), height: ceil(text.height))
    }

}

// The dashed arrow, hanging free over the desktop. It stands still. One color, the one of the text
// in the menu: white in dark mode, black in light mode.
final class HintArrow: HintPanel {
    private let line = CAShapeLayer()
    private let head = CAShapeLayer()
    private static let lineWidth: CGFloat = 2.4
    private static let dash: CGFloat = 5
    private static let gap: CGFloat = 5.5

    // Layers keep the color they were given, so they get a new one when the appearance changes.
    private final class Drawing: NSView {
        var onAppearanceChange: (() -> Void)?
        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            onAppearanceChange?()
        }
    }

    var color: NSColor {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white : .black
    }

    override init() {
        super.init()
        let drawing = Drawing()
        drawing.wantsLayer = true
        drawing.onAppearanceChange = { [weak self] in self?.paint() }
        contentView = drawing
        line.fillColor = nil
        line.lineWidth = Self.lineWidth
        line.lineCap = .round
        for part in [line, head] { drawing.layer?.addSublayer(part) }
        paint()
    }

    private func paint() {
        withoutAnimation {
            line.strokeColor = color.cgColor
            head.fillColor = color.cgColor
        }
    }

    // Layers fade from one look to the next by themselves.
    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    func run(_ place: HintPlacement) {
        let area = place.ground.insetBy(dx: -12, dy: -12)
        setFrame(area, display: false)
        let points = [place.start, place.control1, place.control2, place.end, place.tip]
            .map { CGPoint(x: $0.x - area.minX, y: $0.y - area.minY) }
        withoutAnimation {
            for part in [line, head] {
                part.frame = CGRect(origin: .zero, size: area.size)
                part.contentsScale = backingScaleFactor
            }
            drawLine(from: points[0], points[1], points[2], to: points[3])
            drawHead(behind: points[3], tip: points[4])
        }
    }

    // Whole dashes only, one at either end. The gaps give way.
    private func drawLine(from start: CGPoint, _ control1: CGPoint, _ control2: CGPoint, to end: CGPoint) {
        let way = CGMutablePath()
        way.move(to: start)
        way.addCurve(to: end, control1: control1, control2: control2)
        line.path = way
        let rest = Self.length(from: start, control1, control2, to: end) - Self.dash
        let count = max(1, (rest / (Self.dash + Self.gap)).rounded())
        line.lineDashPattern = [Self.dash, rest / count - Self.dash].map { NSNumber(value: Double($0)) }
    }

    private func drawHead(behind end: CGPoint, tip: CGPoint) {
        let length = hypot(tip.x - end.x, tip.y - end.y)
        let ahead = CGVector(dx: (tip.x - end.x) / length, dy: (tip.y - end.y) / length)
        func back(_ distance: CGFloat, aside: CGFloat = 0) -> CGPoint {
            CGPoint(x: tip.x - ahead.dx * distance - ahead.dy * aside, y: tip.y - ahead.dy * distance + ahead.dx * aside)
        }

        // A dart with a V cut into its tail. Every edge is straight, every corner round.
        let point = -Self.taken(offCorner: 2 * atan(Self.headWidth / 2 / Self.headLength), radius: Self.pointRadius)
        let tail = point + Self.headLength, notch = tail - Self.notchDepth
        let left = back(tail, aside: Self.headWidth / 2), right = back(tail, aside: -Self.headWidth / 2)
        let shape = CGMutablePath()
        shape.move(to: back(point + Self.headLength / 2, aside: Self.headWidth / 4))
        for (corner, next, radius) in [(left, back(notch), Self.tailRadius), (back(notch), right, Self.notchRadius),
                                       (right, back(point), Self.tailRadius), (back(point), left, Self.pointRadius)] {
            shape.addArc(tangent1End: corner, tangent2End: next, radius: radius)
        }
        shape.closeSubpath()
        head.path = shape
    }

    // Measured to the corners before they are rounded, which takes a good piece off the sharp ones:
    // what is left is about 15 long and 14 wide, with a notch of a third of the length.
    private static let headLength: CGFloat = 21
    private static let headWidth: CGFloat = 20
    private static let notchDepth: CGFloat = 10
    private static let pointRadius: CGFloat = 1.5
    private static let tailRadius: CGFloat = 1.2
    private static let notchRadius: CGFloat = 1

    private static func taken(offCorner angle: CGFloat, radius: CGFloat) -> CGFloat {
        radius / sin(angle / 2) - radius
    }

    private static func length(from a: CGPoint, _ b: CGPoint, _ c: CGPoint, to d: CGPoint) -> CGFloat {
        let points = (0...40).map { step -> CGPoint in
            let t = CGFloat(step) / 40, u = 1 - t
            let weights = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]
            return zip(weights, [a, b, c, d]).reduce(.zero) { CGPoint(x: $0.x + $1.0 * $1.1.x, y: $0.y + $1.0 * $1.1.y) }
        }
        return zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

}

// Neither takes clicks nor focus.
class HintPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // Level with the menu: the hint stands beside it, never on top of it.
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
