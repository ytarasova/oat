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
        for _ in 0..<40 {
            if element.isHittable && place.minY >= top && place.maxY <= foot { return }
            // Content follows the finger: up (negative) to bring a lower element up, down to bring a higher one down.
            let distance = place.maxY > foot ? foot - place.maxY : top - place.minY
            // The first points of a drag only start it (the touch slop) and move nothing: they are added.
            let room = height * max(0.1, band.upperBound - band.lowerBound - 0.04)
            let step = max(-room, min(room, distance + (distance < 0 ? -slop : slop)))
            // From just inside the band, so the finger never starts on a bar or the status bar.
            let start = coordinate(withNormalizedOffset: CGVector(dx: x, dy: step < 0 ? band.upperBound - 0.02 : band.lowerBound + 0.02))
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: step)), withVelocity: .slow,
                        thenHoldForDuration: 0.2)
            place = settled(element)
        }
        XCTFail("\(element.identifier.isEmpty ? element.label : element.identifier) did not come into \(band) of the screen; it is at \(place)",
                file: file, line: line)
    }

    /// The points a drag moves before the content follows it, as UIKit's scroll views have it, with a little over.
    private var slop: CGFloat { 16 }

    /// The element's frame once two readings a tenth of a second apart agree, or after two seconds.
    @MainActor private func settled(_ element: XCUIElement) -> CGRect {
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
