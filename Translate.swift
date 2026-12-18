import Cocoa
import WebKit

// MARK: - Preference

/// Whether pressing ⇧ with an active selection translates it. On by default —
/// the gesture is deliberate enough that it earns its keep — and shared by
/// every window, which is why it lives in defaults rather than on a controller.
enum TranslatePreference {
    private static let shiftKey = "ChromelessTranslateOnShift"
    private static let sourceKey = "ChromelessTranslateSource"
    private static let targetKey = "ChromelessTranslateTarget"

    static var isOn: Bool { UserDefaults.standard.object(forKey: shiftKey) as? Bool ?? true }

    static func set(_ on: Bool) { UserDefaults.standard.set(on, forKey: shiftKey) }

    /// The pair the popover opens with. Kept in defaults so the latest pick
    /// survives both popover dismissal and app restarts.
    static var source: String { UserDefaults.standard.string(forKey: sourceKey) ?? "auto" }
    static var target: String { UserDefaults.standard.string(forKey: targetKey) ?? "vi" }

    static func setSource(_ code: String) { UserDefaults.standard.set(code, forKey: sourceKey) }
    static func setTarget(_ code: String) { UserDefaults.standard.set(code, forKey: targetKey) }
}

// MARK: - Languages

struct TranslateLanguage {
    let code: String
    let name: String
}

enum TranslateLanguages {
    static let auto = TranslateLanguage(code: "auto", name: "Auto-detect")

    static let all: [TranslateLanguage] = [
        TranslateLanguage(code: "en", name: "English"),
        TranslateLanguage(code: "vi", name: "Vietnamese"),
        TranslateLanguage(code: "zh-CN", name: "Chinese (Simplified)"),
        TranslateLanguage(code: "zh-TW", name: "Chinese (Traditional)"),
        TranslateLanguage(code: "ja", name: "Japanese"),
        TranslateLanguage(code: "ko", name: "Korean"),
        TranslateLanguage(code: "fr", name: "French"),
        TranslateLanguage(code: "de", name: "German"),
        TranslateLanguage(code: "es", name: "Spanish"),
        TranslateLanguage(code: "pt", name: "Portuguese"),
        TranslateLanguage(code: "it", name: "Italian"),
        TranslateLanguage(code: "ru", name: "Russian"),
        TranslateLanguage(code: "th", name: "Thai"),
        TranslateLanguage(code: "id", name: "Indonesian"),
        TranslateLanguage(code: "ms", name: "Malay"),
        TranslateLanguage(code: "ar", name: "Arabic"),
        TranslateLanguage(code: "hi", name: "Hindi"),
        TranslateLanguage(code: "nl", name: "Dutch"),
        TranslateLanguage(code: "tr", name: "Turkish"),
        TranslateLanguage(code: "pl", name: "Polish"),
        TranslateLanguage(code: "uk", name: "Ukrainian"),
        TranslateLanguage(code: "sv", name: "Swedish"),
        TranslateLanguage(code: "da", name: "Danish"),
        TranslateLanguage(code: "fi", name: "Finnish"),
        TranslateLanguage(code: "cs", name: "Czech"),
        TranslateLanguage(code: "el", name: "Greek"),
        TranslateLanguage(code: "he", name: "Hebrew"),
        TranslateLanguage(code: "hu", name: "Hungarian"),
        TranslateLanguage(code: "ro", name: "Romanian"),
        TranslateLanguage(code: "bg", name: "Bulgarian"),
        TranslateLanguage(code: "km", name: "Khmer"),
        TranslateLanguage(code: "lo", name: "Lao"),
        TranslateLanguage(code: "my", name: "Burmese"),
    ]

    static let sources: [TranslateLanguage] = [auto] + all
    static let targets: [TranslateLanguage] = all
}

// MARK: - Page script

/// Press ⇧ while a selection is up and the selection is reported with the
/// rect of its first line — enough for the app to anchor a popover. Selections
/// inside inputs and textareas are invisible to `getSelection()`, so the
/// active element is checked first. `armed` keeps the dismiss listeners cheap:
/// they only post when a translation was actually requested, so ordinary
/// scrolling never crosses the bridge.
let translateTriggerScript = """
(function () {
  var armed = false;
  var lastTrigger = 0;
  function post(payload) {
    try { window.webkit.messageHandlers.chromelessTranslate.postMessage(payload); } catch (e) {}
  }
  function dismiss() {
    if (!armed) return;
    armed = false;
    post({ dismiss: true });
  }
  function info() {
    var el = document.activeElement;
    if (el && (el.tagName === "TEXTAREA" ||
               (el.tagName === "INPUT" &&
                !/^(checkbox|radio|button|submit|reset|file|image|range|color|hidden)$/i.test(el.type)))) {
      var s = el.selectionStart, e = el.selectionEnd;
      if (typeof s === "number" && typeof e === "number" && e > s) {
        var t = el.value.substring(s, e);
        if (t.trim()) {
          var r = el.getBoundingClientRect();
          return { text: t, x: r.left, y: r.top, w: r.width, h: r.height };
        }
      }
      return null;
    }
    var sel = window.getSelection();
    if (!sel || sel.isCollapsed || !String(sel).trim()) return null;
    var range;
    try { range = sel.getRangeAt(0); } catch (e) { return null; }
    // The first line's rect anchors better than the bounding box: a paragraph-
    // long selection would push a whole-selection popover far from the top.
    var rects = range.getClientRects();
    var r = (rects && rects.length) ? rects[0] : range.getBoundingClientRect();
    if (!r || (!r.width && !r.height)) return null;
    return { text: String(sel), x: r.left, y: r.top, w: r.width, h: r.height };
  }
  function trigger(e) {
    if (e.repeat || e.metaKey || e.ctrlKey || e.altKey) return;
    var now = Date.now();
    if (now - lastTrigger < 300) return;
    var i = info();
    if (!i) return;
    lastTrigger = now;
    armed = true;
    post({ text: i.text.slice(0, 4000), x: i.x, y: i.y, w: i.w, h: i.h });
  }
  document.addEventListener("keydown", function (e) {
    // Any other key is intent to keep working — typing to replace the
    // selection — so the bubble gets out of the way.
    if (e.key !== "Shift") { dismiss(); return; }
    trigger(e);
  }, true);
  // Some pages consume the modifier keydown; keyup is the fallback so a
  // selection still translates when only the release reaches the document.
  document.addEventListener("keyup", function (e) {
    if (e.key === "Shift") trigger(e);
  }, true);
  document.addEventListener("scroll", dismiss, { capture: true, passive: true });
  document.addEventListener("mousedown", dismiss, true);
  document.addEventListener("selectionchange", function () {
    var s = window.getSelection();
    if (!s || s.isCollapsed || !String(s).trim()) dismiss();
  });
  window.addEventListener("resize", dismiss);
})();
"""

/// Reads the current selection on demand — used by the Tools menu item and
/// the context menu, which have no Shift keypress to piggyback on.
let translateSelectionScript = """
(function () {
  var el = document.activeElement;
  if (el && (el.tagName === "TEXTAREA" ||
             (el.tagName === "INPUT" &&
              !/^(checkbox|radio|button|submit|reset|file|image|range|color|hidden)$/i.test(el.type)))) {
    var s = el.selectionStart, e = el.selectionEnd;
    if (typeof s === "number" && typeof e === "number" && e > s) {
      var t = el.value.substring(s, e);
      if (t.trim()) {
        var r = el.getBoundingClientRect();
        return { text: t, x: r.left, y: r.top, w: r.width, h: r.height };
      }
    }
    return null;
  }
  var sel = window.getSelection();
  if (!sel || sel.isCollapsed || !String(sel).trim()) return null;
  var range;
  try { range = sel.getRangeAt(0); } catch (e) { return null; }
  var rects = range.getClientRects();
  var r = (rects && rects.length) ? rects[0] : range.getBoundingClientRect();
  if (!r || (!r.width && !r.height)) return null;
  return { text: String(sel).slice(0, 4000), x: r.left, y: r.top, w: r.width, h: r.height };
})();
"""

/// Routes the trigger script's messages to the web view they came from.
final class TranslateRouter: NSObject, WKScriptMessageHandler {
    static let shared = TranslateRouter()
    static let messageName = "chromelessTranslate"

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let webView = message.webView as? BrowserWebView,
              let body = message.body as? [String: Any] else { return }
        webView.onTranslate?(body)
    }
}

// MARK: - Google Translate

private struct TranslateFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// The free Google Translate web endpoint — no API key, no account. It returns
/// the translated segments plus the language Google detected, which is what
/// lets the "Auto-detect" source keep the popover honest about the pair.
final class GoogleTranslator {
    private var task: URLSessionDataTask?
    private var generation = 0

    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
    }

    func translate(text: String, source: String, target: String,
                   completion: @escaping (Result<(text: String, detected: String?), Error>) -> Void) {
        cancel()
        let generation = self.generation
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: source),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: String(text.prefix(4000))),
        ]
        guard let url = components?.url else {
            completion(.failure(TranslateFailure(message: "Could not build the translation request.")))
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
            + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        task = URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                if let error = error {
                    if (error as NSError).code == NSURLErrorCancelled { return }
                    completion(.failure(error))
                    return
                }
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else {
                    completion(.failure(TranslateFailure(
                        message: "Google Translate is unavailable right now.")))
                    return
                }
                guard let data,
                      let object = try? JSONSerialization.jsonObject(with: data),
                      let payload = object as? [Any],
                      let segments = payload.first as? [Any] else {
                    completion(.failure(TranslateFailure(
                        message: "Google Translate returned an unexpected response.")))
                    return
                }
                var pieces: [String] = []
                for segment in segments {
                    if let parts = segment as? [Any], let piece = parts.first as? String {
                        pieces.append(piece)
                    }
                }
                let translated = pieces.joined()
                guard !translated.isEmpty else {
                    completion(.failure(TranslateFailure(
                        message: "Google Translate returned no text.")))
                    return
                }
                var detected: String?
                if payload.count > 2 { detected = payload[2] as? String }
                completion(.success((text: translated, detected: detected)))
            }
        }
        task?.resume()
    }
}

// MARK: - Popover

final class TranslatePopoverViewController: NSViewController {
    private static let width: CGFloat = 380
    private static let controlsHeight: CGFloat = 34
    private static let footerHeight: CGFloat = 22

    private let sourcePopup = NSPopUpButton()
    private let targetPopup = NSPopUpButton()
    private let arrowLabel = NSTextField(labelWithString: "→")
    private let scrollView = NSScrollView()
    private let textView = NSTextView()
    private let footer = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()

    var onLanguageChange: (() -> Void)?

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 180))

        sourcePopup.controlSize = .small
        sourcePopup.font = .systemFont(ofSize: 11)
        sourcePopup.addItems(withTitles: TranslateLanguages.sources.map(\.name))
        sourcePopup.target = self
        sourcePopup.action = #selector(languageChanged(_:))
        sourcePopup.toolTip = "Source language"

        targetPopup.controlSize = .small
        targetPopup.font = .systemFont(ofSize: 11)
        targetPopup.addItems(withTitles: TranslateLanguages.targets.map(\.name))
        targetPopup.target = self
        targetPopup.action = #selector(languageChanged(_:))
        targetPopup.toolTip = "Target language"

        arrowLabel.alignment = .center
        arrowLabel.textColor = .secondaryLabelColor
        arrowLabel.font = .systemFont(ofSize: 12)

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize =
            NSSize(width: Self.width, height: .greatestFiniteMagnitude)
        scrollView.documentView = textView

        footer.font = .systemFont(ofSize: 10)
        footer.textColor = .secondaryLabelColor
        footer.lineBreakMode = .byTruncatingTail

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        root.addSubview(sourcePopup)
        root.addSubview(arrowLabel)
        root.addSubview(targetPopup)
        root.addSubview(scrollView)
        root.addSubview(footer)
        root.addSubview(spinner)
        view = root
        preferredContentSize = root.frame.size
        syncPreferences()
        layoutContent()
    }

    @objc private func languageChanged(_ sender: Any?) {
        TranslatePreference.setSource(selectedSource)
        TranslatePreference.setTarget(selectedTarget)
        onLanguageChange?()
    }

    var selectedSource: String {
        let index = sourcePopup.indexOfSelectedItem
        return TranslateLanguages.sources.indices.contains(index)
            ? TranslateLanguages.sources[index].code : "auto"
    }

    var selectedTarget: String {
        let index = targetPopup.indexOfSelectedItem
        return TranslateLanguages.targets.indices.contains(index)
            ? TranslateLanguages.targets[index].code : "vi"
    }

    func syncPreferences() {
        let source = TranslatePreference.source
        let sourceIndex = TranslateLanguages.sources.firstIndex { $0.code == source } ?? 0
        sourcePopup.selectItem(at: sourceIndex)
        let target = TranslatePreference.target
        let targetIndex = TranslateLanguages.targets.firstIndex { $0.code == target }
            ?? TranslateLanguages.targets.firstIndex { $0.code == "vi" } ?? 0
        targetPopup.selectItem(at: targetIndex)
    }

    func showLoading() {
        spinner.startAnimation(nil)
        setText("Translating…", color: .secondaryLabelColor)
        footer.stringValue = ""
        fit()
    }

    func setResult(_ text: String, note: String) {
        spinner.stopAnimation(nil)
        setText(text.isEmpty ? "…" : text, color: .labelColor)
        footer.stringValue = note
        fit()
    }

    func setError(_ message: String) {
        spinner.stopAnimation(nil)
        setText(message, color: .systemRed)
        footer.stringValue = ""
        fit()
    }

    private func setText(_ text: String, color: NSColor) {
        textView.textStorage?.setAttributedString(NSAttributedString(
            string: text,
            attributes: [.font: NSFont.systemFont(ofSize: 13),
                         .foregroundColor: color]))
        textView.scrollToBeginningOfDocument(nil)
    }

    /// The popover tracks the text: wide enough for a sentence, tall enough
    /// for a paragraph, scrolling past that.
    private func fit() {
        guard let container = textView.textContainer,
              let layout = textView.layoutManager else { return }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).height
        let textHeight = min(max(used + 16, 48), 320)
        let height = Self.controlsHeight + Self.footerHeight + textHeight
        preferredContentSize = NSSize(width: Self.width, height: height)
        layoutContent()
    }

    private func layoutContent() {
        let height = preferredContentSize.height
        sourcePopup.frame = NSRect(x: 10, y: height - 28, width: 170, height: 24)
        arrowLabel.frame = NSRect(x: 182, y: height - 28, width: 14, height: 24)
        targetPopup.frame = NSRect(x: 198, y: height - 28, width: 172, height: 24)
        let scrollHeight = max(20, height - Self.controlsHeight - Self.footerHeight)
        scrollView.frame = NSRect(x: 0, y: Self.footerHeight,
                                  width: Self.width, height: scrollHeight)
        textView.frame = NSRect(x: 0, y: 0, width: Self.width, height: scrollHeight)
        footer.frame = NSRect(x: 10, y: 3, width: Self.width - 44, height: 14)
        spinner.frame = NSRect(x: Self.width - 24, y: 3, width: 16, height: 16)
    }
}

/// A transient bubble anchored to the selection's first line — the same idea
/// as the toast and the link-hover chip, but floating because it points.
final class TranslatePopover {
    private var popover: NSPopover?
    private let content = TranslatePopoverViewController()
    private let translator = GoogleTranslator()
    private var currentText = ""

    init() {
        content.onLanguageChange = { [weak self] in self?.translate() }
    }

    /// Repositions on a second call, so pressing ⇧ again on a new selection
    /// moves the bubble instead of stacking another one.
    func show(text: String, relativeTo rect: NSRect, of view: NSView) {
        content.loadViewIfNeeded()
        currentText = text
        if popover == nil {
            let p = NSPopover()
            p.behavior = .transient
            p.animates = true
            p.contentViewController = content
            popover = p
        }
        content.syncPreferences()
        content.showLoading()
        // .maxY, not .minY: the web view is flipped, so max-Y is the rect's
        // visually lower edge — the popover lands under the selection.
        popover?.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        translate()
    }

    private func translate() {
        guard !currentText.isEmpty else { return }
        content.showLoading()
        translator.translate(text: currentText,
                             source: content.selectedSource,
                             target: content.selectedTarget) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let value):
                let note = value.detected.map { "Google Translate · \($0)" } ?? "Google Translate"
                self.content.setResult(value.text, note: note)
            case .failure(let error):
                self.content.setError(error.localizedDescription)
            }
        }
    }

    func close() {
        translator.cancel()
        popover?.close()
        popover = nil
    }
}
