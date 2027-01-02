import AppKit

// The rows of the menu that AppKit does not draw. It hands a custom view the bare row, so each one
// repeats the inset a standard title has. The menu works out one width for all of them.
@MainActor
enum MenuRowMetrics {
    static let rowHeight: CGFloat = 24
    static let titleInset: CGFloat = 14
    static let labelHeight: CGFloat = 18
    // NSTextField keeps 2pt free on each side of the text. A label only as wide as its
    // text gets the last glyph shaved off.
    static let labelPadding: CGFloat = 4
    // Above and below every line.
    static let dividerSpace: CGFloat = 6
    // A heading sits as far below a line as the text of an ordinary row does.
    static let headingHeight: CGFloat = 20
    static let disclosureSize: CGFloat = 16
    static let arrowStyle = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
    // Plainly gray next to the rows, or headings read as one more of them. Still a little stronger
    // than the system's gray, which fades when a bright wallpaper shines through the menu.
    static let headingColor = NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor(white: isDark ? 1 : 0, alpha: isDark ? 0.5 : 0.52)
    }
    static let gap: CGFloat = 8
    static let iconColumn: CGFloat = 16
    static let iconPoint: CGFloat = 13
    static let minWidth: CGFloat = 200
    static let maxWidth: CGFloat = 320
    static let slack: CGFloat = 16
    // Matches the highlight AppKit draws behind standard menu items.
    static let highlightInset: CGFloat = 5
    static let highlightRadius: CGFloat = 8

    // Where everything at the end of a row ends, measured from the right border.
    static func endInset(trailing: CGFloat) -> CGFloat { trailing + 1 }

    // Puts an arrow so that what is drawn of it ends there. A chevron is much narrower than its box.
    static func arrowFrame(_ image: NSImage?, width: CGFloat, trailing: CGFloat, y: CGFloat) -> NSRect {
        let size = disclosureSize
        guard let image else { return NSRect(x: width - trailing - size, y: y, width: size, height: size) }
        let drawnEnd = (size - image.size.width) / 2 + StatusMenu.inkBounds(image).maxX
        return NSRect(x: width - endInset(trailing: trailing) - drawnEnd, y: y, width: size, height: size)
    }
}

// Background of a disclosure row. AppKit neither highlights nor clicks custom view items,
// so the view takes every mouse event in the row and draws the menu highlight itself.
// The triangle only shows the state; it stays a real button for keyboard and VoiceOver.
@MainActor
final class DisclosureRowView: NSView {
    var onClick: (() -> Void)?
    var isHighlighted = false {
        didSet { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick?()
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return onClick != nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isHighlighted else { return }
        // The menu row is a little wider than the view we hand to AppKit. Fill the whole row,
        // so the right edge lines up with the highlight of standard items.
        var row = bounds
        row.size.width = superview?.bounds.width ?? bounds.width
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: row.insetBy(dx: MenuRowMetrics.highlightInset, dy: 0),
                     xRadius: MenuRowMetrics.highlightRadius,
                     yRadius: MenuRowMetrics.highlightRadius).fill()
    }
}

// The name of the app, with the gear that leads to the settings at the end. The whole row takes the
// click, because the gear alone is a small target. Nothing is drawn behind it
// when the pointer is there.
@MainActor
final class HeaderRow {
    let item = NSMenuItem()
    private let container = DisclosureRowView()
    private let label: NSTextField
    private let gear = NSImageView()

    init(_ title: String, spoken: String, onClick: @escaping () -> Void) {
        label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        label.textColor = .labelColor
        gear.image = GearIcon.image(size: 15)
        gear.imageScaling = .scaleNone
        gear.contentTintColor = .labelColor
        container.onClick = onClick
        container.setAccessibilityElement(true)
        container.setAccessibilityRole(.button)
        container.setAccessibilityLabel(spoken)
        container.addSubview(label)
        container.addSubview(gear)
        item.view = container
    }

    func layout(width: CGFloat) {
        let height = MenuRowMetrics.rowHeight
        container.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let size = gear.image?.size ?? .zero
        let ink = gear.image.map(StatusMenu.inkBounds) ?? .zero
        // As far from the right border as the name is from the left one, where the lines end too,
        // and not where the other rows end: in the corner the difference shows. A label keeps 2pt
        // free before its text, and the menu is up to 2pt wider than the row. Whole points, or
        // the thin lines go soft on a display that is not Retina.
        gear.frame = NSRect(x: (width - MenuRowMetrics.titleInset - 1 - ink.maxX).rounded(),
                            y: (height / 2 - ink.midY).rounded(.up), width: size.width, height: size.height)
        label.frame = NSRect(x: MenuRowMetrics.titleInset, y: (height - MenuRowMetrics.labelHeight) / 2,
                             width: gear.frame.minX - MenuRowMetrics.titleInset, height: MenuRowMetrics.labelHeight)
    }

}

// The title of the settings page, which leads back.
@MainActor
final class BackRow {
    let item = NSMenuItem()
    private let container = DisclosureRowView()
    private let label: NSTextField
    private let arrow = NSImageView()

    init(_ title: String, onClick: @escaping () -> Void) {
        label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        arrow.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)?
            .withSymbolConfiguration(MenuRowMetrics.arrowStyle)
        container.onClick = onClick
        container.setAccessibilityElement(true)
        container.setAccessibilityRole(.button)
        container.setAccessibilityLabel(MenuText.back.text)
        container.addSubview(arrow)
        container.addSubview(label)
        item.view = container
        setHighlighted(false)
    }

    func setHighlighted(_ value: Bool) {
        container.isHighlighted = value
        label.textColor = value ? .selectedMenuItemTextColor : .labelColor
        arrow.contentTintColor = label.textColor
    }

    func layout(width: CGFloat) {
        let height = MenuRowMetrics.rowHeight
        container.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let size = arrow.image?.size ?? .zero
        arrow.frame = NSRect(x: MenuRowMetrics.titleInset, y: (height - size.height) / 2, width: size.width, height: size.height)
        label.frame = NSRect(x: arrow.frame.maxX + 5, y: (height - MenuRowMetrics.labelHeight) / 2,
                             width: width - arrow.frame.maxX - 5 - MenuRowMetrics.titleInset, height: MenuRowMetrics.labelHeight)
    }

}

// A row that unfolds the rows below it in the same menu. The triangle sits at the end.
@MainActor
final class DisclosureRow {
    let item = NSMenuItem()

    private let container = DisclosureRowView()
    private let label = NSTextField(labelWithString: "")
    private let triangle = NSButton()

    init(title: String, target: AnyObject, action: Selector) {
        label.stringValue = title
        label.font = .menuFont(ofSize: 0)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail

        // A plain button with a symbol and not the system's disclosure bezel, whose gray cannot be
        // changed and all but disappears when a bright wallpaper shines through the menu. It keeps
        // the state and the accessibility role of the system's one, and draws nothing of its own
        // when it is pressed or on.
        triangle.setButtonType(.onOff)
        triangle.isBordered = false
        triangle.title = ""
        triangle.imagePosition = .imageOnly
        triangle.contentTintColor = .labelColor
        (triangle.cell as? NSButtonCell)?.showsStateBy = []
        (triangle.cell as? NSButtonCell)?.highlightsBy = []
        triangle.setAccessibilityRole(.disclosureTriangle)
        triangle.target = target
        triangle.action = action
        setExpanded(false)

        // A click anywhere sends the same action the triangle would.
        container.onClick = { [triangle] in
            triangle.sendAction(triangle.action, to: triangle.target)
        }

        container.addSubview(label)
        container.addSubview(triangle)
        item.view = container
    }

    var title: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    // Kept here and not read from the button: a click has already flipped the button's own state.
    private(set) var isExpanded = false

    func setExpanded(_ value: Bool) {
        isExpanded = value
        triangle.state = value ? .on : .off
        triangle.image = NSImage(systemSymbolName: value ? "chevron.down" : "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(MenuRowMetrics.arrowStyle)
        placeTriangle()
        triangle.setAccessibilityLabel((value ? MenuText.collapse : .expand).text)
    }

    func setHighlighted(_ value: Bool) {
        guard container.isHighlighted != value else { return }
        container.isHighlighted = value
        label.textColor = value ? .selectedMenuItemTextColor : .labelColor
        triangle.contentTintColor = label.textColor
    }

    func layout(width: CGFloat, trailing: CGFloat) {
        let height = MenuRowMetrics.rowHeight
        container.frame = NSRect(x: 0, y: 0, width: width, height: height)
        self.trailing = trailing
        placeTriangle()
        label.frame = NSRect(x: MenuRowMetrics.titleInset,
                             y: (height - MenuRowMetrics.labelHeight) / 2,
                             width: width - trailing - MenuRowMetrics.disclosureSize - MenuRowMetrics.gap - MenuRowMetrics.titleInset,
                             height: MenuRowMetrics.labelHeight)
    }

    private var trailing: CGFloat = 0

    private func placeTriangle() {
        triangle.frame = MenuRowMetrics.arrowFrame(triangle.image, width: container.frame.width, trailing: trailing,
                                                   y: (MenuRowMetrics.rowHeight - MenuRowMetrics.disclosureSize) / 2)
    }
}

// One thing left to do, at the top of the menu. The number sits in a circle: filled for the step
// to do now, an outline and paler text for the ones after it. All of them can be clicked, so all
// of them highlight alike.
@MainActor
final class StepRow {
    let item = NSMenuItem()
    private let container = DisclosureRowView()
    private let circle = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let note = NSTextField(labelWithString: "")
    private let arrow = NSImageView()
    // Shown from the next show(number:) on.
    var text: String
    private var isHighlighted = false

    private(set) var number: Int?
    private(set) var isCurrent = false

    // Where the text starts, with or without a number in front of it.
    static let textInset: CGFloat = MenuRowMetrics.titleInset + 2 + MenuRowMetrics.iconColumn + 4
    static let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
    static let currentFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
    private static let noteHeight: CGFloat = 14

    // No arrow for a step that neither leaves the menu for somewhere else nor opens a section.
    init(_ text: String, note: String? = nil, arrow symbol: String?, onClick: @escaping () -> Void) {
        self.text = text
        label.stringValue = text
        self.note.stringValue = note ?? ""
        self.note.font = .menuFont(ofSize: NSFont.smallSystemFontSize)
        self.note.isHidden = note == nil
        arrow.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }?
            .withSymbolConfiguration(MenuRowMetrics.arrowStyle)
        container.onClick = onClick
        container.setAccessibilityElement(true)
        container.setAccessibilityRole(.button)
        for view in [circle, label, self.note, arrow] { container.addSubview(view) }
        item.view = container
        show(number: nil)
    }

    // The first step is the one to do now. nil for something optional.
    func show(number: Int?) {
        self.number = number
        isCurrent = number == 1
        label.stringValue = text
        circle.image = number.flatMap {
            NSImage(systemSymbolName: isCurrent ? "\($0).circle.fill" : "\($0).circle", accessibilityDescription: nil)
        }?.withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        label.font = isCurrent ? Self.currentFont : Self.font
        let name: String
        if let number {
            name = (isCurrent ? MenuText.currentStep : .step).text(String(number), text)
        } else {
            name = text
        }
        container.setAccessibilityLabel(name)
        applyColors()
    }

    func setHighlighted(_ value: Bool) {
        isHighlighted = value
        container.isHighlighted = value
        applyColors()
    }

    // The digit is cut out of the filled circle, so it takes the color of the menu: dark on white
    // in dark mode, light on black in light mode.
    private func applyColors() {
        let color: NSColor = isHighlighted ? .selectedMenuItemTextColor : isCurrent ? .labelColor : .secondaryLabelColor
        label.textColor = color
        circle.contentTintColor = color
        arrow.contentTintColor = color
        note.textColor = isHighlighted ? color : .secondaryLabelColor
    }

    func layout(width: CGFloat, trailing: CGFloat) {
        let extra = note.isHidden ? 0 : Self.noteHeight
        container.frame = NSRect(x: 0, y: 0, width: width, height: MenuRowMetrics.rowHeight + extra)
        let size = MenuRowMetrics.iconColumn
        let iconY = extra + (MenuRowMetrics.rowHeight - size) / 2
        circle.frame = NSRect(x: MenuRowMetrics.titleInset + 2, y: iconY, width: size, height: size)
        arrow.frame = MenuRowMetrics.arrowFrame(arrow.image, width: width, trailing: trailing, y: iconY)
        label.frame = NSRect(x: Self.textInset, y: extra + (MenuRowMetrics.rowHeight - MenuRowMetrics.labelHeight) / 2,
                             width: arrow.frame.minX - Self.textInset, height: MenuRowMetrics.labelHeight)
        note.frame = NSRect(x: Self.textInset, y: 3, width: width - Self.textInset - MenuRowMetrics.titleInset,
                            height: Self.noteHeight)
    }
}

// A switch that can also keep the menu open, which a standard item cannot. Looks like the switches
// made of standard items: the state is written at the end of the row, paler when it is off.
@MainActor
final class SwitchRow {
    let item = NSMenuItem()
    private let container = DisclosureRowView()
    private let label = NSTextField(labelWithString: "")
    private let state = NSTextField(labelWithString: "")
    private var title: String
    private var isOn = false
    private var isHighlighted = false
    private var right: CGFloat = 0
    // Off: the row only tells something. It neither highlights nor takes a click.
    var isClickable = true

    init(_ title: String, onClick: @escaping () -> Void) {
        self.title = title
        label.stringValue = title
        container.onClick = { [weak self] in if self?.isClickable == true { onClick() } }
        container.setAccessibilityElement(true)
        container.setAccessibilityRole(.button)
        for text in [label, state] {
            text.font = .menuFont(ofSize: 0)
            container.addSubview(text)
        }
        item.view = container
    }

    func show(_ text: String, isOn: Bool) {
        state.stringValue = text
        self.isOn = isOn
        container.setAccessibilityLabel("\(title), \(text)")
        applyColors()
        placeTexts()
    }

    func setHighlighted(_ value: Bool) {
        let value = value && isClickable
        isHighlighted = value
        container.isHighlighted = value
        applyColors()
    }

    // A title that says what a click will do, and the keys that do the same at the end.
    func show(title: String, keys: String) {
        self.title = title
        label.stringValue = title
        show(keys, isOn: false)
    }

    static func color(isOn: Bool) -> NSColor { isOn ? .labelColor : .secondaryLabelColor }

    private func applyColors() {
        label.textColor = isHighlighted ? .selectedMenuItemTextColor : .labelColor
        state.textColor = isHighlighted ? .selectedMenuItemTextColor : Self.color(isOn: isOn)
    }

    private func placeTexts() {
        let y = (MenuRowMetrics.rowHeight - MenuRowMetrics.labelHeight) / 2
        // Key symbols come from another font and run a little past the width they report.
        let width = ceil(state.intrinsicContentSize.width) + 2
        state.frame = NSRect(x: right + 2 - width, y: y, width: width, height: MenuRowMetrics.labelHeight)
        label.frame = NSRect(x: MenuRowMetrics.titleInset, y: y,
                             width: max(0, state.frame.minX - MenuRowMetrics.titleInset), height: MenuRowMetrics.labelHeight)
    }

    func layout(width: CGFloat, trailing: CGFloat) {
        container.frame = NSRect(x: 0, y: 0, width: width, height: MenuRowMetrics.rowHeight)
        right = width - MenuRowMetrics.endInset(trailing: trailing)
        placeTexts()
    }
}

// One configuration in the unfolded list, with a checkmark at the end when it is in use. A custom row
// like the others: AppKit drops what stands behind a tab when it lays out a standard item in a menu
// that is already open. A state image would push every title of the menu to the right.
@MainActor
final class ChoiceRow {
    let item = NSMenuItem()
    private let container = DisclosureRowView()
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let checkmark = NSImageView()
    private let isUsable: Bool
    static let textInset = MenuRowMetrics.titleInset + MenuRowMetrics.iconColumn + 6

    init(_ name: String, spoken: String, isUsable: Bool, isSelected: Bool, width: CGFloat, trailing: CGFloat, onClick: @escaping () -> Void) {
        self.isUsable = isUsable
        container.onClick = isUsable ? onClick : nil
        container.setAccessibilityElement(true)
        container.setAccessibilityRole(.button)
        container.setAccessibilityLabel(spoken)
        container.setAccessibilityEnabled(isUsable)
        icon.image = NSImage(systemSymbolName: isUsable ? "keyboard" : "exclamationmark.triangle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: MenuRowMetrics.iconPoint, weight: .regular))
        checkmark.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(MenuRowMetrics.arrowStyle)
        checkmark.isHidden = !isSelected
        label.stringValue = name
        label.font = .menuFont(ofSize: 0)
        let height = MenuRowMetrics.rowHeight, size = MenuRowMetrics.iconColumn
        container.frame = NSRect(x: 0, y: 0, width: width, height: height)
        icon.frame = NSRect(x: MenuRowMetrics.titleInset + 2, y: (height - size) / 2, width: size, height: size)
        checkmark.frame = MenuRowMetrics.arrowFrame(checkmark.image, width: width, trailing: trailing, y: (height - size) / 2)
        label.frame = NSRect(x: Self.textInset, y: (height - MenuRowMetrics.labelHeight) / 2,
                             width: checkmark.frame.minX - Self.textInset, height: MenuRowMetrics.labelHeight)
        for view in [icon, label, checkmark] { container.addSubview(view) }
        item.view = container
        item.isEnabled = isUsable
        setHighlighted(false)
    }

    func setHighlighted(_ value: Bool) {
        container.isHighlighted = value && isUsable
        label.textColor = !isUsable ? .tertiaryLabelColor : value ? .selectedMenuItemTextColor : .labelColor
        icon.contentTintColor = label.textColor
        checkmark.contentTintColor = label.textColor
    }
}

// The line between the groups of the menu, and between an expanded section and the rows below it.
// Drawn by a view, because inserting a separator item into an open menu makes AppKit cut the
// titles around it, and because the system leaves uneven room around its own.
final class DividerRow: NSView {
    static let height = MenuRowMetrics.dividerSpace * 2 + 1

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.set()
        NSRect(x: MenuRowMetrics.titleInset, y: bounds.midY - 0.5,
               width: bounds.width - MenuRowMetrics.titleInset * 2, height: 1).fill()
    }
}

// Text only: the status line, the headings and plain facts. Never highlights.
@MainActor
final class InfoRow {
    let item = NSMenuItem()
    let label = NSTextField(labelWithString: "")
    private static let secondLine: CGFloat = 16
    // Where other rows have the state of their switch.
    private let value = NSTextField(labelWithString: "")
    private let container = NSView()

    private let height: CGFloat
    private let indent: CGFloat
    private var lines = 1

    init(_ text: String = "", value: String = "", height: CGFloat? = nil, indent: CGFloat = 0, font: NSFont = .menuFont(ofSize: 0), color: NSColor = .secondaryLabelColor) {
        self.height = height ?? MenuRowMetrics.rowHeight
        self.indent = indent
        label.stringValue = text
        label.font = font
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        self.value.stringValue = value
        self.value.font = font
        self.value.textColor = color
        container.addSubview(label)
        container.addSubview(self.value)
        item.view = container
    }

    var valueText: String { value.stringValue }

    // One line, or two when it takes them. What does not fit in two ends with an ellipsis.
    func show(_ text: String, width: CGFloat) {
        let room = width - MenuRowMetrics.titleInset * 2 - indent
        let isWide = (text as NSString).size(withAttributes: [.font: label.font ?? .menuFont(ofSize: 0)]).width
            > room - MenuRowMetrics.labelPadding
        // Chinese has no spaces to break at. At the comma, what happened and what to do get a
        // line each.
        label.stringValue = isWide ? text.replacingOccurrences(of: "，", with: "\n") : text
        lines = isWide ? 2 : 1
        label.usesSingleLineMode = false
        label.maximumNumberOfLines = 2
        label.cell?.wraps = true
        label.cell?.truncatesLastVisibleLine = true
        label.lineBreakMode = .byWordWrapping
        layout(width: width)
    }

    // The value keeps to the edge the ends of all other rows share.
    func layout(width: CGFloat, trailing: CGFloat) {
        layout(width: width)
        let needed = ceil(value.intrinsicContentSize.width)
        value.frame = NSRect(x: width - MenuRowMetrics.endInset(trailing: trailing) - needed, y: label.frame.minY,
                             width: needed, height: label.frame.height)
        label.frame.size.width = value.frame.minX - label.frame.minX
    }

    func layout(width: CGFloat) {
        let extra = lines == 2 ? Self.secondLine : 0
        container.frame = NSRect(x: 0, y: 0, width: width, height: height + extra)
        // Measured from the top, so that a lower row only loses room below its text.
        label.frame = NSRect(x: MenuRowMetrics.titleInset + indent,
                             y: height - (MenuRowMetrics.rowHeight + MenuRowMetrics.labelHeight) / 2,
                             width: width - MenuRowMetrics.titleInset * 2 - indent,
                             height: MenuRowMetrics.labelHeight + extra)
    }
}
