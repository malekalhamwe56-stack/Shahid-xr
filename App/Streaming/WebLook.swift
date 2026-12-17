import Foundation
import ShahidCore
import WebKit

/// The direct way of showing a page on the glasses (as in NEBULA XR): the page itself moves to the glasses.
/// Picture settings reach its videos as a CSS filter, and the page's own full screen becomes a full-screen
/// video on the glasses instead of opening on the iPhone. It never reads video frames, and protected
/// (encrypted) videos are left untouched.
enum WebLook {
    struct State: Encodable, Equatable {
        var external = false
        var fill = false
        var filter = ""
    }

    /// The part of the picture settings that CSS can show: exposure, brightness, contrast, saturation,
    /// vibrance, hue and warmth. Upscaling, new frames, sharpening and the rest need the broadcast mode.
    static func filter(_ s: ColorSettings) -> String {
        var parts: [String] = []
        func add(_ name: String, _ value: Float, neutral: Float, unit: String = "") {
            guard abs(value - neutral) > 0.001 else { return }
            parts.append(String(format: "%@(%.3f%@)", name, value, unit))
        }
        add("brightness", pow(2, s.exposure) * (1 + 0.5 * s.brightness), neutral: 1)
        add("contrast", max(1 + s.contrast * 2, 0), neutral: 1)
        add("saturate", max((1 + s.saturation) * (1 + 0.5 * s.vibrance), 0), neutral: 1)
        add("hue-rotate", s.hue * 180, neutral: 0, unit: "deg")
        // Warmer only: CSS has no cooling filter that leaves other colours alone.
        add("sepia", max(s.temperature, 0) * 0.3, neutral: 0)
        return parts.joined(separator: " ")
    }

    static let script = #"""
    (() => {
      if (window.__shx) return;
      const nx = window.__shx = { state: { external: false, fill: false, filter: "" } };
      const post = (m) => { try { webkit.messageHandlers.shahidLook.postMessage(m); } catch (e) {} };

      // On the glasses a page's own full screen would open on the iPhone instead,
      // so it becomes the full-screen video mode there.
      const wrap = (proto, name, message) => {
        const original = proto && proto[name];
        if (!original) return;
        proto[name] = function () {
          if (nx.state.external) { post(message); return Promise.resolve(); }
          return original.apply(this, arguments);
        };
      };
      wrap(Element.prototype, "requestFullscreen", "fill");
      wrap(Element.prototype, "webkitRequestFullscreen", "fill");
      wrap(Element.prototype, "webkitRequestFullScreen", "fill");
      wrap(HTMLVideoElement.prototype, "webkitEnterFullscreen", "fill");
      wrap(HTMLVideoElement.prototype, "webkitEnterFullScreen", "fill");
      wrap(Document.prototype, "exitFullscreen", "unfill");
      wrap(Document.prototype, "webkitExitFullscreen", "unfill");

      const markProtected = (e) => { if (e.target && e.target.setAttribute) e.target.setAttribute("data-shx-drm", ""); };
      document.addEventListener("encrypted", markProtected, true);
      document.addEventListener("webkitneedkey", markProtected, true);

      nx.video = () => [...document.querySelectorAll("video")]
        .sort((a, b) => b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight)[0];

      const style = document.createElement("style");
      const css = () => {
        let text = `
          html[data-shx-fill], html[data-shx-fill] body { background: #000 !important; overflow: hidden !important; }
          html[data-shx-fill] body * { visibility: hidden !important; }
          html[data-shx-fill] [data-shx="chain"] { visibility: visible !important; transform: none !important;
            filter: none !important; contain: none !important; will-change: auto !important; perspective: none !important; }
          html[data-shx-fill] video[data-shx="video"] { visibility: visible !important; position: fixed !important;
            left: 0 !important; top: 0 !important; right: auto !important; bottom: auto !important;
            width: 100vw !important; height: 100vh !important; max-width: none !important; max-height: none !important;
            margin: 0 !important; z-index: 2147483647 !important; object-fit: contain !important; background: #000 !important; }`;
        if (nx.state.filter) text += `\nvideo:not([data-shx-drm]) { filter: ${nx.state.filter} !important; }`;
        style.textContent = text;
        if (!style.isConnected) (document.head || document.documentElement).appendChild(style);
      };

      const unmark = () => document.querySelectorAll("[data-shx]").forEach((e) => e.removeAttribute("data-shx"));
      const fill = () => {
        unmark();
        const v = nx.video();
        if (!v) return;
        v.setAttribute("data-shx", "video");
        for (let e = v.parentElement; e && e !== document.documentElement; e = e.parentElement) e.setAttribute("data-shx", "chain");
      };

      nx.set = (state) => {
        nx.state = state;
        if (!document.documentElement) return;
        css();
        if (state.fill) { document.documentElement.setAttribute("data-shx-fill", ""); fill(); }
        else { document.documentElement.removeAttribute("data-shx-fill"); unmark(); }
      };

      setInterval(() => {
        document.querySelectorAll("video").forEach((v) => {
          if ((v.mediaKeys || v.webkitKeys) && !v.hasAttribute("data-shx-drm")) v.setAttribute("data-shx-drm", "");
        });
        // Sites replace their player; keep the biggest video filling the screen.
        if (nx.state.fill) {
          const tagged = document.querySelector('video[data-shx="video"]');
          if (!tagged || !tagged.isConnected || tagged !== nx.video()) fill();
        }
      }, 1000);
    })();
    """#

    static func apply(_ state: State) -> String {
        let json = (try? JSONEncoder().encode(state)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return "window.__shx && window.__shx.set(\(json));"
    }
}

/// Passes page messages on without the page's controller keeping the tab alive.
final class WebLookMessages: NSObject, WKScriptMessageHandler {
    var handler: (@MainActor (String) -> Void)?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String else { return }
        MainActor.assumeIsolated { handler?(text) }
    }
}
