// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

public struct ReadingProgress: Equatable, Sendable, Codable {
    public var uriString: String
    public var type: DocumentType
    public var epubChapterIndex: Int
    public var epubChapterCount: Int
    public var epubScrollFraction: Float
    public var pdfPageIndex: Int
    public var pdfPageCount: Int
    public var pdfZoomScale: Float
    public var pdfExtractedTextEnabled: Bool
    public var pdfExtractedTextPageIndex: Int
    public var pdfExtractedTextScrollMode: Bool
    public var pdfExtractedTextSectionIndex: Int
    public var pdfExtractedTextSectionCount: Int
    public var pdfExtractedTextScrollFraction: Float
    public var txtScrollFraction: Float
    public var updatedAt: Int64

    public init(
        uriString: String,
        type: DocumentType,
        epubChapterIndex: Int = 0,
        epubChapterCount: Int = 0,
        epubScrollFraction: Float = 0,
        pdfPageIndex: Int = 0,
        pdfPageCount: Int = 0,
        pdfZoomScale: Float = 1,
        pdfExtractedTextEnabled: Bool = false,
        pdfExtractedTextPageIndex: Int = 0,
        pdfExtractedTextScrollMode: Bool = false,
        pdfExtractedTextSectionIndex: Int = 0,
        pdfExtractedTextSectionCount: Int = 0,
        pdfExtractedTextScrollFraction: Float = 0,
        txtScrollFraction: Float = 0,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000.0)
    ) {
        self.uriString = uriString
        self.type = type
        self.epubChapterIndex = epubChapterIndex
        self.epubChapterCount = epubChapterCount
        self.epubScrollFraction = epubScrollFraction
        self.pdfPageIndex = pdfPageIndex
        self.pdfPageCount = pdfPageCount
        self.pdfZoomScale = pdfZoomScale
        self.pdfExtractedTextEnabled = pdfExtractedTextEnabled
        self.pdfExtractedTextPageIndex = pdfExtractedTextPageIndex
        self.pdfExtractedTextScrollMode = pdfExtractedTextScrollMode
        self.pdfExtractedTextSectionIndex = pdfExtractedTextSectionIndex
        self.pdfExtractedTextSectionCount = pdfExtractedTextSectionCount
        self.pdfExtractedTextScrollFraction = pdfExtractedTextScrollFraction
        self.txtScrollFraction = txtScrollFraction
        self.updatedAt = updatedAt
    }
}

public struct RecentProgressState: Equatable, Sendable {
    public var recents: [RecentDocument]
    public var progressByUri: [String: ReadingProgress]

    public init(recents: [RecentDocument], progressByUri: [String: ReadingProgress]) {
        self.recents = recents
        self.progressByUri = progressByUri
    }
}
