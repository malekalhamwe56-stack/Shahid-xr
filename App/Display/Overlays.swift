import CoreText
import Metal
import Network
import Observation
import ShahidCore
import UIKit

/// Draws text into textures that the stage lays over the picture.
@MainActor
enum TextImage {
    struct Line: Hashable {
        var text: String
        var size: CGFloat
        var color: UIColor
        var bold = true
    }

    static func texture(_ lines: [Line], maxWidth: CGFloat, background: UIColor, core: MetalCore) -> (any MTLTexture)? {
        guard !lines.isEmpty, maxWidth > 40 else { return nil }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        // Follow each line's own direction, so Arabic and English both read correctly.
        paragraph.baseWritingDirection = .natural
        let strings = lines.map { line in
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black
            shadow.shadowBlurRadius = line.size * 0.12
            return NSAttributedString(string: line.text, attributes: [
                .font: UIFont.systemFont(ofSize: line.size, weight: line.bold ? .semibold : .regular),
                .foregroundColor: line.color,
                .paragraphStyle: paragraph,
                .shadow: shadow
            ])
        }
        let padding = (lines[0].size * 0.35).rounded()
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let sizes = strings.map {
            $0.boundingRect(with: CGSize(width: maxWidth - padding * 2, height: 2000), options: options,
                            context: nil).size
        }
        let width = Int((sizes.map(\.width).max() ?? 0).rounded(.up) + padding * 2)
        let height = Int(sizes.map { $0.height.rounded(.up) }.reduce(0, +) + padding * 2)
        guard width > 0, height > 0, width < 8192, height < 4096,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        background.setFill()
        UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: width, height: height), cornerRadius: padding).fill()
        var y = padding
        for (string, size) in zip(strings, sizes) {
            string.draw(with: CGRect(x: padding, y: y, width: CGFloat(width) - padding * 2,
                                     height: size.height.rounded(.up)), options: options, context: nil)
            y += size.height.rounded(.up)
        }
        UIGraphicsPopContext()
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: MetalCore.pixelFormat, width: width,
                                                                  height: height, mipmapped: false)
        guard let data = context.data, let texture = core.device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data,
                        bytesPerRow: width * 4)
        return texture
    }
}

/// Status overlay settings, plus the eye-comfort reminder.
@MainActor
@Observable
final class HUDModel {
    var settings: HUDSettings { didSet { store.save(settings) } }
    /// Minutes of viewing between break reminders; 0 turns them off.
    var breakMinutes: Int { didSet { UserDefaults.standard.set(breakMinutes, forKey: "breakMinutes") } }

    @ObservationIgnored private var seconds = 0.0
    @ObservationIgnored private(set) var reminderUntil = Date.distantPast
    @ObservationIgnored private(set) var online = "—"
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private let store = JSONStore<HUDSettings>(directory: Storage.directory, name: "hud")

    init() {
        settings = JSONStore<HUDSettings>(directory: Storage.directory, name: "hud").load() ?? HUDSettings()
        breakMinutes = UserDefaults.standard.object(forKey: "breakMinutes") as? Int ?? 0
        UIDevice.current.isBatteryMonitoringEnabled = true
        monitor.pathUpdateHandler = { path in
            let name: String = if path.status != .satisfied { "Offline" }
                else if path.usesInterfaceType(.wifi) { "Wi-Fi" }
                else if path.usesInterfaceType(.cellular) { "5G/LTE" }
                else { "Online" }
            Task { @MainActor in AppState.shared.hud.network(name) }
        }
        monitor.start(queue: DispatchQueue(label: "com.malekalhamwe.shahidxr.network"))
    }

    private func network(_ name: String) { online = name }

    func watched(seconds added: Double) {
        guard breakMinutes > 0 else { return }
        seconds += added
        if seconds >= Double(breakMinutes * 60) {
            seconds = 0
            reminderUntil = Date().addingTimeInterval(20)
        }
    }

    func lines(app: AppState) -> [String] {
        var parts: [String] = []
        if settings.showClock { parts.append(Date().formatted(date: .omitted, time: .shortened)) }
        if settings.showBattery {
            let level = UIDevice.current.batteryLevel
            if level >= 0 { parts.append("🔋 \(Int(level * 100))%") }
        }
        if settings.showNetwork { parts.append(online) }
        var lines = [parts.joined(separator: "   ")]
        if settings.showPerformance {
            let stats = app.stats.snapshot()
            lines.append(String(format: "%.0f fps · GPU %.1f ms · %@", stats.fps, stats.gpuAverageMs,
                                String(describing: app.performance.thermal)))
        }
        if settings.showDisplay, let info = app.display.info { lines.append(info.headline) }
        if settings.showProcessing {
            let e = app.intelligence.enhancement(app.performance.plan)
            let active = [(e.upscale, "Upscale"), (e.smooth, "Motion"), (e.denoise, "Denoise"),
                          (e.stabilize, "Stabilise"), (app.intelligence.settings.depth3D, "3D")]
                .filter(\.0).map(\.1)
            if !active.isEmpty { lines.append(active.joined(separator: " · ")) }
        }
        return lines.filter { !$0.isEmpty }
    }
}

/// Builds the overlays for one output, reusing textures while the text is unchanged.
@MainActor
final class OverlayModel {
    private var cache: [String: any MTLTexture] = [:]

    func current(app: AppState, width: Float, height: Float, external: Bool) -> [StageOverlay] {
        guard let core = MetalCore.shared, height > 0 else { return [] }
        // Side-by-side outputs have two half-width pictures.
        let eyeWidth = ScreenLayout.isSideBySideOutput(width: width, height: height) ? width / 2 : width
        var overlays: [StageOverlay] = []

        func add(_ lines: [TextImage.Line], background: UIColor, anchor: StageOverlay.Anchor, opacity: Float = 1) {
            let key = "\(Int(eyeWidth))x\(Int(height))|\(background.hashValue)|"
                + lines.map { "\($0.text)|\($0.size)|\($0.color.hashValue)" }.joined(separator: "|")
            var texture = cache[key]
            if texture == nil {
                texture = TextImage.texture(lines, maxWidth: CGFloat(eyeWidth) * 0.9, background: background,
                                            core: core)
                if cache.count > 40 { cache = [:] }
                cache[key] = texture
            }
            if let texture { overlays.append(StageOverlay(texture: texture, anchor: anchor, opacity: opacity)) }
        }

        let base = CGFloat(height)
        if app.player.current != nil {
            let texts = app.subtitles.lines(at: app.player.position)
            if !texts.isEmpty {
                let style = app.subtitles.style
                let color: UIColor = style.yellow ? UIColor(red: 1, green: 0.9, blue: 0.35, alpha: 1) : .white
                let size = (base * 0.045 * CGFloat(style.size)).rounded()
                add(texts.enumerated().map { index, text in
                    TextImage.Line(text: text, size: index == 0 ? size : size * 0.8, color: color)
                }, background: UIColor.black.withAlphaComponent(CGFloat(style.background)),
                   anchor: .bottom(style.position))
            }
        }
        let small = (base * 0.024).rounded()
        if external, app.hud.settings.enabled {
            let theme = HUDSettings.themes[min(max(app.hud.settings.theme, 0), HUDSettings.themes.count - 1)]
            let color = UIColor(red: CGFloat(theme.r), green: CGFloat(theme.g), blue: CGFloat(theme.b), alpha: 1)
            add(app.hud.lines(app: app).map { TextImage.Line(text: $0, size: small, color: color, bold: false) },
                background: UIColor.black.withAlphaComponent(0.45), anchor: .corner(app.hud.settings.corner),
                opacity: app.hud.settings.opacity)
        }
        if app.hud.reminderUntil > Date() {
            let text = AppState.isArabic ? "استرح قليلاً: انظر بعيداً 20 ثانية 👀"
                : "Time for a break: look far away for 20 seconds 👀"
            add([TextImage.Line(text: text, size: small * 1.4, color: .white)],
                background: UIColor.black.withAlphaComponent(0.7), anchor: .top(0.08))
        }
        if let toast = app.control.toast {
            add([TextImage.Line(text: toast, size: small * 1.5, color: .white)],
                background: UIColor.black.withAlphaComponent(0.6), anchor: .top(0.16))
        }
        return overlays
    }
}
