import AppKit

/// Shows where to go next: while the menu is open, an arrow beside the row in question with a few
/// words about it. A switch in the menu turns it off. Gone as soon as a demo runs.
@MainActor
final class MenuHints {
    private let menu: StatusMenu
    private var text = ""
    private var place: HintPlacement?
    private var box: HintBox?
    private var arrow: HintArrow?
    private var follower: Timer?

    init(menu: StatusMenu) {
        self.menu = menu
        menu.onOpenChange = { [weak self] in self?.menuOpenedOrClosed() }
    }

    private func menuOpenedOrClosed() {
        follower?.invalidate()
        follower = nil
        hide()
        guard menu.isOpen else { return }
        // Rows get their places only after the menu has opened and move when the list unfolds.
        // Nobody reports that, so this looks for itself for as long as the menu is open.
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(timer, forMode: .common)
        follower = timer
    }

    func update() {
        guard menu.isOpen, let hint = menu.nextHint, let window = menu.window, window.isVisible,
              let screen = window.screen else { return hide() }
        let row = hint.row.accessibilityFrame()
        guard menu.visibleArea.insetBy(dx: -2, dy: -2).contains(row) else { return hide() }
        if hint.text != text || box == nil {
            box?.orderOut(nil)
            box = HintBox(text: hint.text)
            text = hint.text
            place = nil
        }
        guard let box, let place = HintPlacement.beside(menu: window.frame, row: row, box: box.frame.size,
                                                        area: screen.visibleFrame, curve: hint.curve) else { return hide() }
        let arrow = arrow ?? HintArrow()
        self.arrow = arrow
        if place != self.place {
            self.place = place
            box.setFrameOrigin(place.box.origin)
            arrow.run(place)
        }
        if !box.isVisible { box.orderFrontRegardless() }
        if !arrow.isVisible { arrow.orderFrontRegardless() }
    }

    private func hide() {
        // Invisible at once. Taking a window off the screen can take a moment.
        for window in [box, arrow] as [NSWindow?] { window?.alphaValue = 0; window?.orderOut(nil) }
        box = nil
        arrow = nil
        place = nil
    }
}
