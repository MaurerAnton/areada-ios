// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import WebKit
import AreadaCore

public struct EpubScrollRequest: Equatable, Sendable {
    public let id: Int
    public let progress: Float

    public init(id: Int, progress: Float) {
        self.id = id
        self.progress = progress
    }
}

public final class AreadaWebCoordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, UIGestureRecognizerDelegate {
    public override init() {
        super.init()
    }

    var onScrollProgress: ((Float) -> Void)?
    var onScrollabilityChanged: ((Bool) -> Void)?
    var onExternalLink: ((String) -> Void)?
    var onLocalHref: ((String) -> Bool)?
    var onNoteOpen: ((String) -> Void)?
    var onReaderTap: (() -> Void)?
    var onSwipePrevious: (() -> Void)?
    var onSwipeNext: (() -> Void)?
    var onSearchResult: ((Int, Int) -> Void)?
    var navigationMode: ReaderNavigationMode = .swipe
    var currentBaseURL: String = ""
    var initialScrollFraction: Float = 0
    var lastNoteOpenAt: TimeInterval = 0

    private var lastPublishedProgress: Float = -1
    private var lastPublishedAt: TimeInterval = 0
    private var lastCanScroll: Bool?
    var lastSearchQuery: String = ""
    var lastSearchRequest: Int = 0
    var lastLoadedSignature: String = ""
    var lastScrollRequestId: Int = -1
    var lastScrollEventId: Int = -1
    var lastSearchRequestSent: Int = -1
    weak var webView: WKWebView?

    public func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else {
            return
        }
        switch type {
        case "progress":
            let progress = Float((body["value"] as? NSNumber)?.doubleValue ?? 0)
            let canScroll = (body["canScroll"] as? Bool) ?? false
            let now = Date().timeIntervalSince1970
            if abs(progress - lastPublishedProgress) >= 0.002 || now - lastPublishedAt >= 0.032 {
                lastPublishedProgress = progress
                lastPublishedAt = now
                DispatchQueue.main.async { [weak self] in
                    self?.onScrollProgress?(min(max(progress, 0), 1))
                }
            }
            if lastCanScroll != canScroll {
                lastCanScroll = canScroll
                DispatchQueue.main.async { [weak self] in
                    self?.onScrollabilityChanged?(canScroll)
                }
            }
        case "externalLink":
            if let url = body["url"] as? String, !url.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    self?.onExternalLink?(url)
                }
            }
        case "localHref":
            if let url = body["url"] as? String {
                let handled = onLocalHref?(url) ?? false
                if !handled {
                    DispatchQueue.main.async { [weak self] in
                        self?.onLocalHref?(url)
                    }
                }
            }
        case "note":
            if let note = body["note"] as? String, !note.isEmpty {
                lastNoteOpenAt = Date().timeIntervalSince1970
                DispatchQueue.main.async { [weak self] in
                    self?.onNoteOpen?(note)
                }
            }
        case "readerTap":
            if Date().timeIntervalSince1970 - lastNoteOpenAt < 0.7 { return }
            DispatchQueue.main.async { [weak self] in
                self?.onReaderTap?()
            }
        case "searchResult":
            let current = (body["current"] as? NSNumber)?.intValue ?? 0
            let count = (body["count"] as? NSNumber)?.intValue ?? 0
            DispatchQueue.main.async { [weak self] in
                self?.onSearchResult?(current, count)
            }
        default:
            break
        }
    }

    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        if navigationAction.navigationType == .linkActivated {
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "http" || scheme == "https" {
                onExternalLink?(url.absoluteString)
                decisionHandler(.cancel)
                return
            }
            let full = url.absoluteString
            let baseTarget = full.split(separator: "#").first.map(String.init) ?? full
            let currentBase = currentBaseURL.split(separator: "#").first.map(String.init) ?? currentBaseURL
            if baseTarget != currentBase {
                if onLocalHref?(full) == true {
                    decisionHandler(.cancel)
                    return
                }
            }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    @objc public func handleSwipeGesture(_ gesture: UISwipeGestureRecognizer) {
        guard navigationMode == .swipe else { return }
        if gesture.direction == .left {
            onSwipeNext?()
        } else if gesture.direction == .right {
            onSwipePrevious?()
        }
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    func installedScripts() -> [WKUserScript] {
        let bridgeJS = """
        (function() {
          if (window.__areadaBridgeInstalled) return;
          window.__areadaBridgeInstalled = true;

          function post(payload) {
            try {
              window.webkit.messageHandlers.areadaBridge.postMessage(payload);
            } catch (e) {}
          }

          function reportProgress() {
            var doc = document.documentElement;
            var body = document.body;
            var full = Math.max(doc.scrollHeight, body ? body.scrollHeight : 0, window.innerHeight);
            var maxScroll = Math.max(full - window.innerHeight, 0);
            var canScroll = maxScroll > 2;
            var progress = canScroll ? Math.min(Math.max((window.scrollY || doc.scrollTop || 0) / maxScroll, 0), 1) : 0;
            post({ type: 'progress', value: progress, canScroll: canScroll });
          }

          window.__areadaScrollToFraction = function(frac) {
            var doc = document.documentElement;
            var body = document.body;
            var full = Math.max(doc.scrollHeight, body ? body.scrollHeight : 0, window.innerHeight);
            var maxScroll = Math.max(full - window.innerHeight, 0);
            var target = Math.round(maxScroll * Math.min(Math.max(frac, 0), 1));
            window.scrollTo(0, target);
            reportProgress();
          };

          window.__areadaScrollByPixels = function(deltaY) {
            window.scrollBy(0, deltaY);
            reportProgress();
          };

          window.__areadaHighlightSearch = function(query, backwards) {
            var clean = (query || '').trim();
            if (!clean) {
              window.__areadaMatches = [];
              window.__areadaMatchIdx = -1;
              post({ type: 'searchResult', current: 0, count: 0 });
              return;
            }
            var text = document.body ? (document.body.innerText || '') : '';
            var lower = text.toLowerCase();
            var q = clean.toLowerCase();
            var indices = [];
            var pos = 0;
            while (true) {
              var idx = lower.indexOf(q, pos);
              if (idx < 0) break;
              indices.push(idx);
              pos = idx + Math.max(q.length, 1);
            }
            window.__areadaMatches = indices;
            if (indices.length === 0) {
              window.__areadaMatchIdx = -1;
              post({ type: 'searchResult', current: 0, count: 0 });
              return;
            }
            var cur = window.__areadaMatchIdx || 0;
            if (backwards) {
              cur = (cur - 1 + indices.length) % indices.length;
            } else {
              cur = cur % indices.length;
            }
            window.__areadaMatchIdx = cur;
            post({ type: 'searchResult', current: cur + 1, count: indices.length });
          };

          window.__areadaResetSearch = function() {
            window.__areadaMatches = [];
            window.__areadaMatchIdx = -1;
            post({ type: 'searchResult', current: 0, count: 0 });
          };

          window.addEventListener('scroll', reportProgress, { passive: true });
          window.addEventListener('load', function() {
            reportProgress();
            setTimeout(reportProgress, 170);
            setTimeout(reportProgress, 360);
          });

          document.addEventListener('click', function(event) {
            var node = event.target;
            while (node && node.tagName !== 'A') {
              node = node.parentElement;
            }
            if (!node) {
              post({ type: 'readerTap' });
              return;
            }
            var href = node.getAttribute('href') || '';
            if (!href) return;
            var lower = href.toLowerCase();
            if (lower.indexOf('http://') === 0 || lower.indexOf('https://') === 0) {
              event.preventDefault();
              post({ type: 'externalLink', url: href });
              return;
            }
            if (href.charAt(0) === '#') {
              var id = '';
              try { id = decodeURIComponent(href.substring(1)); } catch (e) { id = href.substring(1); }
              var target = document.getElementById(id) || document.querySelector('[name="' + id.replace(/"/g, '\\"') + '"]');
              if (target) {
                event.preventDefault();
                var note = (target.innerText || target.textContent || '').trim();
                if (note) {
                  post({ type: 'note', note: note });
                }
                return;
              }
            }
            event.preventDefault();
            post({ type: 'localHref', url: href });
          }, true);

          var lastTapAt = 0;
          document.addEventListener('touchend', function(event) {
            var now = Date.now();
            if (now - lastTapAt < 300) {
              document.documentElement.style.zoom = '1';
              lastTapAt = 0;
            } else {
              lastTapAt = now;
            }
          }, { passive: true });
        })();
        """
        return [WKUserScript(source: bridgeJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)]
    }
}

public struct ReaderWebView: UIViewRepresentable {
    public let chapter: RenderedChapter
    public let currentChapterFileUrl: String
    public let navigationMode: ReaderNavigationMode
    public let initialScrollFraction: Float
    public let scrollRequest: EpubScrollRequest?
    public let scrollEventId: Int
    public let scrollEventPixels: Int
    public let searchQuery: String
    public let searchRequest: Int
    public let searchBackwards: Bool
    public let backgroundColorHex: String
    public let onScrollProgressChange: (Float) -> Void
    public let onScrollabilityChange: (Bool) -> Void
    public let onReaderTap: () -> Void
    public let onSwipePrevious: () -> Void
    public let onSwipeNext: () -> Void
    public let onOpenLocalHref: (String) -> Bool
    public let onOpenExternalLink: (String) -> Void
    public let onNoteOpen: (String) -> Void
    public let onSearchResult: (Int, Int) -> Void

    public init(
        chapter: RenderedChapter,
        currentChapterFileUrl: String,
        navigationMode: ReaderNavigationMode,
        initialScrollFraction: Float,
        scrollRequest: EpubScrollRequest?,
        scrollEventId: Int = 0,
        scrollEventPixels: Int = 0,
        searchQuery: String = "",
        searchRequest: Int = 0,
        searchBackwards: Bool = false,
        backgroundColorHex: String,
        onScrollProgressChange: @escaping (Float) -> Void,
        onScrollabilityChange: @escaping (Bool) -> Void,
        onReaderTap: @escaping () -> Void,
        onSwipePrevious: @escaping () -> Void,
        onSwipeNext: @escaping () -> Void,
        onOpenLocalHref: @escaping (String) -> Bool,
        onOpenExternalLink: @escaping (String) -> Void,
        onNoteOpen: @escaping (String) -> Void,
        onSearchResult: @escaping (Int, Int) -> Void
    ) {
        self.chapter = chapter
        self.currentChapterFileUrl = currentChapterFileUrl
        self.navigationMode = navigationMode
        self.initialScrollFraction = initialScrollFraction
        self.scrollRequest = scrollRequest
        self.scrollEventId = scrollEventId
        self.scrollEventPixels = scrollEventPixels
        self.searchQuery = searchQuery
        self.searchRequest = searchRequest
        self.searchBackwards = searchBackwards
        self.backgroundColorHex = backgroundColorHex
        self.onScrollProgressChange = onScrollProgressChange
        self.onScrollabilityChange = onScrollabilityChange
        self.onReaderTap = onReaderTap
        self.onSwipePrevious = onSwipePrevious
        self.onSwipeNext = onSwipeNext
        self.onOpenLocalHref = onOpenLocalHref
        self.onOpenExternalLink = onOpenExternalLink
        self.onNoteOpen = onNoteOpen
        self.onSearchResult = onSearchResult
    }

    public func makeCoordinator() -> AreadaWebCoordinator {
        AreadaWebCoordinator()
    }

    public func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        let controller = WKUserContentController()
        for script in coordinator.installedScripts() {
            controller.addUserScript(script)
        }
        controller.add(coordinator, name: "areadaBridge")

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(Color(hex: backgroundColorHex))
        webView.scrollView.backgroundColor = UIColor(Color(hex: backgroundColorHex))
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.bounces = true
        webView.accessibilityIdentifier = "reader_webview"

        let swipeLeft = UISwipeGestureRecognizer(target: coordinator, action: #selector(AreadaWebCoordinator.handleSwipeGesture(_:)))
        swipeLeft.direction = .left
        swipeLeft.delegate = coordinator
        let swipeRight = UISwipeGestureRecognizer(target: coordinator, action: #selector(AreadaWebCoordinator.handleSwipeGesture(_:)))
        swipeRight.direction = .right
        swipeRight.delegate = coordinator
        webView.addGestureRecognizer(swipeLeft)
        webView.addGestureRecognizer(swipeRight)

        coordinator.webView = webView
        coordinator.currentBaseURL = currentChapterFileUrl
        coordinator.initialScrollFraction = initialScrollFraction
        coordinator.lastLoadedSignature = "\(chapter.baseUrl)#\(chapter.html.hashValue)"
        loadChapter(in: webView, coordinator: coordinator)
        return webView
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onScrollProgress = onScrollProgressChange
        coordinator.onScrollabilityChanged = onScrollabilityChange
        coordinator.onReaderTap = onReaderTap
        coordinator.onSwipePrevious = onSwipePrevious
        coordinator.onSwipeNext = onSwipeNext
        coordinator.onLocalHref = onOpenLocalHref
        coordinator.onExternalLink = onOpenExternalLink
        coordinator.onNoteOpen = onNoteOpen
        coordinator.onSearchResult = onSearchResult
        coordinator.navigationMode = navigationMode
        coordinator.currentBaseURL = currentChapterFileUrl

        let signature = "\(chapter.baseUrl)#\(chapter.html.hashValue)"
        if coordinator.lastLoadedSignature != signature {
            coordinator.lastLoadedSignature = signature
            loadChapter(in: webView, coordinator: coordinator)
        }

        if let scrollRequest {
            if coordinator.lastScrollRequestId != scrollRequest.id {
                coordinator.lastScrollRequestId = scrollRequest.id
                let frac = min(max(scrollRequest.progress, 0), 1)
                webView.evaluateJavaScript("window.__areadaScrollToFraction(\(frac));", completionHandler: nil)
            }
        }

        if scrollEventId > 0 && coordinator.lastScrollEventId != scrollEventId {
            coordinator.lastScrollEventId = scrollEventId
            webView.evaluateJavaScript("window.__areadaScrollByPixels(\(scrollEventPixels));", completionHandler: nil)
        }

        if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if coordinator.lastSearchRequestSent != 0 {
                coordinator.lastSearchRequestSent = 0
                webView.evaluateJavaScript("window.__areadaResetSearch();", completionHandler: nil)
            }
        } else if coordinator.lastSearchRequestSent != searchRequest || coordinator.lastSearchQuery != searchQuery {
            coordinator.lastSearchRequestSent = searchRequest
            coordinator.lastSearchQuery = searchQuery
            let escaped = jsQuoted(searchQuery)
            let backwards = searchBackwards ? "true" : "false"
            webView.evaluateJavaScript("window.__areadaHighlightSearch(\(escaped), \(backwards));", completionHandler: nil)
        }
    }

    private func loadChapter(in webView: WKWebView, coordinator: AreadaWebCoordinator) {
        let baseURL: URL?
        if !chapter.baseUrl.isEmpty, let url = URL(string: chapter.baseUrl) {
            baseURL = url
        } else {
            baseURL = nil
        }
        webView.loadHTMLString(chapter.html, baseURL: baseURL)
        if initialScrollFraction > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak webView] in
                let frac = min(max(initialScrollFraction, 0), 1)
                webView?.evaluateJavaScript("window.__areadaScrollToFraction(\(frac));", completionHandler: nil)
            }
        }
        _ = coordinator
    }

    private func jsQuoted(_ str: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [str], options: []),
           let json = String(data: data, encoding: .utf8),
           json.count >= 2 {
            return String(json.dropFirst().dropLast())
        }
        return "\"\""
    }
}
