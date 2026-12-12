import XCTest

extension XCUIApplication {
    /// Scrolls until `element` sits whole and hittable in `band`, a part of the screen's height (0 its top, 1 its
    /// foot), as a finger does: it drags toward the end when the element is below the band and toward the start when
    /// it is above it or under the top edge, never further than the distance left and without a fling, so it cannot
    /// carry the element past the band and leave it there. Each drag waits for the frame to stop moving. The drag runs
    /// at `x`, by default in the cards' left padding, where no text or link is pressed, and away from the scroll
    /// indicator at the right edge: a drag there scrubs the list instead, as often back as forward. Fails naming the
    /// element and its frame when it does not get there.
    @MainActor func scroll(_ element: XCUIElement, into band: ClosedRange<CGFloat>, x: CGFloat = 0.07,
                           file: StaticString = #filePath, line: UInt = #line) {
        guard element.waitForExistence(timeout: 5) else { return XCTFail("no \(element) to scroll to", file: file, line: line) }
        let height = frame.height, top = height * band.lowerBound, foot = height * band.upperBound
        var place = settled(element)
        for _ in 0..<60 {
            if element.isHittable && place.minY >= top && place.maxY <= foot { return }
            // Content follows the finger: up (negative) to bring a lower element up, down to bring a higher one down.
            let distance = place.maxY > foot ? foot - place.maxY : top - place.minY
            // The first points of a drag only start it (the touch slop) and move nothing: they are added.
            // The finger starts a quarter of the band in from its edge, never on a bar at the foot or the status bar,
            // and moves at most half the band, or a quarter of the screen when the band is small.
            let span = band.upperBound - band.lowerBound, room = height * max(0.25, span / 2)
            let step = max(-room, min(room, distance + (distance < 0 ? -slop : slop)))
            let places: [CGFloat] = step < 0 ? [0.75, 0.85, 0.65, 0.55, 0.95] : [0.25, 0.15, 0.35, 0.45, 0.05]
            let start = coordinate(withNormalizedOffset: CGVector(dx: x, dy: inert(places.map { band.lowerBound + span * $0 }, x: x)))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: step)), withVelocity: .slow,
                        thenHoldForDuration: 0.2)
            place = settled(element)
        }
        XCTFail("\(element.identifier.isEmpty ? element.label : element.identifier) did not come into \(band) of the screen; it is at \(place)",
                file: file, line: line)
    }

    /// The first of `heights` (parts of the screen's height) where a press at `x` lands on no link, button, field or
    /// switch: a press-and-drag that starts on the key card's link opened Safari. Read from one snapshot of the screen.
    @MainActor private func inert(_ heights: [CGFloat], x: CGFloat) -> CGFloat {
        guard let screen = try? snapshot() else { return heights[0] }
        var controls: [CGRect] = []
        func collect(_ element: any XCUIElementSnapshot) {
            // A touch a little outside a control still reaches it: each is widened by that much.
            if [.link, .button, .textField, .secureTextField, .switch].contains(element.elementType) {
                controls.append(element.frame.insetBy(dx: -32, dy: -12))
            }
            element.children.forEach(collect)
        }
        collect(screen)
        let size = frame.size
        return heights.first { height in
            !controls.contains { $0.contains(CGPoint(x: size.width * x, y: size.height * height)) }
        } ?? heights[0]
    }

    /// Every launch of the walk but one passes these: the offer to save meals to Apple Health counts as made already,
    /// so it is not on the day after each meal logged, and saving is off, so a simulator where someone turned it on by
    /// hand writes nothing to Health during a walk. The walk of the offer itself launches without them.
    static let healthOffered = ["-healthOffered", "YES", "-healthOn", "NO"]

    /// The title's menu while the title says `text`; VoiceOver hears it as "Today, change the view".
    @MainActor func titled(_ text: String) -> XCUIElement {
        buttons.matching(NSPredicate(format: "identifier == 'periodMenu' AND label == %@", "\(text), change the view")).firstMatch
    }

    /// Opens the title's menu, as a person taps the title, and taps `item` in it: a view by its words (`Day`, `Week`,
    /// `Month`, `Year`) or `settings`. The views are a picker's items, which reach the tests with no identifier
    /// (measured: an empty one on each, while the Settings button keeps its own), so a view is found by its words.
    @MainActor func choose(_ item: String, file: StaticString = #filePath, line: UInt = #line) {
        let menu = buttons["periodMenu"]
        // The capsule that confirms a change goes five seconds after it came, and as it went the open menu closed, or a
        // tap on its item was lost (measured in two walks, each within a fraction of a second of it going). So the menu
        // opens once no capsule is up.
        _ = staticTexts["undoText"].waitForNonExistence(timeout: 10)
        scroll(menu, into: 0.04...0.6, file: file, line: line)
        menu.tap()
        let entry = item == "settings" ? buttons["settings"] : buttons.matching(NSPredicate(format: "label == %@", item)).firstMatch
        guard entry.waitForExistence(timeout: 5) else { return XCTFail("the title's menu has no \(item)", file: file, line: line) }
        // One tap. Measured: an item is hittable, in its place, as soon as it exists, and the tap waits for the app to
        // be idle. A menu still open after it fails here, saying where the item was.
        entry.tap()
        if !entry.waitForNonExistence(timeout: 5) {
            XCTFail("the tap on \(item) did not close the title's menu; the item is at \(entry.frame), hittable: \(entry.isHittable)",
                    file: file, line: line)
        }
    }

    /// Turns a nutrition card to its page named `name`, as a finger swipes across the page shown, and waits for the
    /// page to settle with its left edge in the column. `card` counts the cards from the top: the day's is 0, the
    /// waiting meal's the last. The page's name is first brought into `band`; a card at the end of the day cannot rise
    /// past the bar, so its walk gives the band down to the bar. Fails naming the page and where it is when it does not come.
    @MainActor func showPage(_ name: String, card: Int = 0, band: ClosedRange<CGFloat> = 0.1...0.5,
                             file: StaticString = #filePath, line: UInt = #line) {
        let pager = descendants(matching: .any).matching(identifier: "pages").element(boundBy: card)
        guard pager.waitForExistence(timeout: 5) else { return XCTFail("no nutrition card \(card)", file: file, line: line) }
        let names = pager.descendants(matching: .any).matching(identifier: "pageName")
        let order = names.allElementsBoundByIndex.map(\.label)
        guard let wanted = order.firstIndex(of: name) else { return XCTFail("no page \(name) in \(order)", file: file, line: line) }
        let width = frame.width
        func isShown(_ place: CGRect) -> Bool { place.minX >= 0 && place.minX < width / 2 }
        for _ in 0...order.count * 2 {
            if isShown(settled(names.element(boundBy: wanted))) { return }
            guard let shown = (0..<order.count).first(where: { isShown(names.element(boundBy: $0).frame) }) else { continue }
            // The page's name in sight, then a drag across the row under it, where no button is pressed.
            scroll(names.element(boundBy: shown), into: band, file: file, line: line)
            let forward = wanted > shown, row = names.element(boundBy: shown).frame.maxY + 24
            let start = coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: width * (forward ? 0.85 : 0.15), dy: row))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: width * (forward ? -0.6 : 0.6), dy: 0)),
                        withVelocity: .default, thenHoldForDuration: 0.1)
        }
        XCTFail("the page \(name) did not come into the card; it is at \(names.element(boundBy: wanted).frame)", file: file, line: line)
    }

    /// The points a drag moves before the content follows it, as UIKit's scroll views have it, with a little over.
    private var slop: CGFloat { 16 }

    /// The element's frame once two readings a tenth of a second apart agree, or after two seconds.
    @MainActor func settled(_ element: XCUIElement) -> CGRect {
        var last = element.frame
        for _ in 0..<20 {
            usleep(100_000)
            let now = element.frame
            if now == last { return now }
            last = now
        }
        return last
    }
}
