// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CoreGraphics
import PDFKit
import UIKit

private let PdfRenderScale: CGFloat = 1.5
private let PdfRenderScaleLegacy: CGFloat = 1.15
private let PdfMaxRenderWidthPx: CGFloat = 3200
private let PdfMaxRenderWidthPxLegacy: CGFloat = 2048
private let PdfMaxBitmapPixels: CGFloat = 8_500_000
private let PdfMaxBitmapPixelsLegacy: CGFloat = 4_500_000
private let PdfLinkFallbackMaxBytes = 8 * 1024 * 1024
private let PdfNumberPattern = #"[-+]?(?:\d+\.?\d*|\.\d+)"#

private let pdfObjectRegex = try! NSRegularExpression(pattern: #"(\d+)\s+\d+\s+obj(.*?)endobj"#, options: [.dotMatchesLineSeparators])
private let pdfCatalogTypeRegex = try! NSRegularExpression(pattern: #"/Type\s*/Catalog\b"#, options: [])
private let pdfPageTypeRegex = try! NSRegularExpression(pattern: #"/Type\s*/Page\b"#, options: [])
private let pdfPagesTypeRegex = try! NSRegularExpression(pattern: #"/Type\s*/Pages\b"#, options: [])
private let pdfPagesRefRegex = try! NSRegularExpression(pattern: #"/Pages\s+(\d+)\s+\d+\s+R"#, options: [])
private let pdfKidsRegex = try! NSRegularExpression(pattern: #"/Kids\s*\[(.*?)]"#, options: [.dotMatchesLineSeparators])
private let pdfLinkSubtypeRegex = try! NSRegularExpression(pattern: #"/Subtype\s*/Link\b"#, options: [])
private let pdfMediaBoxRegex = try! NSRegularExpression(pattern: #"/MediaBox\s*\[\s*(\#(PdfNumberPattern))\s+(\#(PdfNumberPattern))\s+(\#(PdfNumberPattern))\s+(\#(PdfNumberPattern))\s*]"#, options: [])
private let pdfAnnotsRegex = try! NSRegularExpression(pattern: #"/Annots\s*\[(.*?)]"#, options: [.dotMatchesLineSeparators])
private let pdfObjRefRegex = try! NSRegularExpression(pattern: #"(\d+)\s+\d+\s+R"#, options: [])
private let pdfRectRegex = try! NSRegularExpression(pattern: #"/Rect\s*\[\s*(\#(PdfNumberPattern))\s+(\#(PdfNumberPattern))\s+(\#(PdfNumberPattern))\s+(\#(PdfNumberPattern))\s*]"#, options: [])
private let pdfDirectDestRegex = try! NSRegularExpression(pattern: #"/Dest\s*\[\s*(\d+)\s+\d+\s+R\s*/([A-Za-z]+)\s*([^]]*)]"#, options: [.dotMatchesLineSeparators])
private let pdfDestValueRegex = try! NSRegularExpression(pattern: #"null|\#(PdfNumberPattern)"#, options: [.caseInsensitive])
private let pdfOutlinesRefRegex = try! NSRegularExpression(pattern: #"/Outlines\s+(\d+)\s+\d+\s+R"#, options: [])
private let pdfOutlineFirstRegex = try! NSRegularExpression(pattern: #"/First\s+(\d+)\s+\d+\s+R"#, options: [])
private let pdfOutlineNextRegex = try! NSRegularExpression(pattern: #"/Next\s+(\d+)\s+\d+\s+R"#, options: [])
private let pdfOutlineTitleRegex = try! NSRegularExpression(pattern: #"/Title\s*\(([^)]*)\)"#, options: [])
private let pdfOutlineTitleHexRegex = try! NSRegularExpression(pattern: #"/Title\s*<([0-9A-Fa-f]+)>"#, options: [])
private let pdfOutlineDestRegex = try! NSRegularExpression(pattern: #"/Dest\s*\[\s*(\d+)\s+\d+\s+R"#, options: [])

public final class PdfPageRenderer {
    private let pdfURL: URL
    private let cgDocument: CGPDFDocument
    private let pdfKitDocument: PDFDocument?
    private var closed = false

    private lazy var fallbackLinkLayers: [Int: [PdfLinkTarget]] = parseDirectDestinationLinks(from: pdfURL)
    private lazy var fallbackOutline: [PdfOutlineEntry] = parsePdfOutlines(from: pdfURL)

    public init(url: URL) throws {
        self.pdfURL = url
        guard let cgDoc = CGPDFDocument(url as CFURL), !cgDoc.isEncrypted || cgDoc.isUnlocked else {
            throw PdfRendererError.unableToRead
        }
        self.cgDocument = cgDoc
        self.pdfKitDocument = PDFDocument(url: url)
    }

    public init(data: Data) throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("areada_pdf_\(UUID().uuidString).pdf")
        try data.write(to: tmp, options: .atomic)
        self.pdfURL = tmp
        guard let cgDoc = CGPDFDocument(tmp as CFURL) else {
            throw PdfRendererError.unableToRead
        }
        self.cgDocument = cgDoc
        self.pdfKitDocument = PDFDocument(data: data)
    }

    deinit {
        close()
    }

    public var pageCount: Int {
        if closed { return 0 }
        return cgDocument.numberOfPages
    }

    public func close() {
        closed = true
    }

    public func renderPage(
        pageIndex: Int,
        widthPx: Int,
        renderScale: Float = 1.0
    ) throws -> UIImage {
        guard !closed else { throw PdfRendererError.closed }
        guard pageIndex >= 0, pageIndex < pageCount,
              let cgPage = cgDocument.page(at: pageIndex + 1) else {
            throw PdfRendererError.pageOutOfRange
        }

        let mediaBox = cgPage.getBoxRect(.mediaBox)
        let cropBox = cgPage.getBoxRect(.cropBox)
        let box = cropBox.isEmpty ? mediaBox : cropBox
        let pageWidth = max(box.width, 1)
        let pageHeight = max(box.height, 1)
        let aspectRatio = pageHeight / pageWidth
        let safeWidth = max(CGFloat(widthPx), 1)

        let legacy = ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 16
        let maxWidth = legacy ? PdfMaxRenderWidthPxLegacy : PdfMaxRenderWidthPx
        let maxPixels = legacy ? PdfMaxBitmapPixelsLegacy : PdfMaxBitmapPixels
        let baseScale = legacy ? PdfRenderScaleLegacy : PdfRenderScale
        let clampedRenderScale = max(min(CGFloat(renderScale), 3.0), 1.0)

        let rawTarget = (safeWidth * baseScale * clampedRenderScale).rounded()
        let targetWidth = min(max(rawTarget, safeWidth), maxWidth)
        let pixelCappedWidth = max((maxPixels / aspectRatio).squareRoot().rounded(), 1)
        let renderWidth = Int(min(targetWidth, pixelCappedWidth))
        let renderHeight = max(Int((CGFloat(renderWidth) * aspectRatio).rounded()), 1)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: renderWidth, height: renderHeight),
            format: format
        )
        let image = renderer.image { ctx in
            let cgCtx = ctx.cgContext
            UIColor.white.setFill()
            cgCtx.fill(CGRect(x: 0, y: 0, width: renderWidth, height: renderHeight))
            cgCtx.saveGState()
            cgCtx.translateBy(x: 0, y: CGFloat(renderHeight))
            cgCtx.scaleBy(x: CGFloat(renderWidth) / pageWidth, y: -CGFloat(renderHeight) / pageHeight)
            cgCtx.concatenate(cgPage.getDrawingTransform(.mediaBox, rect: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight), rotate: 0, preserveAspectRatio: true))
            cgCtx.drawPDFPage(cgPage)
            cgCtx.restoreGState()
        }
        return image
    }

    public func pageSize(pageIndex: Int) -> (width: Int, height: Int) {
        guard !closed, pageIndex >= 0, pageIndex < pageCount,
              let cgPage = cgDocument.page(at: pageIndex + 1) else {
            return (0, 0)
        }
        let rect = cgPage.getBoxRect(.cropBox)
        return (max(Int(rect.width.rounded()), 1), max(Int(rect.height.rounded()), 1))
    }

    public func extractText(pageIndex: Int) -> String? {
        guard !closed, pageIndex >= 0, pageIndex < pageCount else { return nil }
        if let pdfPage = pdfKitDocument?.page(at: pageIndex),
           let str = pdfPage.string,
           !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return str
        }
        // Fallback: extract raw PDF stream text runs
        let runs = extractStructuredText(pageIndex: pageIndex)
        let joined = runs.map(\.text).joined(separator: "\n")
        return joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : joined
    }

    public func extractStructuredText(pageIndex: Int) -> [PdfTextRun] {
        guard !closed, pageIndex >= 0, pageIndex < pageCount else { return [] }
        guard let pdfPage = pdfKitDocument?.page(at: pageIndex),
              let pageStr = pdfPage.string,
              !pageStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        let pageBounds = pdfPage.bounds(for: .mediaBox)
        var runs: [PdfTextRun] = []
        let nsStr = pageStr as NSString
        var idx = 0
        while idx < nsStr.length {
            let lineRange = nsStr.lineRange(for: NSRange(location: idx, length: 0))
            let lineText = nsStr.substring(with: lineRange)
            let trimmed = lineText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, let sel = pdfPage.selection(for: lineRange) {
                let bounds = sel.bounds(for: pdfPage)
                let rect = PdfRect(
                    left: bounds.minX,
                    top: pageBounds.height - bounds.maxY,
                    right: bounds.maxX,
                    bottom: pageBounds.height - bounds.minY
                )
                runs.append(PdfTextRun(text: trimmed, bounds: [rect]))
            }
            let nextIdx = lineRange.location + lineRange.length
            idx = nextIdx > idx ? nextIdx : idx + 1
        }
        if runs.isEmpty {
            return [PdfTextRun(text: pageStr, bounds: nil)]
        }
        return runs
    }

    public func extractStructuredAllText() -> [PdfTextRun] {
        guard !closed else { return [] }
        var results: [PdfTextRun] = []
        for pageIndex in 0..<pageCount {
            results.append(contentsOf: extractStructuredText(pageIndex: pageIndex))
        }
        return results
    }

    public func extractStructuredTextForPageRange(startPage: Int, endPage: Int) -> [PdfTextRun] {
        guard !closed else { return [] }
        var results: [PdfTextRun] = []
        let safeEnd = min(endPage, pageCount)
        guard startPage < safeEnd else { return [] }
        for pageIndex in startPage..<safeEnd {
            results.append(contentsOf: extractStructuredText(pageIndex: pageIndex))
        }
        return results
    }

    public func extractAllText() -> String? {
        guard !closed else { return nil }
        var parts: [String] = []
        for pageIndex in 0..<pageCount {
            if let text = extractText(pageIndex: pageIndex),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parts.append(text)
            }
        }
        let joined = parts.joined(separator: "\n\n")
        return joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : joined
    }

    public func extractTextForPageRange(startPage: Int, endPage: Int) -> String? {
        guard !closed else { return nil }
        let safeEnd = min(endPage, pageCount)
        guard startPage < safeEnd else { return nil }
        var parts: [String] = []
        for pageIndex in startPage..<safeEnd {
            if let text = extractText(pageIndex: pageIndex),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parts.append(text)
            }
        }
        let joined = parts.joined(separator: "\n\n")
        return joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : joined
    }

    public func getOutline() -> [PdfOutlineEntry] {
        guard !closed else { return [] }
        if let pdfDoc = pdfKitDocument, let root = pdfDoc.outlineRoot {
            let entries = convertOutlineNode(root)
            if !entries.isEmpty {
                return entries
            }
        }
        return fallbackOutline
    }

    private func convertOutlineNode(_ node: PDFOutline) -> [PdfOutlineEntry] {
        var result: [PdfOutlineEntry] = []
        for i in 0..<node.numberOfChildren {
            guard let child = node.child(at: i) else { continue }
            let title = (child.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let pageIndex: Int
            if let dest = child.destination, let page = dest.page, let pdfDoc = pdfKitDocument {
                pageIndex = pdfDoc.index(for: page)
            } else {
                pageIndex = 0
            }
            let children = convertOutlineNode(child)
            if !title.isEmpty {
                result.append(PdfOutlineEntry(title: title, pageNumber: pageIndex, children: children))
            }
        }
        return result
    }

    public func loadLinkLayer(pageIndex: Int) -> PdfLinkLayer? {
        guard !closed, pageIndex >= 0, pageIndex < pageCount else { return nil }
        let fallbackLinks = fallbackLinkLayers[pageIndex] ?? []
        var nativeExternal: [PdfLinkTarget] = []
        var nativeGoto: [PdfLinkTarget] = []
        var pageWidth = pageSize(pageIndex: pageIndex).width
        var pageHeight = pageSize(pageIndex: pageIndex).height

        if let pdfPage = pdfKitDocument?.page(at: pageIndex) {
            let bounds = pdfPage.bounds(for: .mediaBox)
            pageWidth = max(Int(bounds.width.rounded()), 1)
            pageHeight = max(Int(bounds.height.rounded()), 1)
            for annotation in pdfPage.annotations {
                let aBounds = annotation.bounds
                let pdfRect = PdfRect(
                    left: aBounds.minX,
                    top: bounds.height - aBounds.maxY,
                    right: aBounds.maxX,
                    bottom: bounds.height - aBounds.minY
                )
                if let url = annotation.url {
                    nativeExternal.append(PdfLinkTarget(bounds: [pdfRect], uri: url.absoluteString))
                } else if let action = annotation.action as? PDFActionGoTo,
                          let targetPage = action.destination.page,
                          let doc = pdfKitDocument {
                    let targetIdx = doc.index(for: targetPage)
                    nativeGoto.append(
                        PdfLinkTarget(
                            bounds: [pdfRect],
                            pageIndex: targetIdx,
                            destinationX: Float(action.destination.point.x),
                            destinationY: Float(action.destination.point.y),
                            destinationZoom: 1.0
                        )
                    )
                } else if let action = annotation.action as? PDFActionURL, let url = action.url {
                    nativeExternal.append(PdfLinkTarget(bounds: [pdfRect], uri: url.absoluteString))
                }
            }
        }

        if nativeExternal.isEmpty && fallbackLinks.isEmpty && nativeGoto.isEmpty {
            return nil
        }
        return PdfLinkLayer(
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            links: nativeExternal + fallbackLinks + nativeGoto
        )
    }

    // MARK: - Fallback PDF Low-Level Direct /Dest Links & Outlines Parser

    private struct PdfObjectSource {
        let id: Int
        let body: String
    }

    private struct PdfFallbackPage {
        let objectId: Int
        let width: Int
        let height: Int
        let annotationIds: [Int]
    }

    private func readPdfTextForLinkParsing(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url), data.count <= PdfLinkFallbackMaxBytes else {
            return nil
        }
        // Mask stream payloads so compressed binary streams do not match /Type /Page
        return String(data: data, encoding: .isoLatin1)
    }

    private func parseObjects(_ text: String) -> [PdfObjectSource] {
        let ns = text as NSString
        let matches = pdfObjectRegex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        var objects: [PdfObjectSource] = []
        for match in matches {
            guard match.numberOfRanges >= 3 else { continue }
            guard let id = Int(ns.substring(with: match.range(at: 1))) else { continue }
            var body = ns.substring(with: match.range(at: 2))
            // Strip stream content if present
            if let streamRange = body.range(of: "stream") {
                body = String(body[..<streamRange.lowerBound])
            }
            objects.append(PdfObjectSource(id: id, body: body))
        }
        return objects
    }

    private func firstGroupInt(_ regex: NSRegularExpression, _ text: String, group: Int = 1) -> Int? {
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > group else { return nil }
        return Int(ns.substring(with: match.range(at: group)))
    }

    private func pdfPageTreeOrder(objectsById: [Int: PdfObjectSource]) -> [Int] {
        guard let catalog = objectsById.values.first(where: { containsMatch(pdfCatalogTypeRegex, $0.body) }),
              let rootPagesId = firstGroupInt(pdfPagesRefRegex, catalog.body) else {
            return []
        }
        var visited = Set<Int>()
        func collectPageIds(_ objectId: Int) -> [Int] {
            guard visited.insert(objectId).inserted, let source = objectsById[objectId] else {
                return []
            }
            if containsMatch(pdfPageTypeRegex, source.body) && !containsMatch(pdfPagesTypeRegex, source.body) {
                return [objectId]
            }
            let ns = source.body as NSString
            guard let kidsMatch = pdfKidsRegex.firstMatch(in: source.body, options: [], range: NSRange(location: 0, length: ns.length)),
                  kidsMatch.numberOfRanges >= 2 else {
                return []
            }
            let kids = ns.substring(with: kidsMatch.range(at: 1))
            let refs = pdfObjRefRegex.matches(in: kids, options: [], range: NSRange(location: 0, length: (kids as NSString).length))
            return refs.compactMap { Int((kids as NSString).substring(with: $0.range(at: 1))) }
                .flatMap { collectPageIds($0) }
        }
        return collectPageIds(rootPagesId)
    }

    private func containsMatch(_ regex: NSRegularExpression, _ text: String) -> Bool {
        let ns = text as NSString
        return regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) != nil
    }

    private func parseDirectDestinationLinks(from url: URL) -> [Int: [PdfLinkTarget]] {
        guard let pdfText = readPdfTextForLinkParsing(url) else { return [:] }
        let objects = parseObjects(pdfText)
        guard !objects.isEmpty else { return [:] }
        let objectsById = Dictionary(objects.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let pageTreeIds = pdfPageTreeOrder(objectsById: objectsById)

        func toFallbackPage(_ source: PdfObjectSource) -> PdfFallbackPage? {
            let ns = source.body as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            let mediaBox = pdfMediaBoxRegex.firstMatch(in: source.body, options: [], range: fullRange)
            var width = 1
            var height = 1
            if let mb = mediaBox, mb.numberOfRanges >= 5 {
                let left = Float(ns.substring(with: mb.range(at: 1))) ?? 0
                let bottom = Float(ns.substring(with: mb.range(at: 2))) ?? 0
                let right = Float(ns.substring(with: mb.range(at: 3))) ?? 0
                let top = Float(ns.substring(with: mb.range(at: 4))) ?? 0
                width = max(Int((right - left).rounded()), 1)
                height = max(Int((top - bottom).rounded()), 1)
            }
            var annots: [Int] = []
            if let aMatch = pdfAnnotsRegex.firstMatch(in: source.body, options: [], range: fullRange),
               aMatch.numberOfRanges >= 2 {
                let annotsStr = ns.substring(with: aMatch.range(at: 1))
                let refs = pdfObjRefRegex.matches(in: annotsStr, options: [], range: NSRange(location: 0, length: (annotsStr as NSString).length))
                annots = refs.compactMap { Int((annotsStr as NSString).substring(with: $0.range(at: 1))) }
            }
            return PdfFallbackPage(objectId: source.id, width: width, height: height, annotationIds: annots)
        }

        let orderedPages = pageTreeIds.compactMap { id -> PdfFallbackPage? in
            guard let src = objectsById[id],
                  containsMatch(pdfPageTypeRegex, src.body),
                  !containsMatch(pdfPagesTypeRegex, src.body) else { return nil }
            return toFallbackPage(src)
        }
        let unordered = objects.filter { containsMatch(pdfPageTypeRegex, $0.body) && !containsMatch(pdfPagesTypeRegex, $0.body) }
            .compactMap(toFallbackPage)
        let pageObjects = orderedPages.isEmpty ? unordered : orderedPages
        guard !pageObjects.isEmpty else { return [:] }

        var pageIndexByObjectId: [Int: Int] = [:]
        for (idx, page) in pageObjects.enumerated() {
            pageIndexByObjectId[page.objectId] = idx
        }
        let linkAnnotations = Dictionary(
            objects.filter { containsMatch(pdfLinkSubtypeRegex, $0.body) }.map { ($0.id, $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        var linksByPage: [Int: [PdfLinkTarget]] = [:]
        for (pageIdx, page) in pageObjects.enumerated() {
            for annotId in page.annotationIds {
                guard let annotBody = linkAnnotations[annotId]?.body else { continue }
                guard let link = parseDirectDestLink(annotBody, pageIndexByObjectId: pageIndexByObjectId) else {
                    continue
                }
                linksByPage[pageIdx, default: []].append(link)
            }
        }
        return linksByPage
    }

    private func parseDirectDestLink(
        _ body: String,
        pageIndexByObjectId: [Int: Int]
    ) -> PdfLinkTarget? {
        let ns = body as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard let rectMatch = pdfRectRegex.firstMatch(in: body, options: [], range: full),
              rectMatch.numberOfRanges >= 5,
              let left = Float(ns.substring(with: rectMatch.range(at: 1))),
              let bottom = Float(ns.substring(with: rectMatch.range(at: 2))),
              let right = Float(ns.substring(with: rectMatch.range(at: 3))),
              let top = Float(ns.substring(with: rectMatch.range(at: 4))),
              let destMatch = pdfDirectDestRegex.firstMatch(in: body, options: [], range: full),
              destMatch.numberOfRanges >= 4,
              let targetObjId = Int(ns.substring(with: destMatch.range(at: 1))),
              let pageIndex = pageIndexByObjectId[targetObjId] else {
            return nil
        }
        let destType = ns.substring(with: destMatch.range(at: 2))
        let valuesStr = ns.substring(with: destMatch.range(at: 3))
        let valueMatches = pdfDestValueRegex.matches(in: valuesStr, options: [], range: NSRange(location: 0, length: (valuesStr as NSString).length))
        let values = valueMatches.map { (valuesStr as NSString).substring(with: $0.range) }

        func parseFloatOrNil(_ raw: String?) -> Float? {
            guard let raw, raw.lowercased() != "null" else { return nil }
            return Float(raw)
        }
        let dx = destType == "XYZ" && values.count > 0 ? parseFloatOrNil(values[0]) : nil
        let dy = destType == "XYZ" && values.count > 1 ? parseFloatOrNil(values[1]) : nil
        let dz = destType == "XYZ" && values.count > 2 ? parseFloatOrNil(values[2]) : nil
        return PdfLinkTarget(
            bounds: [PdfRect(left: CGFloat(left), top: CGFloat(top), right: CGFloat(right), bottom: CGFloat(bottom))],
            pageIndex: pageIndex,
            destinationX: dx,
            destinationY: dy,
            destinationZoom: dz
        )
    }

    private func parsePdfOutlines(from url: URL) -> [PdfOutlineEntry] {
        guard let pdfText = readPdfTextForLinkParsing(url) else { return [] }
        let objects = parseObjects(pdfText)
        guard !objects.isEmpty else { return [] }
        let objectsById = Dictionary(objects.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let pageTreeIds = pdfPageTreeOrder(objectsById: objectsById)
        var pageIndexByObjectId: [Int: Int] = [:]
        for (idx, id) in pageTreeIds.enumerated() {
            pageIndexByObjectId[id] = idx
        }
        guard let catalog = objectsById.values.first(where: { containsMatch(pdfCatalogTypeRegex, $0.body) }),
              let outlinesId = firstGroupInt(pdfOutlinesRefRegex, catalog.body),
              let outlinesObj = objectsById[outlinesId],
              let firstId = firstGroupInt(pdfOutlineFirstRegex, outlinesObj.body) else {
            return []
        }
        return collectOutlineSiblings(
            firstId: firstId,
            objectsById: objectsById,
            pageIndexByObjectId: pageIndexByObjectId
        )
    }

    private func collectOutlineSiblings(
        firstId: Int,
        objectsById: [Int: PdfObjectSource],
        pageIndexByObjectId: [Int: Int]
    ) -> [PdfOutlineEntry] {
        var result: [PdfOutlineEntry] = []
        var currentId: Int? = firstId
        var visited = Set<Int>()
        while let cid = currentId, visited.insert(cid).inserted {
            guard let entry = parseOutlineEntry(
                entryId: cid,
                objectsById: objectsById,
                pageIndexByObjectId: pageIndexByObjectId
            ) else { break }
            result.append(entry)
            let body = objectsById[cid]?.body ?? ""
            currentId = firstGroupInt(pdfOutlineNextRegex, body)
        }
        return result
    }

    private func parseOutlineEntry(
        entryId: Int,
        objectsById: [Int: PdfObjectSource],
        pageIndexByObjectId: [Int: Int]
    ) -> PdfOutlineEntry? {
        guard let entry = objectsById[entryId] else { return nil }
        let ns = entry.body as NSString
        let full = NSRange(location: 0, length: ns.length)

        let title: String
        if let literal = pdfOutlineTitleRegex.firstMatch(in: entry.body, options: [], range: full) {
            title = ns.substring(with: literal.range(at: 1))
        } else if let hexMatch = pdfOutlineTitleHexRegex.firstMatch(in: entry.body, options: [], range: full) {
            let hex = ns.substring(with: hexMatch.range(at: 1))
            let bytes = stride(from: 0, to: hex.count - 1, by: 2).compactMap { offset -> UInt8? in
                let start = hex.index(hex.startIndex, offsetBy: offset)
                let end = hex.index(start, offsetBy: 2)
                return UInt8(hex[start..<end], radix: 16)
            }
            title = String(bytes: bytes, encoding: .utf16BigEndian) ?? ""
        } else {
            return nil
        }

        guard let pageObjId = firstGroupInt(pdfOutlineDestRegex, entry.body),
              let pageNumber = pageIndexByObjectId[pageObjId] else {
            return nil
        }
        let children: [PdfOutlineEntry]
        if let childFirst = firstGroupInt(pdfOutlineFirstRegex, entry.body) {
            children = collectOutlineSiblings(
                firstId: childFirst,
                objectsById: objectsById,
                pageIndexByObjectId: pageIndexByObjectId
            )
        } else {
            children = []
        }
        return PdfOutlineEntry(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            pageNumber: pageNumber,
            children: children
        )
    }
}

public enum PdfRendererError: Error, LocalizedError {
    case unableToRead
    case closed
    case pageOutOfRange

    public var errorDescription: String? {
        switch self {
        case .unableToRead: return "Unable to read that PDF."
        case .closed: return "PDF renderer is closed."
        case .pageOutOfRange: return "Page out of range."
        }
    }
}
