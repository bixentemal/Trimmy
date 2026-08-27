import AppKit
import ImageIO
import Vision

/// Reads image data from a pasteboard and recognizes the text it contains.
enum ImageTextRecognizer {
    /// Pasteboard types we accept, in order of preference.
    private static let imageTypes: [NSPasteboard.PasteboardType] = [
        .png,
        .tiff,
        .init("public.jpeg"),
    ]

    /// Vision reports where each line sits but strips indentation and blank space,
    /// so both are rebuilt from the recognized bounding boxes.
    private enum Layout {
        /// Fallback character width as a fraction of line height, when no line can be measured.
        static let characterWidthRatio = 0.5
        /// Indents within this many characters of each other share an indent level.
        static let indentClusterTolerance = 0.75
        /// Ignore runaway indents from stray glyphs far from the text block.
        static let maximumIndent = 16
        /// A vertical gap this many times the usual line pitch starts a new paragraph.
        static let paragraphGapRatio = 1.5
        /// Upper bound on blank lines inserted for a single gap.
        static let maximumBlankLines = 2
    }

    /// One visual line of text and where it sits in the image, in pixels with y growing upward.
    private struct Line {
        var text: String
        var rect: CGRect
    }

    struct ClipboardImage {
        let data: Data
        let type: NSPasteboard.PasteboardType
    }

    static func image(on pasteboard: NSPasteboard) -> ClipboardImage? {
        guard let type = pasteboard.availableType(from: self.imageTypes),
              let data = pasteboard.data(forType: type),
              !data.isEmpty else { return nil }
        return ClipboardImage(data: data, type: type)
    }

    static func hasImage(on pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: self.imageTypes) != nil
    }

    /// Runs Vision text recognition and rebuilds the reading order, indentation, and paragraph breaks.
    static func recognizeText(in imageData: Data) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let observations = try await request.perform(on: imageData)

        guard let pixelSize = self.pixelSize(of: imageData) else {
            // Without image dimensions there is no layout to reconstruct; keep the plain lines.
            return observations
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let lines = self.lines(from: observations, pixelSize: pixelSize)
        return self.render(lines).trimmingCharacters(in: .newlines)
    }

    private static func pixelSize(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double,
              let height = properties[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    /// Orders observations top-to-bottom and merges the ones sharing a visual line.
    private static func lines(from observations: [RecognizedTextObservation], pixelSize: CGSize) -> [Line] {
        let fragments = observations
            .compactMap { observation -> Line? in
                guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { return nil }
                let box = observation.boundingBox.cgRect
                let rect = CGRect(
                    x: box.minX * pixelSize.width,
                    y: box.minY * pixelSize.height,
                    width: box.width * pixelSize.width,
                    height: box.height * pixelSize.height)
                return Line(text: text, rect: rect)
            }
            .sorted { $0.rect.midY > $1.rect.midY }

        var lines: [Line] = []
        for fragment in fragments {
            guard var current = lines.last,
                  fragment.rect.midY >= current.rect.minY,
                  fragment.rect.midY <= current.rect.maxY
            else {
                lines.append(fragment)
                continue
            }
            // Same visual line (a column, a badge, a wrapped label): keep left-to-right order.
            if fragment.rect.minX < current.rect.minX {
                current.text = "\(fragment.text) \(current.text)"
            } else {
                current.text = "\(current.text) \(fragment.text)"
            }
            current.rect = current.rect.union(fragment.rect)
            lines[lines.count - 1] = current
        }
        return lines
    }

    private static func render(_ lines: [Line]) -> String {
        guard !lines.isEmpty else { return "" }
        let characterWidth = self.characterWidth(of: lines)
        let indents = self.indents(for: lines, characterWidth: characterWidth)
        let blankLines = self.blankLines(before: lines)

        var output: [String] = []
        for (index, line) in lines.enumerated() {
            output.append(contentsOf: Array(repeating: "", count: blankLines[index]))
            output.append(String(repeating: " ", count: indents[index]) + line.text)
        }
        return output.joined(separator: "\n")
    }

    /// Measures one character from the recognized lines themselves, so the estimate holds for any font size.
    private static func characterWidth(of lines: [Line]) -> Double {
        let widths = lines
            .filter { !$0.text.isEmpty }
            .map { $0.rect.width / Double($0.text.count) }
            .sorted()
        guard !widths.isEmpty else {
            let heights = lines.map(\.rect.height).sorted()
            return heights[heights.count / 2] * Layout.characterWidthRatio
        }
        return widths[widths.count / 2]
    }

    /// Leading spaces per line, snapping near-equal offsets so jitter cannot stagger a list.
    private static func indents(for lines: [Line], characterWidth: Double) -> [Int] {
        guard characterWidth > 0 else { return Array(repeating: 0, count: lines.count) }
        let baseX = lines.map(\.rect.minX).min() ?? 0
        let offsets = lines.map { ($0.rect.minX - baseX) / characterWidth }

        var levels: [Double] = []
        for offset in offsets.sorted() {
            guard let last = levels.last, offset - last <= Layout.indentClusterTolerance else {
                levels.append(offset)
                continue
            }
        }

        return offsets.map { offset in
            let level = levels.min { abs($0 - offset) < abs($1 - offset) } ?? 0
            return min(max(Int(level.rounded()), 0), Layout.maximumIndent)
        }
    }

    /// Blank lines to emit before each line, from vertical gaps wider than the usual line pitch.
    private static func blankLines(before lines: [Line]) -> [Int] {
        guard lines.count > 1 else { return Array(repeating: 0, count: lines.count) }
        let pitches = zip(lines, lines.dropFirst()).map { $0.rect.midY - $1.rect.midY }
        let median = pitches.sorted()[pitches.count / 2]
        guard median > 0 else { return Array(repeating: 0, count: lines.count) }

        var counts = [0]
        for pitch in pitches {
            guard pitch >= median * Layout.paragraphGapRatio else {
                counts.append(0)
                continue
            }
            let blanks = Int((pitch / median).rounded()) - 1
            counts.append(min(max(blanks, 0), Layout.maximumBlankLines))
        }
        return counts
    }
}
