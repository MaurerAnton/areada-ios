// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CoreGraphics

public struct PdfRect: Equatable, Hashable, Sendable, Codable {
    public var left: CGFloat
    public var top: CGFloat
    public var right: CGFloat
    public var bottom: CGFloat

    public init(left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    public var width: CGFloat { right - left }
    public var height: CGFloat { bottom - top }

    public func normalized() -> PdfRect {
        PdfRect(
            left: min(left, right),
            top: min(top, bottom),
            right: max(left, right),
            bottom: max(top, bottom)
        )
    }

    public func expandedBy(_ amount: CGFloat) -> PdfRect {
        PdfRect(
            left: left - amount,
            top: top - amount,
            right: right + amount,
            bottom: bottom + amount
        )
    }

    public func contains(x: CGFloat, y: CGFloat) -> Bool {
        x >= left && x <= right && y >= top && y <= bottom
    }
}

public struct PdfTextRun: Equatable, Sendable {
    public var text: String
    public var bounds: [PdfRect]?

    public init(text: String, bounds: [PdfRect]? = nil) {
        self.text = text
        self.bounds = bounds
    }
}

public struct PdfStructuredParagraph: Equatable, Sendable {
    public var text: String
    public var isHeading: Bool

    public init(text: String, isHeading: Bool) {
        self.text = text
        self.isHeading = isHeading
    }
}

public struct PdfOutlineEntry: Equatable, Hashable, Sendable, Codable {
    public var title: String
    public var pageNumber: Int
    public var children: [PdfOutlineEntry]

    public init(title: String, pageNumber: Int, children: [PdfOutlineEntry] = []) {
        self.title = title
        self.pageNumber = pageNumber
        self.children = children
    }
}

public struct PdfSection: Equatable, Hashable, Sendable, Codable {
    public var title: String
    public var startPage: Int
    public var endPage: Int

    public init(title: String, startPage: Int, endPage: Int) {
        self.title = title
        self.startPage = startPage
        self.endPage = endPage
    }
}

public struct PdfLinkTarget: Equatable, Hashable, Sendable, Codable {
    public var bounds: [PdfRect]
    public var uri: String?
    public var pageIndex: Int?
    public var destinationX: Float?
    public var destinationY: Float?
    public var destinationZoom: Float?

    public init(
        bounds: [PdfRect],
        uri: String? = nil,
        pageIndex: Int? = nil,
        destinationX: Float? = nil,
        destinationY: Float? = nil,
        destinationZoom: Float? = nil
    ) {
        self.bounds = bounds
        self.uri = uri
        self.pageIndex = pageIndex
        self.destinationX = destinationX
        self.destinationY = destinationY
        self.destinationZoom = destinationZoom
    }
}

public struct PdfLinkLayer: Equatable, Sendable {
    public var pageWidth: Int
    public var pageHeight: Int
    public var links: [PdfLinkTarget]

    public init(pageWidth: Int, pageHeight: Int, links: [PdfLinkTarget]) {
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.links = links
    }
}

public func flattenPdfOutline(
    _ entries: [PdfOutlineEntry],
    totalCount: Int
) -> [PdfSection] {
    var flat: [PdfOutlineEntry] = []
    func traverse(_ nodes: [PdfOutlineEntry]) {
        for node in nodes {
            flat.append(node)
            traverse(node.children)
        }
    }
    traverse(entries)
    if flat.isEmpty { return [] }
    flat.sort { $0.pageNumber < $1.pageNumber }
    return flat.enumerated().map { index, entry in
        let start = max(entry.pageNumber, 0)
        let end: Int
        if index < flat.count - 1 {
            end = min(flat[index + 1].pageNumber, totalCount)
        } else {
            end = totalCount
        }
        return PdfSection(
            title: entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Section \(index + 1)"
                : entry.title,
            startPage: start,
            endPage: max(end, start + 1)
        )
    }
}

public func processPdfTextRuns(_ runs: [PdfTextRun]) -> [PdfStructuredParagraph] {
    if runs.isEmpty { return [] }

    var paragraphs: [String] = []
    var paragraphHeights: [Float] = []
    var currentLine = ""
    var currentHeights: [Float] = []

    func avgHeightForRun(_ run: PdfTextRun) -> Float {
        guard let b = run.bounds, !b.isEmpty else { return 0 }
        let sum = b.reduce(CGFloat(0)) { $0 + $1.height }
        return Float(sum / CGFloat(b.count))
    }

    func flushCurrent() {
        if !currentLine.isEmpty {
            paragraphs.append(currentLine.trimmingCharacters(in: .whitespacesAndNewlines))
            let avg: Float
            if currentHeights.isEmpty {
                avg = 0
            } else {
                avg = currentHeights.reduce(0, +) / Float(currentHeights.count)
            }
            paragraphHeights.append(avg)
            currentLine = ""
            currentHeights.removeAll()
        }
    }

    for i in 0..<runs.count {
        let run = runs[i]
        let trimmed = run.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { continue }

        let prevRun = i > 0 ? runs[i - 1] : nil

        let isPageBreak: Bool
        if let prev = prevRun, run.bounds != nil, prev.bounds != nil, i > 0 {
            isPageBreak = pdfHasPageBreak(prev, run)
        } else {
            isPageBreak = false
        }

        let isLargeGap: Bool
        if let prev = prevRun, run.bounds != nil, prev.bounds != nil {
            isLargeGap = pdfHasLargeVerticalGap(prev, run)
        } else {
            isLargeGap = false
        }

        if isPageBreak || isLargeGap {
            flushCurrent()
        }

        if !currentLine.isEmpty {
            currentLine.append("\n")
        }
        currentLine.append(trimmed)
        currentHeights.append(avgHeightForRun(run))
    }
    flushCurrent()

    if paragraphs.isEmpty { return [] }

    let avgLength = paragraphs.isEmpty
        ? 100.0
        : paragraphs.map { Double($0.count) }.reduce(0, +) / Double(paragraphs.count)
    let headingThreshold = min(max(avgLength * 0.4, 10.0), 120.0)
    let positiveHeights = paragraphHeights.filter { $0 > 0 }
    let avgParaHeight: Float = positiveHeights.isEmpty
        ? 0
        : positiveHeights.reduce(0, +) / Float(positiveHeights.count)

    return paragraphs.enumerated().map { idx, para in
        let trimmed = para.trimmingCharacters(in: .whitespacesAndNewlines)
        let isShort = Double(trimmed.count) < headingThreshold
        let hasNoNewlines = !trimmed.contains("\n")
        let startsWithCapital = trimmed.first?.isUppercase == true
        let paraHeight = idx < paragraphHeights.count ? paragraphHeights[idx] : 0
        let isLargeFont = paraHeight > 0 && avgParaHeight > 0 && paraHeight > avgParaHeight * 1.32
        let isLikelyHeading = (isShort && hasNoNewlines && (startsWithCapital || isLargeFont) && trimmed.count > 2)
            || (isLargeFont && isShort)
        return PdfStructuredParagraph(text: trimmed, isHeading: isLikelyHeading)
    }
}

private func pdfHasPageBreak(_ prev: PdfTextRun, _ current: PdfTextRun) -> Bool {
    guard let prevBounds = prev.bounds, let currBounds = current.bounds,
          !prevBounds.isEmpty, !currBounds.isEmpty else {
        return false
    }
    let prevBottom = prevBounds.map(\.bottom).max() ?? 0
    let currTop = currBounds.map(\.top).min() ?? 0
    let pageHeight = max(prevBounds.map(\.height).max() ?? 0, 100)
    return currTop < prevBottom - pageHeight * 0.5
}

private func pdfHasLargeVerticalGap(_ prev: PdfTextRun, _ current: PdfTextRun) -> Bool {
    guard let prevBounds = prev.bounds, let currBounds = current.bounds,
          !prevBounds.isEmpty, !currBounds.isEmpty else {
        return false
    }
    let prevBottom = prevBounds.map(\.bottom).max() ?? 0
    let currTop = currBounds.map(\.top).min() ?? 0
    let lineHeight: CGFloat = {
        let avg = prevBounds.reduce(CGFloat(0)) { $0 + $1.height } / CGFloat(prevBounds.count)
        return avg > 0 ? avg : 14.0
    }()
    let gap = currTop - prevBottom
    return gap > lineHeight * 1.8
}

public let PdfBaseRenderScale: Float = 1.0
public let PdfBaseRenderScaleBucket = 100

public struct PdfPageBitmapKey: Equatable, Hashable, Sendable {
    public var pageIndex: Int
    public var renderScaleBucket: Int

    public init(pageIndex: Int, renderScaleBucket: Int) {
        self.pageIndex = pageIndex
        self.renderScaleBucket = renderScaleBucket
    }
}

public func pdfRenderScaleForZoom(_ zoomScale: Float) -> Float {
    if zoomScale <= 1.15 { return 1.0 }
    if zoomScale <= 1.75 { return 1.5 }
    if zoomScale <= 2.5 { return 2.0 }
    return 3.0
}

public func pdfRenderScaleBucket(_ renderScale: Float) -> Int {
    Int((renderScale * 100.0).rounded())
}

public func trimPdfBitmapCache(
    _ cache: inout [PdfPageBitmapKey: AnyObject],
    centerKey: PdfPageBitmapKey
) {
    let keepRange = (centerKey.pageIndex - 2)...(centerKey.pageIndex + 2)
    let keysToRemove = cache.keys.filter { key in
        !(keepRange.contains(key.pageIndex)
            && (key.pageIndex == centerKey.pageIndex || key.renderScaleBucket == PdfBaseRenderScaleBucket))
    }
    for key in keysToRemove {
        cache.removeValue(forKey: key)
    }
}

public func transformedPageRect(
    containerWidth: CGFloat,
    containerHeight: CGFloat,
    baseWidth: CGFloat,
    baseHeight: CGFloat,
    scale: CGFloat,
    offsetX: CGFloat,
    offsetY: CGFloat
) -> PdfRect {
    let scaledWidth = baseWidth * scale
    let scaledHeight = baseHeight * scale
    let left = (containerWidth - scaledWidth) / 2.0 + offsetX
    let top = (containerHeight - scaledHeight) / 2.0 + offsetY
    return PdfRect(left: left, top: top, right: left + scaledWidth, bottom: top + scaledHeight)
}

public func viewPointToPdfPoint(
    x: CGFloat,
    y: CGFloat,
    containerWidth: CGFloat,
    containerHeight: CGFloat,
    baseWidth: CGFloat,
    baseHeight: CGFloat,
    scale: CGFloat,
    offsetX: CGFloat,
    offsetY: CGFloat,
    pageWidth: CGFloat,
    pageHeight: CGFloat
) -> CGPoint? {
    let imageRect = transformedPageRect(
        containerWidth: containerWidth,
        containerHeight: containerHeight,
        baseWidth: baseWidth,
        baseHeight: baseHeight,
        scale: scale,
        offsetX: offsetX,
        offsetY: offsetY
    )
    guard imageRect.contains(x: x, y: y), imageRect.width > 0, imageRect.height > 0 else {
        return nil
    }
    let nx = min(max((x - imageRect.left) / imageRect.width, 0), 1)
    let ny = min(max((y - imageRect.top) / imageRect.height, 0), 1)
    return CGPoint(x: nx * pageWidth, y: ny * pageHeight)
}

public func findPdfLinkAt(layer: PdfLinkLayer, pagePoint: CGPoint) -> PdfLinkTarget? {
    let flippedY = CGFloat(layer.pageHeight) - pagePoint.y
    var candidates: [CGPoint] = [pagePoint]
    if abs(flippedY - pagePoint.y) > 0.001 {
        candidates.append(CGPoint(x: pagePoint.x, y: flippedY))
    }
    let hitSlop = min(max(CGFloat(layer.pageWidth) * 0.012, 4), 18)
    for point in candidates {
        if let match = layer.links.first(where: { link in
            link.bounds.contains(where: { rect in
                rect.normalized().expandedBy(hitSlop).contains(x: point.x, y: point.y)
            })
        }) {
            return match
        }
    }
    return nil
}

public func bestPdfBitmapForPage<T>(_ cache: [PdfPageBitmapKey: T], pageIndex: Int) -> T? {
    cache
        .filter { $0.key.pageIndex == pageIndex }
        .max { $0.key.renderScaleBucket < $1.key.renderScaleBucket }?
        .value
}
