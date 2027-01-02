import CoreGraphics

enum HintDirection { case left, right }

// How an arrow runs from the box to what it points at. Drawn to the right; mirrored for the other
// side and turned over when the box has to go above or below.
struct HintCurve: Equatable {
    // How much higher the arrow ends than it starts. Negative: the box stands above the row.
    let rise: CGFloat
    // The two points that pull the line, the first seen from its start, the second from its end.
    // The second also says where the tip points: straight away from it.
    let leave: CGVector
    let arrive: CGVector

    // Different ones, so the arrows do not all look the same. Which row gets which is fixed.
    static let shallow = HintCurve(rise: 14, leave: CGVector(dx: 10, dy: 9), arrive: CGVector(dx: -11, dy: 2))
    static let waving = HintCurve(rise: 22, leave: CGVector(dx: 16, dy: 0), arrive: CGVector(dx: -16, dy: 0))


    var turnedOver: HintCurve {
        HintCurve(rise: -rise, leave: CGVector(dx: leave.dx, dy: -leave.dy), arrive: CGVector(dx: arrive.dx, dy: -arrive.dy))
    }
}

// Where the box stands and where the arrow runs, in screen coordinates. nil when it cannot point
// at the right thing: nothing is better than a wrong arrow.
struct HintPlacement: Equatable {
    let box: CGRect
    let start: CGPoint
    let control1: CGPoint
    let control2: CGPoint
    // Where the line stops, straight behind the tip and short of its tails.
    let end: CGPoint
    let tip: CGPoint
    let direction: HintDirection

    // What the arrow lies on.
    var ground: CGRect {
        [start, control1, control2, end, tip].reduce(CGRect(origin: start, size: .zero)) {
            $0.union(CGRect(origin: $1, size: .zero))
        }.insetBy(dx: -2, dy: -2)
    }

    // Between the tip and what it points at.
    private static let tipGap: CGFloat = 5
    // Between the box and the start of the arrow.
    private static let boxGap: CGFloat = 7
    private static let arrowLength: CGFloat = 56
    // From the tip to where the line stops.
    private static let headRoom: CGFloat = 19
    private static let edge: CGFloat = 4

    // Left of the menu, or right of it if there is no room. The arrow is always in between.
    static func beside(menu: CGRect, row: CGRect, box size: CGSize, area: CGRect, curve: HintCurve) -> HintPlacement? {
        // Scrolled out of the menu.
        guard row.width > 0, menu.insetBy(dx: -2, dy: -2).contains(row) else { return nil }
        let reach = tipGap + arrowLength + boxGap + size.width
        let isLeft = menu.minX - reach >= area.minX + edge
        guard isLeft || menu.maxX + reach <= area.maxX - edge else { return nil }
        let forward: CGFloat = isLeft ? 1 : -1
        let tip = CGPoint(x: isLeft ? menu.minX - tipGap : menu.maxX + tipGap, y: row.midY)
        let startX = tip.x - forward * arrowLength
        // Both ways round are tried: the box must not leave the screen.
        for curve in [curve, curve.turnedOver] {
            let start = CGPoint(x: startX, y: tip.y - curve.rise)
            let box = CGRect(x: isLeft ? start.x - boxGap - size.width : start.x + boxGap, y: start.y - size.height / 2,
                             width: size.width, height: size.height)
            let pull = hypot(curve.arrive.dx, curve.arrive.dy)
            let end = CGPoint(x: tip.x + forward * curve.arrive.dx / pull * headRoom, y: tip.y + curve.arrive.dy / pull * headRoom)
            guard box.minY >= area.minY + edge, box.maxY <= area.maxY - edge else { continue }
            return HintPlacement(box: box, start: start,
                                     control1: CGPoint(x: start.x + forward * curve.leave.dx, y: start.y + curve.leave.dy),
                                     control2: CGPoint(x: end.x + forward * curve.arrive.dx, y: end.y + curve.arrive.dy),
                                     end: end, tip: tip, direction: isLeft ? .right : .left)
        }
        return nil
    }
}
