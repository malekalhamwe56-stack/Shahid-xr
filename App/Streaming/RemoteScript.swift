import CoreGraphics

/// JavaScript used by the iPhone remote. It only works with the page's ordinary controls;
/// it never reads video frames.
enum RemoteScript {
    private static let findVideo = """
    var v = Array.from(document.querySelectorAll('video')).sort(function (a, b) {
        return b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight; })[0];
    if (!v) { return 'none'; }
    """

    private static func withVideo(_ body: String) -> String {
        "(function () { \(findVideo) \(body) })()"
    }

    static let playPause = withVideo("""
    if (v.paused) { v.play(); return 'playing'; } v.pause(); return 'paused';
    """)

    static func skip(_ seconds: Int) -> String {
        withVideo("v.currentTime = Math.max(0, v.currentTime + (\(seconds))); return 'ok';")
    }

    static let toggleFill = withVideo("""
    if (v.dataset.shahidStyle === undefined) {
        v.dataset.shahidStyle = v.getAttribute('style') || '';
        v.setAttribute('style', 'position:fixed!important;left:0!important;top:0!important;' +
            'width:100vw!important;height:100vh!important;z-index:2147483647;object-fit:contain;background:#000');
        return 'filled';
    }
    v.setAttribute('style', v.dataset.shahidStyle); delete v.dataset.shahidStyle; return 'restored';
    """)

    static let restoreVideo = withVideo("""
    if (v.dataset.shahidStyle !== undefined) {
        v.setAttribute('style', v.dataset.shahidStyle); delete v.dataset.shahidStyle;
    }
    return 'ok';
    """)

    static func click(at point: CGPoint) -> String {
        """
        (function () {
            var e = document.elementFromPoint(\(Double(point.x)) * window.innerWidth,
                                              \(Double(point.y)) * window.innerHeight);
            if (!e) { return 'none'; }
            if (e.focus) { e.focus(); }
            e.click();
            return 'ok';
        })()
        """
    }

    static func scroll(_ screens: Double) -> String {
        "window.scrollBy({ top: window.innerHeight * \(screens), behavior: 'smooth' })"
    }
}
