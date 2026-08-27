import AppKit
import Testing
@testable import Trimmy

/// Renders `text` into a PNG so tests can exercise recognition without a fixture file.
func makeTextPNG(_ text: String) throws -> Data {
    let size = NSSize(width: 720, height: 200)
    let rep = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size.width),
        pixelsHigh: Int(size.height),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0))

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    (text as NSString).draw(
        at: NSPoint(x: 40, y: 60),
        withAttributes: [
            .font: NSFont.systemFont(ofSize: 72),
            .foregroundColor: NSColor.black,
        ])
    NSGraphicsContext.restoreGraphicsState()

    return try #require(rep.representation(using: .png, properties: [:]))
}

/// Renders multiple lines with monospaced text so layout reconstruction can be exercised.
func makeLayoutPNG(_ lines: [String]) throws -> Data {
    let size = NSSize(width: 900, height: 640)
    let rep = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size.width),
        pixelsHigh: Int(size.height),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0))

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    let style = NSMutableParagraphStyle()
    style.lineSpacing = 6
    (lines.joined(separator: "\n") as NSString).draw(
        in: NSRect(x: 40, y: 20, width: 820, height: 600),
        withAttributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 30, weight: .regular),
            .foregroundColor: NSColor.black,
            .paragraphStyle: style,
        ])
    NSGraphicsContext.restoreGraphicsState()

    return try #require(rep.representation(using: .png, properties: [:]))
}

struct ImageTextRecognizerTests {
    @Test
    func `recognizes text rendered into a PNG`() async throws {
        let data = try makeTextPNG("Hello world")
        let recognized = try await ImageTextRecognizer.recognizeText(in: data)
        #expect(recognized.lowercased().contains("hello"))
        #expect(recognized.lowercased().contains("world"))
    }

    @Test
    func `rebuilds indentation and paragraph breaks`() async throws {
        let data = try makeLayoutPNG([
            "Shopping list",
            "",
            "• Apples",
            "• Bread",
            "    - sourdough only",
            "",
            "Notes:",
            "  1. First item",
        ])

        let recognized = try await ImageTextRecognizer.recognizeText(in: data)
        let lines = recognized.components(separatedBy: "\n")

        func line(containing needle: String) throws -> String {
            try #require(lines.first { $0.contains(needle) })
        }
        func indent(_ line: String) -> Int {
            line.prefix { $0 == " " }.count
        }

        // Blank lines come back where the source had vertical gaps.
        let notesIndex = try #require(lines.firstIndex { $0.contains("Notes") })
        #expect(notesIndex > 0)
        #expect(lines[notesIndex - 1].isEmpty)

        // Indentation is relative: the sub-item sits further right than its parent bullet.
        let bread = try line(containing: "Bread")
        let sub = try line(containing: "sourdough")
        #expect(indent(bread) == 0)
        #expect(indent(sub) > indent(bread))
        let numbered = try line(containing: "First item")
        #expect(indent(numbered) > 0)

        // Bullet characters survive as text.
        #expect(bread.contains("•"))
    }

    @Test
    func `keeps a single-line result free of layout padding`() async throws {
        let data = try makeTextPNG("Hello world")
        let recognized = try await ImageTextRecognizer.recognizeText(in: data)
        #expect(recognized == recognized.trimmingCharacters(in: .whitespacesAndNewlines))
        #expect(recognized.contains("\n") == false)
    }

    @Test
    func `reads image data from the pasteboard`() throws {
        let pasteboard = makeTestPasteboard()
        #expect(ImageTextRecognizer.hasImage(on: pasteboard) == false)

        let data = try makeTextPNG("Hello world")
        pasteboard.setData(data, forType: .png)

        #expect(ImageTextRecognizer.hasImage(on: pasteboard))
        let image = try #require(ImageTextRecognizer.image(on: pasteboard))
        #expect(image.type == .png)
        #expect(image.data == data)
    }

    @Test
    func `ignores a text-only pasteboard`() {
        let pasteboard = makeTestPasteboard()
        pasteboard.setString("echo hi", forType: .string)
        #expect(ImageTextRecognizer.hasImage(on: pasteboard) == false)
        #expect(ImageTextRecognizer.image(on: pasteboard) == nil)
    }
}
