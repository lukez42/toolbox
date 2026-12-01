import Cocoa
import CoreGraphics
import Foundation

// MARK: - Paths & Constants (Portable across macOS users)

func resolveSiphonHome() -> URL {
    if let envHome = ProcessInfo.processInfo.environment["SIPHON_HOME"], !envHome.isEmpty {
        return URL(fileURLWithPath: (envHome as NSString).expandingTildeInPath)
    }
    if let plistDir = Bundle.main.object(forInfoDictionaryKey: "SiphonDataDir") as? String, !plistDir.isEmpty {
        return URL(fileURLWithPath: (plistDir as NSString).expandingTildeInPath)
    }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Siphon")
}

let ROOT_URL = resolveSiphonHome()
let ROOT_PATH = ROOT_URL.path
let INBOX_URL = ROOT_URL.appendingPathComponent("inbox")
let OUT_URL = ROOT_URL.appendingPathComponent("transcripts")
let LOGS_URL = ROOT_URL.appendingPathComponent("logs")
let SETTINGS_URL = ROOT_URL.appendingPathComponent("settings.json")
let ASR_BIN = ROOT_URL.appendingPathComponent(".venv/bin/mlx-qwen3-asr").path
let WX_DIR = ROOT_URL.appendingPathComponent("tools/wx_channels_download").path
let WX_BIN = ROOT_URL.appendingPathComponent("tools/wx_channels_download/wx_video_download").path
let WX_LOG = LOGS_URL.appendingPathComponent("wx_channels.log").path

let ENV_PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
let MEDIA_EXTS: Set<String> = ["mp4", "m4a", "mov", "mkv", "webm", "mp3", "wav", "aac", "flv"]

let ACCENT_TEAL = NSColor(calibratedRed: 0.11, green: 0.78, blue: 0.76, alpha: 1.0)
let ACCENT_GOLD = NSColor(calibratedRed: 0.96, green: 0.74, blue: 0.30, alpha: 1.0)

struct AppSettings: Codable {
    var model: String = "1.7b"
    var srt: Bool = true
    var auto_copy: Bool = true
    var menu_anim_style: String = "wave" // "wave" or "dot"

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = (try? c.decode(String.self, forKey: .model)) ?? "1.7b"
        srt = (try? c.decode(Bool.self, forKey: .srt)) ?? true
        auto_copy = (try? c.decode(Bool.self, forKey: .auto_copy)) ?? true
        menu_anim_style = (try? c.decode(String.self, forKey: .menu_anim_style)) ?? "wave"
    }
}

// MARK: - Shell & System Helpers

@discardableResult
func runShell(_ executable: String, _ args: [String], cwd: String? = nil) -> (Int32, String, String) {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: executable)
    proc.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = ENV_PATH
    proc.environment = env
    if let cwd = cwd {
        proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
    }
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardOutput = outPipe
    proc.standardError = errPipe
    do {
        try proc.run()
        proc.waitUntilExit()
        let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (proc.terminationStatus, out, err)
    } catch {
        return (-1, "", error.localizedDescription)
    }
}

func notify(title: String, subtitle: String, body: String = "") {
    func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }
    let script = "display notification \"\(esc(body))\" with title \"\(esc(title))\" subtitle \"\(esc(subtitle))\""
    DispatchQueue.global(qos: .utility).async {
        _ = runShell("/usr/bin/osascript", ["-e", script])
    }
}

func copyToClipboard(_ text: String) {
    DispatchQueue.main.async {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}

func isTCPPortOpen(host: String, port: UInt16) -> Bool {
    let sock = socket(AF_INET, SOCK_STREAM, 0)
    guard sock >= 0 else { return false }
    defer { close(sock) }

    var timeout = timeval(tv_sec: 0, tv_usec: 200_000)
    setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr.s_addr = inet_addr(host)

    let res = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    return res == 0
}

func isWxRunning() -> Bool {
    if isTCPPortOpen(host: "127.0.0.1", port: 2022) || isTCPPortOpen(host: "127.0.0.1", port: 2023) {
        return true
    }
    let (rc, _, _) = runShell("/usr/bin/pgrep", ["-x", "wx_video_download"])
    return rc == 0
}

func isProxyOn2023() -> Bool {
    let (rc, out, _) = runShell("/usr/sbin/networksetup", ["-getwebproxy", "Wi-Fi"])
    return rc == 0 && out.contains("Enabled: Yes") && out.contains("127.0.0.1") && out.contains("2023")
}

func probeDuration(_ fileURL: URL) -> Double? {
    let ffprobe = FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/ffprobe")
        ? "/opt/homebrew/bin/ffprobe"
        : "/usr/local/bin/ffprobe"
    let (rc, out, _) = runShell(ffprobe, [
        "-v", "error",
        "-show_entries", "format=duration",
        "-of", "default=noprint_wrappers=1:nokey=1",
        fileURL.path
    ])
    guard rc == 0 else { return nil }
    return Double(out.trimmingCharacters(in: .whitespacesAndNewlines))
}

func sfImage(_ name: String, pointSize: CGFloat = 14, weight: NSFont.Weight = .medium) -> NSImage? {
    let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
}

// MARK: - Siphon 18pt Monochrome Menu Bar Icon (1:1 Match to Yin-Yang Drop Logo)

func makeSiphonDropPath(cx: CGFloat = 9.0, bottomY: CGFloat = 1.8, topY: CGFloat = 16.4, halfW: CGFloat = 5.9) -> NSBezierPath {
    let p = NSBezierPath()
    let midY = bottomY + halfW * 0.96
    p.move(to: NSPoint(x: cx, y: topY))
    p.curve(to: NSPoint(x: cx + halfW, y: midY),
            controlPoint1: NSPoint(x: cx + halfW * 0.40, y: topY - 3.1),
            controlPoint2: NSPoint(x: cx + halfW * 1.02, y: midY + 3.2))
    p.curve(to: NSPoint(x: cx, y: bottomY),
            controlPoint1: NSPoint(x: cx + halfW, y: bottomY + (midY - bottomY) * 0.36),
            controlPoint2: NSPoint(x: cx + halfW * 0.56, y: bottomY))
    p.curve(to: NSPoint(x: cx - halfW, y: midY),
            controlPoint1: NSPoint(x: cx - halfW * 0.56, y: bottomY),
            controlPoint2: NSPoint(x: cx - halfW, y: bottomY + (midY - bottomY) * 0.36))
    p.curve(to: NSPoint(x: cx, y: topY),
            controlPoint1: NSPoint(x: cx - halfW * 1.02, y: midY + 3.2),
            controlPoint2: NSPoint(x: cx - halfW * 0.40, y: topY - 3.1))
    p.close()
    return p
}

func makeSiphonTaijiPath(cx: CGFloat = 9.0, midY: CGFloat = 7.7, lobeR: CGFloat = 3.3, tiltCCWDeg: CGFloat = 15, closeBottom: Bool) -> NSBezierPath {
    let raw = CGMutablePath()
    let outerX = lobeR * 2.0
    if closeBottom {
        raw.move(to: CGPoint(x: -outerX, y: -12.0))
        raw.addLine(to: CGPoint(x: -outerX, y: 0))
    } else {
        raw.move(to: CGPoint(x: -outerX, y: 0))
    }
    raw.addArc(center: CGPoint(x: -lobeR, y: 0), radius: lobeR, startAngle: .pi, endAngle: 0, clockwise: true)
    raw.addArc(center: CGPoint(x: lobeR, y: 0), radius: lobeR, startAngle: .pi, endAngle: 0, clockwise: false)
    if closeBottom {
        raw.addLine(to: CGPoint(x: outerX, y: -12.0))
        raw.closeSubpath()
    }
    let rad = tiltCCWDeg * CGFloat.pi / 180.0
    var xform = CGAffineTransform(translationX: cx, y: midY).rotated(by: rad)
    let transformed = raw.mutableCopy(using: &xform)!
    return NSBezierPath(cgPath: transformed)
}

func makeSiphonWavePath(cx: CGFloat = 9.0, waveY: CGFloat = 7.8, amp: CGFloat = 1.65, halfSpan: CGFloat = 6.5, phase: CGFloat = 0, closeBottom: Bool) -> NSBezierPath {
    let p = NSBezierPath()
    let steps = 36
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let x = (cx - halfSpan) + t * (2 * halfSpan)
        let angle = (x - cx) / halfSpan * CGFloat.pi + phase
        let y = waveY - amp * sin(angle)
        if i == 0 { p.move(to: NSPoint(x: x, y: y)) }
        else { p.line(to: NSPoint(x: x, y: y)) }
    }
    if closeBottom {
        p.line(to: NSPoint(x: cx + halfSpan, y: 0))
        p.line(to: NSPoint(x: cx - halfSpan, y: 0))
        p.close()
    }
    return p
}

/// Renders Siphon's crisp 18x18pt Retina monochrome template icon matching the Taiji drop logo 1:1.
/// - idle:   outline teardrop + curvier Taiji bottom lobe fill
/// - active: crisp solid teardrop with knocked-out curvier Taiji S-curve seam
/// - wave:   Option 1 — same teardrop filling smoothly from bottom to top with rippling liquid (progress 0...1)
/// - dot:    Option 2 — same filled Taiji teardrop + cutout halo + single calm breathing corner dot
func renderSiphonMenuIcon(mode: String, phase: CGFloat = 0, progress: CGFloat = 0.5) -> NSImage {
    let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        let drop = makeSiphonDropPath()

        if mode == "idle" {
            // Classic curvier Taiji half-filled teardrop outline
            NSGraphicsContext.saveGraphicsState()
            drop.addClip()
            NSColor.black.withAlphaComponent(0.32).setFill()
            makeSiphonTaijiPath(closeBottom: true).fill()
            NSColor.black.setStroke()
            let seam = makeSiphonTaijiPath(closeBottom: false)
            seam.lineWidth = 1.25
            seam.stroke()
            NSGraphicsContext.restoreGraphicsState()

            NSColor.black.setStroke()
            drop.lineWidth = 1.45
            drop.lineJoinStyle = .round
            drop.stroke()
        } else if mode == "active" {
            // Solid bold drop with crisp knocked-out curvier Taiji S-curve
            NSColor.black.setFill()
            drop.fill()

            NSGraphicsContext.current?.compositingOperation = .clear
            let seam = makeSiphonTaijiPath(closeBottom: false)
            seam.lineWidth = 1.65
            seam.lineCapStyle = .round
            seam.stroke()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
        } else if mode == "wave" {
            // Option 1: Rising liquid progress fill with smooth curvier Yin-Yang ripple inside the teardrop
            let p = max(0.08, min(1.0, progress))
            let minY: CGFloat = 2.8
            let maxY: CGFloat = 15.6
            let levelY = minY + (maxY - minY) * p
            let edgeDamp = min(1.0, (1.0 - p) * 5.0 + 0.25)
            let amp: CGFloat = 1.75 * edgeDamp

            NSGraphicsContext.saveGraphicsState()
            drop.addClip()
            NSColor.black.withAlphaComponent(0.92).setFill()
            makeSiphonWavePath(waveY: levelY, amp: amp, halfSpan: 6.4, phase: phase, closeBottom: true).fill()
            NSGraphicsContext.restoreGraphicsState()

            NSColor.black.setStroke()
            drop.lineWidth = 1.45
            drop.lineJoinStyle = .round
            drop.stroke()
        } else {
            // Option 2: Same active Taiji drop + clean halo cutout + single calm breathing corner dot
            NSColor.black.setFill()
            drop.fill()

            NSGraphicsContext.current?.compositingOperation = .clear
            let seam = makeSiphonTaijiPath(closeBottom: false)
            seam.lineWidth = 1.6
            seam.stroke()

            let bc = NSPoint(x: 14.3, y: 3.7)
            let haloR: CGFloat = 3.3
            NSBezierPath(ovalIn: NSRect(x: bc.x - haloR, y: bc.y - haloR, width: haloR * 2, height: haloR * 2)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver

            let norm = (sin(phase) + 1.0) * 0.5
            let alpha = 0.25 + 0.75 * norm
            let r: CGFloat = 1.85 + 0.45 * norm
            NSColor.black.withAlphaComponent(alpha).setFill()
            NSBezierPath(ovalIn: NSRect(x: bc.x - r, y: bc.y - r, width: r * 2, height: r * 2)).fill()
        }
        return true
    }
    img.isTemplate = true
    return img
}

// MARK: - Custom Tactile Mac Controls (Control Center Aesthetic)

class GlassTileButton: NSControl {
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subLabel = NSTextField(labelWithString: "")
    private var isHovered = false
    private var isPressed = false
    private var trackingArea: NSTrackingArea?

    var isOn: Bool = false { didSet { needsDisplay = true; updateColors() } }
    var accentColor: NSColor = ACCENT_TEAL { didSet { needsDisplay = true; updateColors() } }
    var onClick: (() -> Void)?

    init(frame: NSRect, symbol: String, title: String, subtitle: String, accent: NSColor = ACCENT_TEAL) {
        self.accentColor = accent
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.masksToBounds = true

        iconView.frame = NSRect(x: 12, y: frame.height - 32, width: 20, height: 20)
        iconView.image = sfImage(symbol, pointSize: 15, weight: .semibold)
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        titleLabel.stringValue = title
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.frame = NSRect(x: 12, y: 20, width: frame.width - 24, height: 17)
        addSubview(titleLabel)

        subLabel.stringValue = subtitle
        subLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        subLabel.frame = NSRect(x: 12, y: 7, width: frame.width - 24, height: 14)
        addSubview(subLabel)

        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    func setSubtitle(_ text: String) {
        subLabel.stringValue = text
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        trackingArea = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { isPressed = true; needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside { onClick?() }
    }

    private func updateColors() {
        if isOn {
            iconView.contentTintColor = accentColor
            titleLabel.textColor = .labelColor
            subLabel.textColor = accentColor.withAlphaComponent(0.92)
        } else {
            iconView.contentTintColor = .secondaryLabelColor
            titleLabel.textColor = .labelColor.withAlphaComponent(0.85)
            subLabel.textColor = .tertiaryLabelColor
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13)
        let bg: NSColor
        if isOn {
            let alpha: CGFloat = isPressed ? 0.28 : (isHovered ? 0.24 : 0.18)
            bg = accentColor.withAlphaComponent(alpha)
        } else {
            let alpha: CGFloat = isPressed ? 0.14 : (isHovered ? 0.10 : 0.06)
            bg = NSColor.labelColor.withAlphaComponent(alpha)
        }
        bg.setFill()
        path.fill()

        let strokeColor = isOn
            ? accentColor.withAlphaComponent(0.45)
            : NSColor.labelColor.withAlphaComponent(isHovered ? 0.16 : 0.09)
        strokeColor.setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}

class IconPillToggle: NSControl {
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var isHovered = false
    private var isPressed = false
    private var trackingArea: NSTrackingArea?

    var isOn: Bool = false { didSet { needsDisplay = true; updateTint() } }
    var accentColor: NSColor = ACCENT_TEAL
    var onClick: (() -> Void)?

    init(frame: NSRect, symbol: String, text: String, tooltip: String, accent: NSColor = ACCENT_TEAL) {
        self.accentColor = accent
        super.init(frame: frame)
        self.toolTip = tooltip
        wantsLayer = true
        layer?.cornerRadius = 9

        iconView.frame = NSRect(x: 9, y: (frame.height - 14) / 2, width: 14, height: 14)
        iconView.image = sfImage(symbol, pointSize: 11.5, weight: .semibold)
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        label.stringValue = text
        label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        label.frame = NSRect(x: 26, y: (frame.height - 15) / 2, width: frame.width - 32, height: 15)
        addSubview(label)

        updateTint()
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateContent(symbol: String, text: String) {
        iconView.image = sfImage(symbol, pointSize: 11.5, weight: .semibold)
        label.stringValue = text
        updateTint()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        trackingArea = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { isPressed = true; needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside { onClick?() }
    }

    private func updateTint() {
        iconView.contentTintColor = isOn ? accentColor : .secondaryLabelColor
        label.textColor = isOn ? .labelColor : .secondaryLabelColor
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        if isOn {
            accentColor.withAlphaComponent(isPressed ? 0.26 : (isHovered ? 0.21 : 0.15)).setFill()
        } else {
            NSColor.labelColor.withAlphaComponent(isPressed ? 0.12 : (isHovered ? 0.09 : 0.05)).setFill()
        }
        path.fill()
        (isOn ? accentColor.withAlphaComponent(0.35) : NSColor.labelColor.withAlphaComponent(0.08)).setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}

class DockActionButton: NSControl {
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var isHovered = false
    private var isPressed = false
    private var trackingArea: NSTrackingArea?

    var destructive: Bool = false
    var onClick: (() -> Void)?

    init(frame: NSRect, symbol: String, title: String, tooltip: String, destructive: Bool = false) {
        self.destructive = destructive
        super.init(frame: frame)
        self.toolTip = tooltip
        wantsLayer = true
        layer?.cornerRadius = 10

        iconView.frame = NSRect(x: (frame.width - 18) / 2, y: 18, width: 18, height: 18)
        iconView.image = sfImage(symbol, pointSize: 14, weight: .medium)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.contentTintColor = .secondaryLabelColor
        addSubview(iconView)

        label.stringValue = title
        label.alignment = .center
        label.font = NSFont.systemFont(ofSize: 9.5, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.frame = NSRect(x: 0, y: 4, width: frame.width, height: 12)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        trackingArea = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        let tint: NSColor = destructive ? .systemRed : .labelColor
        iconView.contentTintColor = tint
        label.textColor = tint
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
        iconView.contentTintColor = .secondaryLabelColor
        label.textColor = .secondaryLabelColor
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) { isPressed = true; needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isHovered || isPressed else { return }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        let base: NSColor = destructive ? .systemRed : .labelColor
        base.withAlphaComponent(isPressed ? 0.16 : 0.09).setFill()
        path.fill()
    }
}

class PowerPillButton: NSControl {
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "OFF")
    private var isHovered = false
    private var isPressed = false
    private var trackingArea: NSTrackingArea?

    var isOn: Bool = false { didSet { needsDisplay = true; updateVisuals() } }
    var onClick: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        self.toolTip = "Toggle Capture + Auto-Transcribe"
        wantsLayer = true
        layer?.cornerRadius = frame.height / 2

        iconView.frame = NSRect(x: 11, y: (frame.height - 13) / 2, width: 13, height: 13)
        iconView.image = sfImage("power", pointSize: 12, weight: .bold)
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        label.font = NSFont.systemFont(ofSize: 11.5, weight: .bold)
        label.frame = NSRect(x: 27, y: (frame.height - 15) / 2, width: frame.width - 34, height: 15)
        addSubview(label)

        updateVisuals()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateVisuals() {
        label.stringValue = isOn ? "ON" : "OFF"
        iconView.contentTintColor = isOn ? NSColor(calibratedRed: 0.04, green: 0.12, blue: 0.16, alpha: 1.0) : .secondaryLabelColor
        label.textColor = isOn ? NSColor(calibratedRed: 0.04, green: 0.12, blue: 0.16, alpha: 1.0) : .secondaryLabelColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        trackingArea = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { isPressed = true; needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        needsDisplay = true
        if inside { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        if isOn {
            ACCENT_TEAL.withAlphaComponent(isPressed ? 0.80 : (isHovered ? 0.92 : 1.0)).setFill()
        } else {
            NSColor.labelColor.withAlphaComponent(isPressed ? 0.16 : (isHovered ? 0.11 : 0.07)).setFill()
        }
        path.fill()
        if !isOn {
            NSColor.labelColor.withAlphaComponent(0.10).setStroke()
            path.lineWidth = 1.0
            path.stroke()
        }
    }
}

// MARK: - AppDelegate

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var settings = AppSettings()

    // Status bar
    var statusItem: NSStatusItem!
    var iconIdle: NSImage!
    var iconActive: NSImage!
    var lastIconState = ""
    var animTimer: Timer?
    var animPhase: CGFloat = 0
    var previewStart: Date?
    var previewUntil: Date?
    var displayProgress: CGFloat = 0.12
    var targetProgress: CGFloat = 0.12

    var mShow: NSMenuItem!
    var mStatus: NSMenuItem!
    var mMaster: NSMenuItem!
    var mWx: NSMenuItem!
    var mWatch: NSMenuItem!
    var mModel17: NSMenuItem!
    var mModel06: NSMenuItem!
    var mAnimWave: NSMenuItem!
    var mAnimDot: NSMenuItem!
    var mSrt: NSMenuItem!
    var mCopy: NSMenuItem!

    // Minimal Frosted Control Center Window
    var window: NSWindow!
    var statusLbl: NSTextField!
    var powerPill: PowerPillButton!
    var captureTile: GlassTileButton!
    var autoTile: GlassTileButton!
    var modelSeg: NSSegmentedControl!
    var srtPill: IconPillToggle!
    var copyPill: IconPillToggle!
    var animPill: IconPillToggle!

    // Background runtime state
    let stateLock = NSLock()
    var wxProc: Process?
    var wxBusy = false
    var watcherRunning = false
    var transcribingName: String?
    var lastStatus = "Idle"
    var seenFiles: Set<String> = []
    var pollTimer: Timer?
    var watchTimer: DispatchSourceTimer?
    let workerQueue = DispatchQueue(label: "local.chinesesocial.siphon.worker", qos: .userInitiated)
    let wxQueue = DispatchQueue(label: "local.chinesesocial.siphon.wx", qos: .userInitiated)

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        let fm = FileManager.default
        try? fm.createDirectory(at: INBOX_URL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: OUT_URL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: LOGS_URL, withIntermediateDirectories: true)

        loadSettings()
        seedSeenFiles()
        buildStatusBar()
        buildWindow()

        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
            self?.refreshUI()
        }

        refreshUI()
        showWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopAnimTimer()
        stopWatcher()
        if isWxRunning() || isProxyOn2023() {
            stopWxSync()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        window.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
        return false
    }

    // MARK: Settings

    func loadSettings() {
        if let data = try? Data(contentsOf: SETTINGS_URL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        }
    }

    func saveSettings() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(settings) {
            try? data.write(to: SETTINGS_URL)
        }
    }

    func currentModelRepo() -> String {
        settings.model == "0.6b" ? "Qwen/Qwen3-ASR-0.6B" : "Qwen/Qwen3-ASR-1.7B"
    }

    func seedSeenFiles() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: INBOX_URL, includingPropertiesForKeys: nil) else { return }
        for f in files {
            guard MEDIA_EXTS.contains(f.pathExtension.lowercased()) else { continue }
            let txt = OUT_URL.appendingPathComponent(f.deletingPathExtension().lastPathComponent + ".txt")
            if FileManager.default.fileExists(atPath: txt.path) {
                seenFiles.insert(f.standardizedFileURL.path)
            }
        }
    }

    // MARK: Menu Bar

    func buildStatusBar() {
        iconIdle = renderSiphonMenuIcon(mode: "idle")
        iconActive = renderSiphonMenuIcon(mode: "active")

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "SiphonStatusItem"
        statusItem.isVisible = true

        if let btn = statusItem.button {
            btn.toolTip = "Siphon"
            btn.image = iconIdle
            btn.title = ""
        }

        let menu = NSMenu()
        menu.autoenablesItems = false

        mShow = makeMenuItem("Open Siphon", #selector(handleShowPanel))
        mStatus = makeMenuItem("Idle", nil)
        mStatus.isEnabled = false

        mMaster = makeMenuItem("Turn ON", #selector(handleMasterToggle))
        mWx = makeMenuItem("Capture (WeChat Proxy)", #selector(handleWxToggle))
        mWatch = makeMenuItem("Auto-Transcribe Inbox", #selector(handleWatchToggle))

        let modelParent = NSMenuItem(title: "ASR Model", action: nil, keyEquivalent: "")
        let modelSub = NSMenu()
        mModel17 = makeMenuItem("Qwen3-ASR 1.7B  (Pro)", #selector(handleModel17))
        mModel06 = makeMenuItem("Qwen3-ASR 0.6B  (Fast)", #selector(handleModel06))
        modelSub.addItem(mModel17)
        modelSub.addItem(mModel06)
        modelParent.submenu = modelSub

        let animParent = NSMenuItem(title: "Menu Bar Animation", action: nil, keyEquivalent: "")
        let animSub = NSMenu()
        mAnimWave = makeMenuItem("Liquid Wave", #selector(handleAnimWave))
        mAnimDot = makeMenuItem("Corner Dot", #selector(handleAnimDot))
        animSub.addItem(mAnimWave)
        animSub.addItem(mAnimDot)
        animSub.addItem(NSMenuItem.separator())
        animSub.addItem(makeMenuItem("Preview (5s)", #selector(handlePreviewAnim)))
        animParent.submenu = animSub

        mSrt = makeMenuItem("SRT / VTT Subtitles", #selector(handleMenuSrtToggle))
        mCopy = makeMenuItem("Auto-Copy Clipboard", #selector(handleMenuCopyToggle))

        menu.addItem(mShow)
        menu.addItem(mStatus)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(mMaster)
        menu.addItem(mWx)
        menu.addItem(mWatch)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(modelParent)
        menu.addItem(animParent)
        menu.addItem(mSrt)
        menu.addItem(mCopy)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeMenuItem("Transcribe File...", #selector(handlePickFile)))
        menu.addItem(makeMenuItem("Copy Latest", #selector(handleCopyLatest)))
        menu.addItem(makeMenuItem("Transcripts Folder", #selector(handleOpenTranscripts)))
        menu.addItem(makeMenuItem("Inbox Folder", #selector(handleOpenInbox)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeMenuItem("Quit Siphon", #selector(handleQuit)))

        statusItem.menu = menu
    }

    func makeMenuItem(_ title: String, _ action: Selector?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: Classic Translucent Mac Window (Compact, Icon-Driven)

    func buildWindow() {
        let w: CGFloat = 312
        let h: CGFloat = 326
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: style, backing: .buffered, defer: false)
        window.title = "Siphon"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.delegate = self
        window.center()

        // Native Apple Control Center vibrancy backdrop
        let vib = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        vib.material = .hudWindow
        vib.blendingMode = .behindWindow
        vib.state = .active
        vib.autoresizingMask = [.width, .height]
        window.contentView = vib

        // 1. Header Row (Logo + Siphon + Quiet Status + Power Pill)
        let headerY = h - 76
        if let appIcon = NSApp.applicationIconImage {
            let iconView = NSImageView(frame: NSRect(x: 18, y: headerY, width: 42, height: 42))
            iconView.image = appIcon
            vib.addSubview(iconView)
        }

        let nameLbl = NSTextField(labelWithString: "Siphon")
        nameLbl.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        nameLbl.frame = NSRect(x: 68, y: headerY + 19, width: 140, height: 20)
        vib.addSubview(nameLbl)

        statusLbl = NSTextField(labelWithString: "Idle")
        statusLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        statusLbl.textColor = .secondaryLabelColor
        statusLbl.lineBreakMode = .byTruncatingMiddle
        statusLbl.frame = NSRect(x: 68, y: headerY + 3, width: 152, height: 16)
        vib.addSubview(statusLbl)

        powerPill = PowerPillButton(frame: NSRect(x: w - 82, y: headerY + 7, width: 64, height: 28))
        powerPill.onClick = { [weak self] in self?.handleMasterToggle() }
        vib.addSubview(powerPill)

        // 2. Two Frosted Control Center Tiles (Capture & Auto)
        let tileY = h - 160
        captureTile = GlassTileButton(
            frame: NSRect(x: 18, y: tileY, width: 133, height: 70),
            symbol: "antenna.radiowaves.left.and.right",
            title: "Capture",
            subtitle: "WeChat Off",
            accent: ACCENT_TEAL
        )
        captureTile.toolTip = "WeChat Channels local proxy capture"
        captureTile.onClick = { [weak self] in self?.handleWxToggle() }
        vib.addSubview(captureTile)

        autoTile = GlassTileButton(
            frame: NSRect(x: 161, y: tileY, width: 133, height: 70),
            symbol: "sparkles",
            title: "Auto",
            subtitle: "Inbox Off",
            accent: ACCENT_GOLD
        )
        autoTile.toolTip = "Automatically transcribe new videos in inbox"
        autoTile.onClick = { [weak self] in self?.handleWatchToggle() }
        vib.addSubview(autoTile)

        // 3. Compact Model Selector Row (Icon + Segmented Pill)
        let modelY = h - 204
        let cpuIcon = NSImageView(frame: NSRect(x: 20, y: modelY + 5, width: 16, height: 16))
        cpuIcon.image = sfImage("cpu", pointSize: 13, weight: .medium)
        cpuIcon.contentTintColor = .secondaryLabelColor
        cpuIcon.toolTip = "Local Apple Silicon MLX Model"
        vib.addSubview(cpuIcon)

        modelSeg = NSSegmentedControl(labels: ["1.7B Pro", "0.6B Fast"], trackingMode: .selectOne, target: self, action: #selector(handleModelChange(_:)))
        modelSeg.frame = NSRect(x: 44, y: modelY, width: w - 62, height: 26)
        modelSeg.setWidth((w - 66) / 2, forSegment: 0)
        modelSeg.setWidth((w - 66) / 2, forSegment: 1)
        modelSeg.toolTip = "1.7B Pro: Best accuracy (~12x) · 0.6B Fast: Ultra fast (~25x)"
        vib.addSubview(modelSeg)

        // 4. Three Compact Icon-Pill Toggles (SRT · Copy · Menu Anim)
        let pillY = h - 246
        let pillW: CGFloat = 87
        let gap: CGFloat = 7.5

        srtPill = IconPillToggle(
            frame: NSRect(x: 18, y: pillY, width: pillW, height: 28),
            symbol: "captions.bubble",
            text: "SRT",
            tooltip: "Generate timestamped SRT / VTT subtitles",
            accent: ACCENT_TEAL
        )
        srtPill.onClick = { [weak self] in self?.handleMenuSrtToggle() }
        vib.addSubview(srtPill)

        copyPill = IconPillToggle(
            frame: NSRect(x: 18 + pillW + gap, y: pillY, width: pillW, height: 28),
            symbol: "doc.on.clipboard",
            text: "Copy",
            tooltip: "Auto-copy finished transcript to clipboard",
            accent: ACCENT_TEAL
        )
        copyPill.onClick = { [weak self] in self?.handleMenuCopyToggle() }
        vib.addSubview(copyPill)

        animPill = IconPillToggle(
            frame: NSRect(x: 18 + (pillW + gap) * 2, y: pillY, width: pillW, height: 28),
            symbol: "waveform",
            text: "Wave",
            tooltip: "Click to toggle & preview menu bar animation (Wave / Dot)",
            accent: ACCENT_GOLD
        )
        animPill.isOn = true
        animPill.onClick = { [weak self] in self?.toggleAndPreviewAnim() }
        vib.addSubview(animPill)

        // Subtle hair-line separator
        let sep = NSBox(frame: NSRect(x: 18, y: 66, width: w - 36, height: 1))
        sep.boxType = .separator
        vib.addSubview(sep)

        // 5. Bottom Icon Dock Bar (5 crisp SF Symbol buttons)
        let dockY: CGFloat = 14
        let dockW: CGFloat = (w - 36) / 5.0
        let actions: [(String, String, String, Bool, () -> Void)] = [
            ("plus.circle", "File", "Transcribe a local video/audio file", false, { [weak self] in self?.handlePickFile() }),
            ("doc.on.doc", "Copy", "Copy latest transcript to clipboard", false, { [weak self] in self?.handleCopyLatest() }),
            ("folder", "Output", "Open Transcripts folder", false, { [weak self] in self?.handleOpenTranscripts() }),
            ("tray.and.arrow.down", "Inbox", "Open Inbox watch folder", false, { [weak self] in self?.handleOpenInbox() }),
            ("power", "Quit", "Stop capture & quit Siphon", true, { [weak self] in self?.handleQuit() }),
        ]
        for (idx, item) in actions.enumerated() {
            let btn = DockActionButton(
                frame: NSRect(x: 18 + CGFloat(idx) * dockW, y: dockY, width: dockW, height: 42),
                symbol: item.0,
                title: item.1,
                tooltip: item.2,
                destructive: item.3
            )
            btn.onClick = item.4
            vib.addSubview(btn)
        }
    }

    func showWindow() {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Animation & UI Sync

    func startAnimTimerIfNeeded() {
        guard animTimer == nil else { return }
        animPhase = 0
        displayProgress = 0.10
        animTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 18.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.animPhase += 0.22

            var goal: CGFloat
            if let pStart = self.previewStart, let pEnd = self.previewUntil, pEnd > Date() {
                let total = max(0.1, pEnd.timeIntervalSince(pStart))
                let frac = CGFloat(min(1.0, max(0.0, Date().timeIntervalSince(pStart) / total)))
                goal = 0.12 + 0.88 * frac
            } else {
                self.stateLock.lock()
                goal = self.targetProgress
                self.stateLock.unlock()
            }

            // Fluidly ease liquid level upward toward real transcription progress
            self.displayProgress += (goal - self.displayProgress) * 0.10
            let mode = self.settings.menu_anim_style == "dot" ? "dot" : "wave"
            if let btn = self.statusItem.button {
                btn.image = renderSiphonMenuIcon(mode: mode, phase: self.animPhase, progress: self.displayProgress)
            }
        }
    }

    func stopAnimTimer() {
        animTimer?.invalidate()
        animTimer = nil
    }

    func refreshUI() {
        let wxOn = isWxRunning()
        stateLock.lock()
        let watchOn = watcherRunning
        let transcribing = transcribingName
        let statusNote = lastStatus
        let liveProg = targetProgress
        stateLock.unlock()

        let isPreviewing = (previewUntil != nil && previewUntil! > Date())
        if !isPreviewing {
            previewStart = nil
            previewUntil = nil
        }
        let isBusy = (transcribing != nil) || isPreviewing

        if isBusy {
            lastIconState = "busy:\(settings.menu_anim_style)"
            startAnimTimerIfNeeded()
        } else {
            stopAnimTimer()
            if let btn = statusItem.button {
                let key = (wxOn || watchOn) ? "active" : "idle"
                if key != lastIconState {
                    lastIconState = key
                    btn.image = (wxOn || watchOn) ? iconActive : iconIdle
                }
            }
        }

        // Concise status text with real progress percentage
        if transcribing != nil {
            let pct = Int(round(min(99, max(1, liveProg * 100))))
            statusLbl.stringValue = "Transcribing · \(pct)%"
            statusLbl.textColor = ACCENT_TEAL
            mStatus.title = "Transcribing · \(pct)%"
        } else if isPreviewing {
            let styleName = settings.menu_anim_style == "dot" ? "Corner Dot" : "Liquid Fill"
            let pct = Int(round(min(100, max(0, displayProgress * 100))))
            statusLbl.stringValue = settings.menu_anim_style == "dot" ? "Preview · \(styleName)" : "Preview · \(pct)%"
            statusLbl.textColor = ACCENT_GOLD
            mStatus.title = "Preview · \(styleName)"
        } else if wxOn && watchOn {
            statusLbl.stringValue = "Listening · \(settings.model.uppercased())"
            statusLbl.textColor = ACCENT_TEAL
            mStatus.title = "Listening · \(settings.model.uppercased())"
        } else if wxOn {
            statusLbl.stringValue = "Capture Active"
            statusLbl.textColor = ACCENT_TEAL
            mStatus.title = "Capture Active"
        } else if watchOn {
            statusLbl.stringValue = "Watching Inbox"
            statusLbl.textColor = ACCENT_GOLD
            mStatus.title = "Watching Inbox"
        } else {
            statusLbl.stringValue = statusNote
            statusLbl.textColor = .secondaryLabelColor
            mStatus.title = statusNote
        }

        let anyOn = wxOn || watchOn
        powerPill.isOn = anyOn
        mMaster.title = anyOn ? "Turn OFF" : "Turn ON"

        captureTile.isOn = wxOn
        captureTile.setSubtitle(wxOn ? "Active" : "WeChat Off")
        mWx.state = wxOn ? .on : .off

        autoTile.isOn = watchOn
        autoTile.setSubtitle(watchOn ? "Watching" : "Inbox Off")
        mWatch.state = watchOn ? .on : .off

        let is17 = settings.model != "0.6b"
        modelSeg.selectedSegment = is17 ? 0 : 1
        mModel17.state = is17 ? .on : .off
        mModel06.state = is17 ? .off : .on

        srtPill.isOn = settings.srt
        mSrt.state = settings.srt ? .on : .off

        copyPill.isOn = settings.auto_copy
        mCopy.state = settings.auto_copy ? .on : .off

        let isWave = settings.menu_anim_style != "dot"
        animPill.updateContent(symbol: isWave ? "waveform" : "circle.inset.filled", text: isWave ? "Wave" : "Dot")
        mAnimWave.state = isWave ? .on : .off
        mAnimDot.state = isWave ? .off : .on
    }

    // MARK: Actions

    @objc func handleShowPanel() { showWindow() }

    @objc func handleMasterToggle() {
        stateLock.lock()
        let watchOn = watcherRunning
        stateLock.unlock()
        if isWxRunning() || watchOn {
            stopWatcher()
            wxQueue.async { [weak self] in self?.stopWxSync() }
        } else {
            startWatcher()
            wxQueue.async { [weak self] in self?.startWxSync() }
        }
        refreshUI()
    }

    @objc func handleWxToggle() {
        if isWxRunning() {
            wxQueue.async { [weak self] in self?.stopWxSync() }
        } else {
            wxQueue.async { [weak self] in self?.startWxSync() }
        }
    }

    @objc func handleWatchToggle() {
        stateLock.lock()
        let watchOn = watcherRunning
        stateLock.unlock()
        if watchOn { stopWatcher() } else { startWatcher() }
        refreshUI()
    }

    @objc func handleModelChange(_ sender: NSSegmentedControl) {
        setModel(sender.selectedSegment == 0 ? "1.7b" : "0.6b")
    }

    @objc func handleModel17() { setModel("1.7b") }
    @objc func handleModel06() { setModel("0.6b") }

    func setModel(_ key: String) {
        settings.model = key
        saveSettings()
        refreshUI()
    }

    func toggleAndPreviewAnim() {
        let next = (settings.menu_anim_style == "dot") ? "wave" : "dot"
        setAnimStyle(next)
    }

    @objc func handleAnimWave() { setAnimStyle("wave") }
    @objc func handleAnimDot() { setAnimStyle("dot") }

    func setAnimStyle(_ style: String) {
        settings.menu_anim_style = style
        saveSettings()
        previewStart = Date()
        previewUntil = Date().addingTimeInterval(5.0)
        displayProgress = 0.12
        refreshUI()
    }

    @objc func handlePreviewAnim() {
        previewStart = Date()
        previewUntil = Date().addingTimeInterval(5.0)
        displayProgress = 0.12
        refreshUI()
    }

    @objc func handleMenuSrtToggle() {
        settings.srt.toggle()
        saveSettings()
        refreshUI()
    }

    @objc func handleMenuCopyToggle() {
        settings.auto_copy.toggle()
        saveSettings()
        refreshUI()
    }

    @objc func handlePickFile() {
        let panel = NSOpenPanel()
        panel.title = "Transcribe Media File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            workerQueue.async { [weak self] in self?.transcribeFile(url) }
        }
    }

    @objc func handleCopyLatest() {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: OUT_URL,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        let txts = files.filter { $0.pathExtension.lowercased() == "txt" }
            .sorted {
                let d1 = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let d2 = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return d1 > d2
            }
        guard let latest = txts.first,
              let text = try? String(contentsOf: latest, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            notify(title: "Siphon", subtitle: "No transcripts yet", body: "Capture a video or choose a local file first.")
            return
        }
        copyToClipboard(text)
        notify(title: "Siphon · Copied", subtitle: String(latest.lastPathComponent.prefix(45)), body: "\(text.count) chars on clipboard.")
    }

    @objc func handleOpenTranscripts() { NSWorkspace.shared.open(OUT_URL) }
    @objc func handleOpenInbox() { NSWorkspace.shared.open(INBOX_URL) }

    @objc func handleQuit() {
        stopAnimTimer()
        stopWatcher()
        if isWxRunning() || isProxyOn2023() {
            stopWxSync()
        }
        NSApp.terminate(nil)
    }

    func setStatus(_ msg: String) {
        stateLock.lock()
        lastStatus = msg
        stateLock.unlock()
    }

    // MARK: WeChat Capture Control

    func startWxSync() {
        stateLock.lock()
        if wxBusy { stateLock.unlock(); return }
        wxBusy = true
        stateLock.unlock()
        defer {
            stateLock.lock()
            wxBusy = false
            stateLock.unlock()
        }

        if isWxRunning() { return }
        guard FileManager.default.fileExists(atPath: WX_BIN) else {
            notify(title: "Siphon", subtitle: "Missing wx_video_download", body: WX_BIN)
            return
        }

        setStatus("Starting Capture…")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: WX_BIN)
        proc.currentDirectoryURL = URL(fileURLWithPath: WX_DIR)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ENV_PATH
        proc.environment = env

        FileManager.default.createFile(atPath: WX_LOG, contents: nil)
        if let fh = FileHandle(forWritingAtPath: WX_LOG) {
            fh.seekToEndOfFile()
            proc.standardOutput = fh
            proc.standardError = fh
        }

        var ok = false
        if (try? proc.run()) != nil {
            stateLock.lock()
            wxProc = proc
            stateLock.unlock()
            for _ in 0..<14 {
                if !proc.isRunning { break }
                if isTCPPortOpen(host: "127.0.0.1", port: 2022) && isProxyOn2023() {
                    ok = true
                    break
                }
                Thread.sleep(forTimeInterval: 0.25)
            }
        }

        if ok {
            setStatus("Idle")
            notify(title: "Siphon", subtitle: "Capture Active", body: "Open WeChat Channels & click Download.")
            return
        }

        if proc.isRunning {
            kill(proc.processIdentifier, SIGINT)
            Thread.sleep(forTimeInterval: 0.5)
            if proc.isRunning { proc.terminate() }
        }
        stateLock.lock()
        wxProc = nil
        stateLock.unlock()

        let cmd = "cd '\(WX_DIR)' && nohup '\(WX_BIN)' >> '\(WX_LOG)' 2>&1 < /dev/null &"
        let osa = "do shell script \"\(cmd)\" with administrator privileges"
        let (rc, _, err) = runShell("/usr/bin/osascript", ["-e", osa])
        if rc != 0 {
            setStatus("Idle")
            if !err.contains("User canceled") {
                notify(title: "Siphon", subtitle: "Could not start Capture", body: String(err.prefix(120)))
            }
            return
        }

        for _ in 0..<20 {
            if isTCPPortOpen(host: "127.0.0.1", port: 2022) { break }
            Thread.sleep(forTimeInterval: 0.25)
        }
        setStatus("Idle")
        notify(title: "Siphon", subtitle: "Capture Active", body: "Open WeChat Channels & click Download.")
    }

    func stopWxSync() {
        stateLock.lock()
        if wxBusy { stateLock.unlock(); return }
        wxBusy = true
        let ownedProc = wxProc
        wxProc = nil
        stateLock.unlock()
        defer {
            stateLock.lock()
            wxBusy = false
            stateLock.unlock()
        }

        setStatus("Stopping…")

        if let proc = ownedProc, proc.isRunning {
            kill(proc.processIdentifier, SIGINT)
            for _ in 0..<15 {
                if !proc.isRunning { break }
                Thread.sleep(forTimeInterval: 0.2)
            }
            if proc.isRunning { proc.terminate() }
        }

        if isWxRunning() {
            _ = runShell("/usr/bin/pkill", ["-INT", "-x", "wx_video_download"])
            Thread.sleep(forTimeInterval: 1.2)
        }

        if isWxRunning() {
            let cmd = "pkill -INT -x wx_video_download || true; sleep 1; pkill -9 -x wx_video_download || true; networksetup -setwebproxystate Wi-Fi off || true; networksetup -setsecurewebproxystate Wi-Fi off || true"
            _ = runShell("/usr/bin/osascript", ["-e", "do shell script \"\(cmd)\" with administrator privileges"])
        }

        if isProxyOn2023() {
            let (r1, _, _) = runShell("/usr/sbin/networksetup", ["-setwebproxystate", "Wi-Fi", "off"])
            let (r2, _, _) = runShell("/usr/sbin/networksetup", ["-setsecurewebproxystate", "Wi-Fi", "off"])
            if r1 != 0 || r2 != 0 {
                let cmd = "networksetup -setwebproxystate Wi-Fi off; networksetup -setsecurewebproxystate Wi-Fi off"
                _ = runShell("/usr/bin/osascript", ["-e", "do shell script \"\(cmd)\" with administrator privileges"])
            }
        }

        setStatus("Idle")
        notify(title: "Siphon", subtitle: "Capture Off", body: "System proxy restored.")
    }

    // MARK: Watcher & Transcription

    func startWatcher() {
        stateLock.lock()
        if watcherRunning { stateLock.unlock(); return }
        watcherRunning = true
        stateLock.unlock()
        seedSeenFiles()

        let t = DispatchSource.makeTimerSource(queue: workerQueue)
        t.schedule(deadline: .now() + 0.5, repeating: 1.0)
        t.setEventHandler { [weak self] in
            self?.scanInboxOnce()
        }
        watchTimer = t
        t.resume()
    }

    func stopWatcher() {
        watchTimer?.cancel()
        watchTimer = nil
        stateLock.lock()
        watcherRunning = false
        stateLock.unlock()
    }

    func scanInboxOnce() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: INBOX_URL, includingPropertiesForKeys: [.fileSizeKey]) else { return }
        for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            stateLock.lock()
            let active = watcherRunning
            stateLock.unlock()
            if !active { return }

            if f.lastPathComponent.hasPrefix(".") { continue }
            guard MEDIA_EXTS.contains(f.pathExtension.lowercased()) else { continue }
            let key = f.standardizedFileURL.path
            if seenFiles.contains(key) { continue }

            if waitUntilStable(f) {
                transcribeFile(f)
                seenFiles.insert(key)
            }
        }
    }

    func waitUntilStable(_ url: URL) -> Bool {
        var prevSize: Int64 = -1
        var stable = 0
        while stable < 3 {
            stateLock.lock()
            let active = watcherRunning
            stateLock.unlock()
            if !active { return false }
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = (attrs[.size] as? NSNumber)?.int64Value else {
                return false
            }
            if size > 0 && size == prevSize {
                stable += 1
            } else {
                stable = 0
                prevSize = size
            }
            Thread.sleep(forTimeInterval: 1.0)
        }
        return true
    }

    func transcribeFile(_ mediaURL: URL) {
        let modelRepo = currentModelRepo()
        let modelLabel = settings.model.uppercased()
        let withSrt = settings.srt
        let autoCopy = settings.auto_copy

        stateLock.lock()
        transcribingName = mediaURL.lastPathComponent
        targetProgress = 0.12
        stateLock.unlock()
        defer {
            stateLock.lock()
            transcribingName = nil
            targetProgress = 0.12
            stateLock.unlock()
        }

        let dur = probeDuration(mediaURL)
        let durHint = dur != nil ? "\(Int(dur!))s audio" : "audio"
        notify(title: "Siphon · Transcribing", subtitle: String(mediaURL.lastPathComponent.prefix(45)), body: "\(modelLabel) · \(durHint)")

        let stem = mediaURL.deletingPathExtension().lastPathComponent
        let autoCtx = stem.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")

        var args = [
            mediaURL.path,
            "--model", modelRepo,
            "--language", "Chinese",
            "--context", autoCtx,
            "-o", OUT_URL.path,
            "-f", withSrt ? "all" : "txt",
            "--verbose",
            "--no-progress"
        ]
        if withSrt { args.append("--timestamps") }

        let t0 = Date()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: ASR_BIN)
        proc.arguments = args
        proc.currentDirectoryURL = URL(fileURLWithPath: ROOT_PATH)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ENV_PATH
        env["PYTHONUNBUFFERED"] = "1"
        proc.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        var collectedLog = ""
        let logLock = NSLock()
        let chunkRegex = try? NSRegularExpression(pattern: #"Processing chunk\s+(\d+)\s*/\s*(\d+)"#)

        let handleData: (Data) -> Void = { [weak self] data in
            guard !data.isEmpty, let chunkStr = String(data: data, encoding: .utf8) else { return }
            logLock.lock()
            collectedLog += chunkStr
            logLock.unlock()
            guard let self = self, let regex = chunkRegex else { return }
            let ns = chunkStr as NSString
            let matches = regex.matches(in: chunkStr, range: NSRange(location: 0, length: ns.length))
            if let last = matches.last,
               let cur = Int(ns.substring(with: last.range(at: 1))),
               let tot = Int(ns.substring(with: last.range(at: 2))),
               tot > 0 {
                // Map chunk progress smoothly from 16% -> 94% (reserving last 6% for aligner/save)
                let frac = CGFloat(cur) / CGFloat(tot)
                let mapped = 0.16 + 0.78 * frac
                self.stateLock.lock()
                if mapped > self.targetProgress {
                    self.targetProgress = mapped
                }
                self.stateLock.unlock()
            }
        }

        outPipe.fileHandleForReading.readabilityHandler = { fh in handleData(fh.availableData) }
        errPipe.fileHandleForReading.readabilityHandler = { fh in handleData(fh.availableData) }

        var rc: Int32 = -1
        if (try? proc.run()) != nil {
            proc.waitUntilExit()
            rc = proc.terminationStatus
        }
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        handleData(outPipe.fileHandleForReading.readDataToEndOfFile())
        handleData(errPipe.fileHandleForReading.readDataToEndOfFile())

        let elapsed = Date().timeIntervalSince(t0)

        if rc != 0 {
            logLock.lock()
            let msg = collectedLog.trimmingCharacters(in: .whitespacesAndNewlines)
            logLock.unlock()
            notify(title: "Siphon · Error", subtitle: String(mediaURL.lastPathComponent.prefix(40)), body: String(msg.suffix(140)))
            return
        }

        // Brief satisfying fill to 100% before resetting
        stateLock.lock()
        targetProgress = 1.0
        stateLock.unlock()
        Thread.sleep(forTimeInterval: 0.35)

        let txtURL = OUT_URL.appendingPathComponent(stem + ".txt")
        if let text = try? String(contentsOf: txtURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) {
            if autoCopy && !text.isEmpty { copyToClipboard(text) }
            let rtf = (dur != nil && elapsed > 0) ? String(format: " · %.1fx", dur! / elapsed) : ""
            let copied = autoCopy ? " · Copied" : ""
            setStatus("Done · \(text.count) chars")
            notify(
                title: "Siphon · Ready",
                subtitle: String(mediaURL.lastPathComponent.prefix(45)),
                body: "\(text.count) chars in \(String(format: "%.1fs", elapsed))\(rtf)\(copied)"
            )
        }
    }
}

// MARK: - Main Entry

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
