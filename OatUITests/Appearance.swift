import notify
import XCTest

extension XCUIDevice {
    /// Turns the running app dark or light and waits until the screen shows it and has stopped changing, so a frame
    /// named dark is dark. It signals the debug build (the debug `init` in `OatApp.swift`) and leaves the phone's own
    /// setting alone: on CI's simulator, and on a new one here, setting `appearance` changed the setting but no app
    /// redrew, restarted or not, and every dark frame of a walk came out light. An app launched after this is light
    /// again. Fails when the screen does not follow.
    @MainActor func turn(_ appearance: Appearance, file: StaticString = #filePath, line: UInt = #line) {
        let dark = appearance == .dark
        notify_post(dark ? "app.oat.Oat.walk.dark" : "app.oat.Oat.walk.light")
        var last = XCUIScreen.main.lightness
        for _ in 0..<50 {
            usleep(100_000)
            let now = XCUIScreen.main.lightness
            // Stopped changing, give or take a blinking cursor. A screen not read says nothing, so it never ends the wait.
            if let now, let last, (now < 0.5) == dark && abs(now - last) < 0.01 { return }
            last = now
        }
        XCTFail("the screen did not turn \(dark ? "dark" : "light") (lightness \(last.map { "\($0)" } ?? "unknown: no screenshot came back"))",
                file: file, line: line)
    }
}

private extension XCUIScreen {
    /// How light the screen is on the whole, from 0 (black) to 1 (white): a light screen of Oat reads about 0.8, a dark one
    /// about 0.2. Nil when no screenshot came back.
    @MainActor var lightness: Double? {
        guard let image = screenshot().image.cgImage else { return nil }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .medium
        context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let channels = pixels.enumerated().filter { $0.offset % 4 != 3 }.map { Double($0.element) }
        return channels.reduce(0, +) / Double(channels.count) / 255
    }
}
