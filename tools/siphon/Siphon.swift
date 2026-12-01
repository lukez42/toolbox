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
let WX_CONFIG = ROOT_URL.appendingPathComponent("tools/wx_channels_download/config.yaml").path
let WX_GLOBAL_JS = ROOT_URL.appendingPathComponent("tools/wx_channels_download/global.js").path
let WX_LOG = LOGS_URL.appendingPathComponent("wx_channels.log").path

let WX_API_PORT: UInt16 = 2022
let WX_PROXY_PORT: UInt16 = 2023
let FEED_HOOK_PORT: UInt16 = 2024

let ENV_PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
let MEDIA_EXTS: Set<String> = ["mp4", "m4a", "mov", "mkv", "webm", "mp3", "wav", "aac", "flv"]

let ACCENT_TEAL = NSColor(calibratedRed: 0.11, green: 0.78, blue: 0.76, alpha: 1.0)
let ACCENT_GOLD = NSColor(calibratedRed: 0.96, green: 0.74, blue: 0.30, alpha: 1.0)

func defaultDownloadDirPath() -> String {
    if let envDir = ProcessInfo.processInfo.environment["SIPHON_DOWNLOAD_DIR"], !envDir.isEmpty {
        return (envDir as NSString).expandingTildeInPath
    }
    return FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Downloads")
        .appendingPathComponent("Siphon")
        .path
}

func abbreviatePath(_ path: String) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    if path == home { return "~" }
    if path.hasPrefix(home + "/") {
        return "~" + path.dropFirst(home.count)
    }
    return path
}

func formatDuration(_ sec: Int) -> String {
    guard sec > 0 else { return "" }
    let m = sec / 60
    let s = sec % 60
    if m >= 60 {
        return String(format: "%d:%02d:%02d", m / 60, m % 60, s)
    }
    return String(format: "%d:%02d", m, s)
}

func formatBytes(_ bytes: Int64) -> String {
    guard bytes > 0 else { return "" }
    let mb = Double(bytes) / (1024.0 * 1024.0)
    if mb >= 1024.0 {
        return String(format: "%.1f GB", mb / 1024.0)
    }
    return String(format: "%.1f MB", mb)
}

struct AppSettings: Codable {
    var model: String = "1.7b"
    var srt: Bool = true
    var auto_copy: Bool = true
    var menu_anim_style: String = "wave" // "wave" or "dot"
    var download_dir: String = defaultDownloadDirPath()

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = (try? c.decode(String.self, forKey: .model)) ?? "1.7b"
        srt = (try? c.decode(Bool.self, forKey: .srt)) ?? true
        auto_copy = (try? c.decode(Bool.self, forKey: .auto_copy)) ?? true
        menu_anim_style = (try? c.decode(String.self, forKey: .menu_anim_style)) ?? "wave"
        let decodedDir = (try? c.decode(String.self, forKey: .download_dir)) ?? ""
        download_dir = decodedDir.isEmpty ? defaultDownloadDirPath() : (decodedDir as NSString).expandingTildeInPath
    }
}

// MARK: - Captured WeChat Channels Feed Model & Localhost Receiver

enum VideoDownloadState: Equatable {
    case idle
    case starting
    case downloading(progress: Int)
    case transcribing
    case saved(path: String)
    case transcribed(path: String)
    case failed(message: String)
}

struct CapturedVideo {
    let id: String
    let title: String
    let author: String
    let durationSec: Int
    let fileSize: Int64
    let width: Int
    let height: Int
    let capturedAt: Date
    let rawFeedJSON: Data
    var state: VideoDownloadState = .idle
    var taskId: Int? = nil

    var metaSummary: String {
        var parts: [String] = []
        if !author.isEmpty { parts.append(author) }
        let dur = formatDuration(durationSec)
        if !dur.isEmpty { parts.append(dur) }
        let sz = formatBytes(fileSize)
        if !sz.isEmpty { parts.append(sz) }
        let minDim = min(width, height)
        if minDim > 0 { parts.append("\(minDim)p") }
        return parts.isEmpty ? "WeChat Channels Video" : parts.joined(separator: " · ")
    }

    static func parse(from data: Data) -> CapturedVideo? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let feed: [String: Any]
        if let inner = obj["object"] as? [String: Any], inner["objectDesc"] != nil {
            feed = inner
        } else {
            feed = obj
        }

        let idVal: String
        if let s = feed["id"] as? String, !s.isEmpty {
            idVal = s
        } else if let n = feed["id"] as? NSNumber {
            idVal = n.stringValue
        } else if let s = feed["objectId"] as? String, !s.isEmpty {
            idVal = s
        } else {
            return nil
        }

        let descDict = feed["objectDesc"] as? [String: Any] ?? [:]
        let mediaArr = descDict["media"] as? [[String: Any]] ?? []
        let firstMedia = mediaArr.first ?? [:]

        // Extract human-readable title
        var rawTitle = (descDict["description"] as? String)
            ?? (feed["description"] as? String)
            ?? ((descDict["flowCardDesc"] as? [String: Any])?["description"] as? String)
            ?? ((descDict["finderNewlifeDesc"] as? [String: Any])?["richTextTitle"] as? String)
            ?? ""
        rawTitle = rawTitle
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let contact = feed["contact"] as? [String: Any]
            ?? feed["anchorContact"] as? [String: Any]
            ?? [:]
        let author = ((contact["nickname"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rawTitle.isEmpty {
            rawTitle = author.isEmpty ? "WeChat Video \(idVal.suffix(6))" : "\(author) · Video"
        }

        func intVal(_ any: Any?) -> Int {
            if let i = any as? Int { return i }
            if let n = any as? NSNumber { return n.intValue }
            if let s = any as? String, let i = Int(s) { return i }
            return 0
        }
        func int64Val(_ any: Any?) -> Int64 {
            if let i = any as? Int64 { return i }
            if let n = any as? NSNumber { return n.int64Value }
            if let s = any as? String, let i = Int64(s) { return i }
            return 0
        }

        let dur = intVal(firstMedia["videoPlayLen"])
        let fsize = int64Val(firstMedia["fileSize"])
        let w = intVal(firstMedia["width"])
        let h = intVal(firstMedia["height"])

        let normalizedData = (try? JSONSerialization.data(withJSONObject: feed)) ?? data

        return CapturedVideo(
            id: idVal,
            title: rawTitle,
            author: author,
            durationSec: dur,
            fileSize: fsize,
            width: w,
            height: h,
            capturedAt: Date(),
            rawFeedJSON: normalizedData
        )
    }
}

/// Minimal localhost-only (127.0.0.1) HTTP server that receives passive feed events
/// from wx_channels_download's global.js hook. Never listens on external interfaces.
class FeedCaptureServer {
    private let port: UInt16
    private let queue = DispatchQueue(label: "local.toolbox.siphon.feedserver", qos: .utility)
    private var serverFD: Int32 = -1
    private var running = false
    var onFeedReceived: ((CapturedVideo) -> Void)?

    init(port: UInt16 = FEED_HOOK_PORT) {
        self.port = port
    }

    func start() {
        queue.async { [weak self] in
            self?.runLoop()
        }
    }

    func stop() {
        running = false
        if serverFD >= 0 {
            close(serverFD)
            serverFD = -1
        }
    }

    private func runLoop() {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(fd, 16) == 0 else {
            close(fd)
            return
        }

        serverFD = fd
        running = true

        while running {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    accept(fd, $0, &clientLen)
                }
            }
            if clientFD < 0 {
                if !running { break }
                continue
            }
            DispatchQueue.global(qos: .utility).async { [weak self] in
                self?.handleClient(clientFD)
            }
        }
    }

    private func handleClient(_ fd: Int32) {
        defer { close(fd) }
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 16384)
        var headerEndIndex: Int? = nil
        var contentLength: Int = 0
        let maxBytes = 2 * 1024 * 1024 // 2 MB guard
        let sep = Data([13, 10, 13, 10]) // \r\n\r\n

        while buffer.count < maxBytes {
            let n = recv(fd, &chunk, chunk.count, 0)
            if n <= 0 { break }
            buffer.append(chunk, count: n)

            if headerEndIndex == nil, let range = buffer.range(of: sep) {
                headerEndIndex = range.upperBound
                if let headerStr = String(data: buffer.subdata(in: 0..<range.lowerBound), encoding: .utf8) {
                    for line in headerStr.components(separatedBy: "\r\n") {
                        let lower = line.lowercased()
                        if lower.hasPrefix("content-length:") {
                            let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                            contentLength = Int(val) ?? 0
                        }
                    }
                }
            }
            if let hEnd = headerEndIndex, buffer.count >= hEnd + contentLength {
                break
            }
        }

        guard let hEnd = headerEndIndex,
              let headerStr = String(data: buffer.subdata(in: 0..<hEnd), encoding: .utf8) else {
            return
        }
        let firstLine = headerStr.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.components(separatedBy: " ")
        let method = parts.count > 0 ? parts[0].uppercased() : ""
        let path = parts.count > 1 ? parts[1] : ""

        let corsHeaders =
            "Access-Control-Allow-Origin: *\r\n" +
            "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n" +
            "Access-Control-Allow-Headers: Content-Type, Authorization, X-Requested-With\r\n" +
            "Access-Control-Allow-Private-Network: true\r\n"

        if method == "OPTIONS" {
            let resp = "HTTP/1.1 204 No Content\r\n\(corsHeaders)Content-Length: 0\r\nConnection: close\r\n\r\n"
            sendAll(fd, Data(resp.utf8))
            return
        }

        if method == "POST" && path.hasPrefix("/api/feed") {
            let bodyEnd = min(buffer.count, hEnd + contentLength)
            let bodyData = bodyEnd > hEnd ? buffer.subdata(in: hEnd..<bodyEnd) : Data()
            if let video = CapturedVideo.parse(from: bodyData) {
                onFeedReceived?(video)
            }
            let jsonBody = #"{"code":0,"msg":"ok","data":{"ok":true}}"#
            let bodyBytes = Data(jsonBody.utf8)
            let resp = "HTTP/1.1 200 OK\r\n\(corsHeaders)Content-Type: application/json\r\nContent-Length: \(bodyBytes.count)\r\nConnection: close\r\n\r\n"
            sendAll(fd, Data(resp.utf8))
            sendAll(fd, bodyBytes)
            return
        }

        let jsonBody = #"{"code":0,"msg":"ok","data":{"app":"Siphon"}}"#
        let bodyBytes = Data(jsonBody.utf8)
        let resp = "HTTP/1.1 200 OK\r\n\(corsHeaders)Content-Type: application/json\r\nContent-Length: \(bodyBytes.count)\r\nConnection: close\r\n\r\n"
        sendAll(fd, Data(resp.utf8))
        sendAll(fd, bodyBytes)
    }

    private func sendAll(_ fd: Int32, _ data: Data) {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < data.count {
                let n = send(fd, base.advanced(by: sent), data.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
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

class CompactPillButton: NSControl {
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var isHovered = false
    private var isPressed = false
    private var trackingArea: NSTrackingArea?

    var accentColor: NSColor?
    var onClick: (() -> Void)?

    init(frame: NSRect, symbol: String?, title: String, tooltip: String, accent: NSColor? = nil) {
        self.accentColor = accent
        super.init(frame: frame)
        self.toolTip = tooltip
        wantsLayer = true
        layer?.cornerRadius = 7

        var textX: CGFloat = 7
        if let sym = symbol {
            iconView.frame = NSRect(x: 6, y: (frame.height - 12) / 2, width: 12, height: 12)
            iconView.image = sfImage(sym, pointSize: 10.5, weight: .semibold)
            iconView.imageScaling = .scaleProportionallyDown
            iconView.contentTintColor = accent ?? .secondaryLabelColor
            addSubview(iconView)
            textX = 20
        }

        label.stringValue = title
        label.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        label.alignment = symbol == nil ? .center : .left
        label.textColor = accent != nil ? .labelColor : .secondaryLabelColor
        label.frame = NSRect(x: symbol == nil ? 4 : textX, y: (frame.height - 14) / 2, width: frame.width - (symbol == nil ? 8 : textX + 4), height: 14)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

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
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        if let accent = accentColor {
            accent.withAlphaComponent(isPressed ? 0.30 : (isHovered ? 0.24 : 0.16)).setFill()
            path.fill()
            accent.withAlphaComponent(0.38).setStroke()
        } else {
            NSColor.labelColor.withAlphaComponent(isPressed ? 0.16 : (isHovered ? 0.12 : 0.07)).setFill()
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.10).setStroke()
        }
        path.lineWidth = 1.0
        path.stroke()
    }
}

class FolderRowView: NSView {
    private let iconView = NSImageView()
    private let captionLbl = NSTextField(labelWithString: "Save To")
    private let pathBtn = NSButton(title: "", target: nil, action: nil)
    private let changeBtn: CompactPillButton

    var onOpenFolder: (() -> Void)?
    var onChangeFolder: (() -> Void)?

    override init(frame: NSRect) {
        changeBtn = CompactPillButton(
            frame: NSRect(x: frame.width - 74, y: (frame.height - 24) / 2, width: 64, height: 24),
            symbol: nil,
            title: "Change…",
            tooltip: "Choose default download location",
            accent: nil
        )
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 11

        iconView.frame = NSRect(x: 10, y: (frame.height - 16) / 2, width: 16, height: 16)
        iconView.image = sfImage("folder", pointSize: 13, weight: .medium)
        iconView.contentTintColor = ACCENT_TEAL
        addSubview(iconView)

        captionLbl.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        captionLbl.textColor = .tertiaryLabelColor
        captionLbl.frame = NSRect(x: 32, y: frame.height - 16, width: frame.width - 112, height: 12)
        addSubview(captionLbl)

        pathBtn.isBordered = false
        pathBtn.alignment = .left
        pathBtn.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        pathBtn.contentTintColor = .labelColor
        pathBtn.lineBreakMode = .byTruncatingMiddle
        pathBtn.frame = NSRect(x: 32, y: 6, width: frame.width - 114, height: 16)
        pathBtn.target = self
        pathBtn.action = #selector(handleOpenTap)
        addSubview(pathBtn)

        changeBtn.onClick = { [weak self] in self?.onChangeFolder?() }
        addSubview(changeBtn)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setPath(_ fullPath: String) {
        pathBtn.title = abbreviatePath(fullPath)
        pathBtn.toolTip = "Open \(fullPath) in Finder"
    }

    @objc private func handleOpenTap() { onOpenFolder?() }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 11, yRadius: 11)
        NSColor.labelColor.withAlphaComponent(0.055).setFill()
        path.fill()
        NSColor.labelColor.withAlphaComponent(0.08).setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}

class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

class CapturedVideoCardView: NSView {
    private var progressFraction: CGFloat? = nil

    init(
        frame: NSRect,
        video: CapturedVideo,
        onSave: @escaping () -> Void,
        onTranscribe: @escaping () -> Void,
        onReveal: @escaping (String) -> Void,
        onTranscribeLocal: @escaping (String) -> Void
    ) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 11

        let titleLbl = NSTextField(labelWithString: video.title)
        titleLbl.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        titleLbl.textColor = .labelColor
        titleLbl.lineBreakMode = .byTruncatingTail
        titleLbl.toolTip = video.title
        titleLbl.frame = NSRect(x: 11, y: frame.height - 24, width: frame.width - 22, height: 16)
        addSubview(titleLbl)

        let metaLbl = NSTextField(labelWithString: video.metaSummary)
        metaLbl.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        metaLbl.textColor = .secondaryLabelColor
        metaLbl.lineBreakMode = .byTruncatingTail
        metaLbl.frame = NSRect(x: 11, y: frame.height - 40, width: frame.width - 22, height: 14)
        addSubview(metaLbl)

        let btnY: CGFloat = 7
        let btnH: CGFloat = 22

        switch video.state {
        case .idle, .failed:
            if case .failed(let msg) = video.state {
                metaLbl.stringValue = "Failed · \(msg)"
                metaLbl.textColor = .systemRed
            }
            let saveBtn = CompactPillButton(
                frame: NSRect(x: 11, y: btnY, width: 72, height: btnH),
                symbol: "arrow.down.circle",
                title: "Save",
                tooltip: "Download video only to your Downloads folder",
                accent: ACCENT_TEAL
            )
            saveBtn.onClick = onSave
            addSubview(saveBtn)

            let asrBtn = CompactPillButton(
                frame: NSRect(x: 89, y: btnY, width: 106, height: btnH),
                symbol: "waveform",
                title: "Transcribe",
                tooltip: "Download video & transcribe with local MLX",
                accent: ACCENT_GOLD
            )
            asrBtn.onClick = onTranscribe
            addSubview(asrBtn)

        case .starting:
            let lbl = NSTextField(labelWithString: "Starting download…")
            lbl.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
            lbl.textColor = ACCENT_TEAL
            lbl.frame = NSRect(x: 11, y: btnY + 3, width: frame.width - 22, height: 14)
            addSubview(lbl)
            progressFraction = 0.08

        case .downloading(let pct):
            let clamped = max(0, min(100, pct))
            let lbl = NSTextField(labelWithString: "Downloading · \(clamped)%")
            lbl.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            lbl.textColor = ACCENT_TEAL
            lbl.frame = NSRect(x: 11, y: btnY + 3, width: frame.width - 22, height: 14)
            addSubview(lbl)
            progressFraction = max(0.06, CGFloat(clamped) / 100.0)

        case .transcribing:
            let lbl = NSTextField(labelWithString: "Transcribing locally with MLX…")
            lbl.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            lbl.textColor = ACCENT_GOLD
            lbl.frame = NSRect(x: 11, y: btnY + 3, width: frame.width - 22, height: 14)
            addSubview(lbl)

        case .saved(let path):
            let revealBtn = CompactPillButton(
                frame: NSRect(x: 11, y: btnY, width: 78, height: btnH),
                symbol: "checkmark.circle.fill",
                title: "Saved",
                tooltip: "Reveal saved video in Finder",
                accent: ACCENT_TEAL
            )
            revealBtn.onClick = { onReveal(path) }
            addSubview(revealBtn)

            let asrBtn = CompactPillButton(
                frame: NSRect(x: 95, y: btnY, width: 98, height: btnH),
                symbol: "waveform",
                title: "Transcribe",
                tooltip: "Transcribe this saved video now",
                accent: ACCENT_GOLD
            )
            asrBtn.onClick = { onTranscribeLocal(path) }
            addSubview(asrBtn)

        case .transcribed(let path):
            let revealBtn = CompactPillButton(
                frame: NSRect(x: 11, y: btnY, width: 120, height: btnH),
                symbol: "checkmark.seal.fill",
                title: "Saved & Ready",
                tooltip: "Reveal video in Finder",
                accent: ACCENT_TEAL
            )
            revealBtn.onClick = { onReveal(path) }
            addSubview(revealBtn)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 11, yRadius: 11)
        NSColor.labelColor.withAlphaComponent(0.055).setFill()
        path.fill()
        NSColor.labelColor.withAlphaComponent(0.09).setStroke()
        path.lineWidth = 1.0
        path.stroke()

        if let frac = progressFraction {
            let barW = (bounds.width - 22) * min(1.0, max(0.04, frac))
            let barRect = NSRect(x: 11, y: 2.5, width: barW, height: 2.5)
            ACCENT_TEAL.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: barRect, xRadius: 1.25, yRadius: 1.25).fill()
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
    var mFeed: NSMenuItem!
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
    var tabSeg: NSSegmentedControl!
    var controlView: NSView!
    var feedView: NSView!
    var captureTile: GlassTileButton!
    var autoTile: GlassTileButton!
    var modelSeg: NSSegmentedControl!
    var srtPill: IconPillToggle!
    var copyPill: IconPillToggle!
    var animPill: IconPillToggle!
    var folderRow: FolderRowView!

    // Captured Feed UI
    var feedHeaderLbl: NSTextField!
    var feedScroll: NSScrollView!
    var feedDocView: FlippedDocumentView!
    var feedEmptyLbl: NSTextField!
    var capturedVideos: [CapturedVideo] = []
    var activeDownloadOnlyCount: Int = 0
    var skipAutoTranscribePaths: Set<String> = []
    let feedServer = FeedCaptureServer(port: FEED_HOOK_PORT)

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
    let downloadQueue = DispatchQueue(label: "local.toolbox.siphon.download", qos: .userInitiated)

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        let fm = FileManager.default
        try? fm.createDirectory(at: INBOX_URL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: OUT_URL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: LOGS_URL, withIntermediateDirectories: true)

        loadSettings()
        try? fm.createDirectory(at: downloadDirURL(), withIntermediateDirectories: true)
        saveSettings() // Persist default download_dir on first launch
        syncWxConfigAndHook()
        seedSeenFiles()

        feedServer.onFeedReceived = { [weak self] video in
            DispatchQueue.main.async {
                self?.ingestCapturedVideo(video)
            }
        }
        feedServer.start()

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
        feedServer.stop()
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

    // MARK: Settings & wx_channels_download Sync

    func downloadDirURL() -> URL {
        let raw = settings.download_dir.isEmpty ? defaultDownloadDirPath() : settings.download_dir
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
    }

    func loadSettings() {
        if let data = try? Data(contentsOf: SETTINGS_URL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        }
        if settings.download_dir.isEmpty {
            settings.download_dir = defaultDownloadDirPath()
        }
    }

    func saveSettings() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(settings) {
            try? data.write(to: SETTINGS_URL)
        }
    }

    /// Keeps ~/Siphon/tools/wx_channels_download/global.js and config.yaml synced
    /// with the app's passive feed hook and user-chosen download folder.
    func syncWxConfigAndHook() {
        let fm = FileManager.default
        let wxDirURL = URL(fileURLWithPath: WX_DIR)
        guard fm.fileExists(atPath: wxDirURL.path) else { return }

        // 0. Auto-heal stale root-owned WeChat LiteApp version lockfile if unreadable
        let liteAppMarker = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.tencent.xinWeChat/Data/Documents/app_data/radium/web/profiles/.wxchannels-liteapp-sdk-version")
            .path
        if fm.fileExists(atPath: liteAppMarker) && !fm.isWritableFile(atPath: liteAppMarker) {
            try? fm.removeItem(atPath: liteAppMarker)
        }

        // 1. Install/update passive feed hook script (global.js)
        if let bundledHook = Bundle.main.url(forResource: "siphon_feed_hook", withExtension: "js"),
           let hookData = try? Data(contentsOf: bundledHook) {
            try? hookData.write(to: URL(fileURLWithPath: WX_GLOBAL_JS))
        }

        // 2. Sync download.dir & inject.globalScript in config.yaml
        let dlPath = downloadDirURL().path
        try? fm.createDirectory(atPath: dlPath, withIntermediateDirectories: true)

        guard var yaml = try? String(contentsOfFile: WX_CONFIG, encoding: .utf8) else { return }
        let escapedDir = dlPath.replacingOccurrences(of: "\"", with: "\\\"")

        // Update download.dir line inside download: block
        var lines = yaml.components(separatedBy: "\n")
        var inDownloadBlock = false
        var updatedDir = false
        var hasDefaultAction = false
        for i in 0..<lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if !lines[i].hasPrefix(" ") && !lines[i].hasPrefix("\t") && !trimmed.isEmpty && !trimmed.hasPrefix("#") {
                inDownloadBlock = (trimmed == "download:")
            } else if inDownloadBlock {
                if trimmed.hasPrefix("dir:") {
                    lines[i] = "  dir: \"\(escapedDir)\""
                    updatedDir = true
                } else if trimmed.hasPrefix("defaultActionWhenExisting:") {
                    hasDefaultAction = true
                }
            }
        }
        if updatedDir && !hasDefaultAction {
            if let idx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("dir:") }) {
                lines.insert("  defaultActionWhenExisting: \"duplicate\"", at: idx + 1)
            }
        }
        yaml = lines.joined(separator: "\n")

        if !yaml.contains("globalScript:") {
            if !yaml.hasSuffix("\n") { yaml += "\n" }
            yaml += "\ninject:\n  globalScript: \"global.js\"\n"
        }

        try? yaml.write(toFile: WX_CONFIG, atomically: true, encoding: .utf8)
    }

    func currentModelRepo() -> String {
        settings.model == "0.6b" ? "Qwen/Qwen3-ASR-0.6B" : "Qwen/Qwen3-ASR-1.7B"
    }

    func seedSeenFiles() {
        let folders = [INBOX_URL, downloadDirURL()]
        for folder in folders {
            guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { continue }
            for f in files {
                guard MEDIA_EXTS.contains(f.pathExtension.lowercased()) else { continue }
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
        mFeed = makeMenuItem("Captured Feed (0)", #selector(handleShowFeedTab))
        mStatus = makeMenuItem("Idle", nil)
        mStatus.isEnabled = false

        mMaster = makeMenuItem("Turn ON", #selector(handleMasterToggle))
        mWx = makeMenuItem("Capture (WeChat Proxy)", #selector(handleWxToggle))
        mWatch = makeMenuItem("Auto-Transcribe Downloads", #selector(handleWatchToggle))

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
        menu.addItem(mFeed)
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
        menu.addItem(makeMenuItem("Downloads Folder", #selector(handleOpenDownloads)))
        menu.addItem(makeMenuItem("Change Download Folder…", #selector(handleChooseDownloadDir)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeMenuItem("Quit Siphon", #selector(handleQuit)))

        statusItem.menu = menu
    }

    func makeMenuItem(_ title: String, _ action: Selector?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: Classic Translucent Mac Window (Control Center + Captured Feed)

    func buildWindow() {
        let w: CGFloat = 352
        let h: CGFloat = 418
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
        nameLbl.frame = NSRect(x: 68, y: headerY + 19, width: 170, height: 20)
        vib.addSubview(nameLbl)

        statusLbl = NSTextField(labelWithString: "Idle")
        statusLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        statusLbl.textColor = .secondaryLabelColor
        statusLbl.lineBreakMode = .byTruncatingMiddle
        statusLbl.frame = NSRect(x: 68, y: headerY + 3, width: 186, height: 16)
        vib.addSubview(statusLbl)

        powerPill = PowerPillButton(frame: NSRect(x: w - 82, y: headerY + 7, width: 64, height: 28))
        powerPill.onClick = { [weak self] in self?.handleMasterToggle() }
        vib.addSubview(powerPill)

        // 2. Native Tab Switcher (Control | Feed)
        let tabY = h - 114
        tabSeg = NSSegmentedControl(labels: ["Control", "Feed"], trackingMode: .selectOne, target: self, action: #selector(handleTabChange(_:)))
        tabSeg.frame = NSRect(x: 18, y: tabY, width: w - 36, height: 26)
        tabSeg.setWidth((w - 40) / 2, forSegment: 0)
        tabSeg.setWidth((w - 40) / 2, forSegment: 1)
        tabSeg.selectedSegment = 0
        vib.addSubview(tabSeg)

        // Content container shared between Control tab and Feed tab
        let contentY: CGFloat = 72
        let contentH: CGFloat = tabY - contentY - 10
        let contentFrame = NSRect(x: 0, y: contentY, width: w, height: contentH)

        // --- TAB 0: CONTROL VIEW ---
        controlView = NSView(frame: contentFrame)
        vib.addSubview(controlView)

        let tileY = contentH - 72
        let tileW: CGFloat = (w - 36 - 10) / 2
        captureTile = GlassTileButton(
            frame: NSRect(x: 18, y: tileY, width: tileW, height: 70),
            symbol: "antenna.radiowaves.left.and.right",
            title: "Capture",
            subtitle: "WeChat Off",
            accent: ACCENT_TEAL
        )
        captureTile.toolTip = "WeChat Channels local proxy capture (in-WeChat button + Siphon Feed)"
        captureTile.onClick = { [weak self] in self?.handleWxToggle() }
        controlView.addSubview(captureTile)

        autoTile = GlassTileButton(
            frame: NSRect(x: 18 + tileW + 10, y: tileY, width: tileW, height: 70),
            symbol: "sparkles",
            title: "Auto",
            subtitle: "Watch Off",
            accent: ACCENT_GOLD
        )
        autoTile.toolTip = "Automatically transcribe new videos saved from WeChat"
        autoTile.onClick = { [weak self] in self?.handleWatchToggle() }
        controlView.addSubview(autoTile)

        // Model Selector Row
        let modelY = tileY - 40
        let cpuIcon = NSImageView(frame: NSRect(x: 20, y: modelY + 5, width: 16, height: 16))
        cpuIcon.image = sfImage("cpu", pointSize: 13, weight: .medium)
        cpuIcon.contentTintColor = .secondaryLabelColor
        cpuIcon.toolTip = "Local Apple Silicon MLX Model"
        controlView.addSubview(cpuIcon)

        modelSeg = NSSegmentedControl(labels: ["1.7B Pro", "0.6B Fast"], trackingMode: .selectOne, target: self, action: #selector(handleModelChange(_:)))
        modelSeg.frame = NSRect(x: 44, y: modelY, width: w - 62, height: 26)
        modelSeg.setWidth((w - 66) / 2, forSegment: 0)
        modelSeg.setWidth((w - 66) / 2, forSegment: 1)
        modelSeg.toolTip = "1.7B Pro: Best accuracy (~12x) · 0.6B Fast: Ultra fast (~25x)"
        controlView.addSubview(modelSeg)

        // Three Compact Icon-Pill Toggles (SRT · Copy · Menu Anim)
        let pillY = modelY - 40
        let gap: CGFloat = 8
        let pillW: CGFloat = (w - 36 - gap * 2) / 3.0

        srtPill = IconPillToggle(
            frame: NSRect(x: 18, y: pillY, width: pillW, height: 28),
            symbol: "captions.bubble",
            text: "SRT",
            tooltip: "Generate timestamped SRT / VTT subtitles",
            accent: ACCENT_TEAL
        )
        srtPill.onClick = { [weak self] in self?.handleMenuSrtToggle() }
        controlView.addSubview(srtPill)

        copyPill = IconPillToggle(
            frame: NSRect(x: 18 + pillW + gap, y: pillY, width: pillW, height: 28),
            symbol: "doc.on.clipboard",
            text: "Copy",
            tooltip: "Auto-copy finished transcript to clipboard",
            accent: ACCENT_TEAL
        )
        copyPill.onClick = { [weak self] in self?.handleMenuCopyToggle() }
        controlView.addSubview(copyPill)

        animPill = IconPillToggle(
            frame: NSRect(x: 18 + (pillW + gap) * 2, y: pillY, width: pillW, height: 28),
            symbol: "waveform",
            text: "Wave",
            tooltip: "Click to toggle & preview menu bar animation (Wave / Dot)",
            accent: ACCENT_GOLD
        )
        animPill.isOn = true
        animPill.onClick = { [weak self] in self?.toggleAndPreviewAnim() }
        controlView.addSubview(animPill)

        // Default Download Location Row (with Change… picker)
        let folderY = pillY - 54
        folderRow = FolderRowView(frame: NSRect(x: 18, y: folderY, width: w - 36, height: 42))
        folderRow.setPath(settings.download_dir)
        folderRow.onOpenFolder = { [weak self] in self?.handleOpenDownloads() }
        folderRow.onChangeFolder = { [weak self] in self?.handleChooseDownloadDir() }
        controlView.addSubview(folderRow)

        // --- TAB 1: CAPTURED FEED VIEW ---
        feedView = NSView(frame: contentFrame)
        feedView.isHidden = true
        vib.addSubview(feedView)

        feedHeaderLbl = NSTextField(labelWithString: "Videos opened in WeChat appear here")
        feedHeaderLbl.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        feedHeaderLbl.textColor = .secondaryLabelColor
        feedHeaderLbl.frame = NSRect(x: 18, y: contentH - 22, width: w - 92, height: 16)
        feedView.addSubview(feedHeaderLbl)

        let clearBtn = CompactPillButton(
            frame: NSRect(x: w - 66, y: contentH - 25, width: 48, height: 22),
            symbol: nil,
            title: "Clear",
            tooltip: "Clear captured video list",
            accent: nil
        )
        clearBtn.onClick = { [weak self] in self?.handleClearFeed() }
        feedView.addSubview(clearBtn)

        let scrollFrame = NSRect(x: 18, y: 2, width: w - 36, height: contentH - 34)
        feedScroll = NSScrollView(frame: scrollFrame)
        feedScroll.drawsBackground = false
        feedScroll.hasVerticalScroller = true
        feedScroll.autohidesScrollers = true
        feedScroll.borderType = .noBorder
        feedDocView = FlippedDocumentView(frame: NSRect(x: 0, y: 0, width: scrollFrame.width, height: scrollFrame.height))
        feedScroll.documentView = feedDocView
        feedView.addSubview(feedScroll)

        feedEmptyLbl = NSTextField(wrappingLabelWithString: "Turn Capture ON and open any video in WeChat Channels.\n\nYou can download directly inside WeChat OR right here in Siphon — zero ban risk.")
        feedEmptyLbl.alignment = .center
        feedEmptyLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        feedEmptyLbl.textColor = .secondaryLabelColor
        feedEmptyLbl.frame = NSRect(x: 24, y: scrollFrame.height / 2 - 42, width: scrollFrame.width - 48, height: 84)
        feedView.addSubview(feedEmptyLbl)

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
            ("doc.text", "Output", "Open Transcripts folder", false, { [weak self] in self?.handleOpenTranscripts() }),
            ("arrow.down.circle", "Downloads", "Open default Downloads folder", false, { [weak self] in self?.handleOpenDownloads() }),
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
        autoTile.setSubtitle(watchOn ? "Watching" : "Watch Off")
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

        folderRow.setPath(settings.download_dir)

        let feedCount = capturedVideos.count
        tabSeg.setLabel(feedCount > 0 ? "Feed (\(feedCount))" : "Feed", forSegment: 1)
        mFeed.title = "Captured Feed (\(feedCount))"
        feedHeaderLbl.stringValue = wxOn
            ? (feedCount > 0 ? "\(feedCount) video\(feedCount == 1 ? "" : "s") captured from WeChat" : "Listening for WeChat Channels videos…")
            : (feedCount > 0 ? "\(feedCount) captured · Turn Capture ON to download" : "Turn Capture ON to capture WeChat videos")
    }

    // MARK: Actions & Captured Feed

    @objc func handleShowPanel() { showWindow() }

    @objc func handleShowFeedTab() {
        tabSeg.selectedSegment = 1
        updateVisibleTab()
        showWindow()
    }

    @objc func handleTabChange(_ sender: NSSegmentedControl) {
        updateVisibleTab()
    }

    func updateVisibleTab() {
        let showFeed = (tabSeg.selectedSegment == 1)
        controlView.isHidden = showFeed
        feedView.isHidden = !showFeed
        if showFeed {
            rebuildFeedList()
        }
    }

    @objc func handleClearFeed() {
        capturedVideos.removeAll()
        rebuildFeedList()
        refreshUI()
    }

    func ingestCapturedVideo(_ video: CapturedVideo) {
        if let idx = capturedVideos.firstIndex(where: { $0.id == video.id }) {
            // Preserve existing download state if already downloading/saved
            var updated = video
            updated.state = capturedVideos[idx].state
            updated.taskId = capturedVideos[idx].taskId
            capturedVideos.remove(at: idx)
            capturedVideos.insert(updated, at: 0)
        } else {
            capturedVideos.insert(video, at: 0)
            if capturedVideos.count > 60 {
                capturedVideos = Array(capturedVideos.prefix(60))
            }
        }
        rebuildFeedList()
        refreshUI()
    }

    func updateVideoState(id: String, state: VideoDownloadState, taskId: Int? = nil) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if let idx = self.capturedVideos.firstIndex(where: { $0.id == id }) {
                self.capturedVideos[idx].state = state
                if let tid = taskId { self.capturedVideos[idx].taskId = tid }
                self.rebuildFeedList()
            }
        }
    }

    func rebuildFeedList() {
        guard feedDocView != nil else { return }
        feedDocView.subviews.forEach { $0.removeFromSuperview() }
        feedEmptyLbl.isHidden = !capturedVideos.isEmpty

        let cardW = feedScroll.frame.width - 2
        let cardH: CGFloat = 72
        let spacing: CGFloat = 8
        var y: CGFloat = 2

        for video in capturedVideos {
            let vid = video.id
            let card = CapturedVideoCardView(
                frame: NSRect(x: 0, y: y, width: cardW, height: cardH),
                video: video,
                onSave: { [weak self] in self?.startInAppDownload(videoId: vid, andTranscribe: false) },
                onTranscribe: { [weak self] in self?.startInAppDownload(videoId: vid, andTranscribe: true) },
                onReveal: { path in
                    let url = URL(fileURLWithPath: path)
                    if FileManager.default.fileExists(atPath: url.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } else {
                        NSWorkspace.shared.open(url.deletingLastPathComponent())
                    }
                },
                onTranscribeLocal: { [weak self] path in
                    guard let self = self else { return }
                    let url = URL(fileURLWithPath: path)
                    guard FileManager.default.fileExists(atPath: url.path) else {
                        notify(title: "Siphon", subtitle: "File not found", body: url.lastPathComponent)
                        return
                    }
                    self.updateVideoState(id: vid, state: .transcribing)
                    self.workerQueue.async { [weak self] in
                        self?.transcribeFile(url)
                        self?.updateVideoState(id: vid, state: .transcribed(path: url.path))
                    }
                }
            )
            feedDocView.addSubview(card)
            y += cardH + spacing
        }

        let totalH = max(feedScroll.frame.height, y + 4)
        feedDocView.frame = NSRect(x: 0, y: 0, width: cardW, height: totalH)
    }

    func startInAppDownload(videoId: String, andTranscribe: Bool) {
        guard let video = capturedVideos.first(where: { $0.id == videoId }) else { return }
        guard isTCPPortOpen(host: "127.0.0.1", port: WX_API_PORT) else {
            notify(title: "Siphon", subtitle: "Capture is OFF", body: "Turn Capture ON first to download WeChat videos.")
            return
        }

        let dlDir = downloadDirURL().path
        try? FileManager.default.createDirectory(atPath: dlDir, withIntermediateDirectories: true)

        updateVideoState(id: videoId, state: .starting)

        if !andTranscribe {
            stateLock.lock()
            activeDownloadOnlyCount += 1
            stateLock.unlock()
        }

        downloadQueue.async { [weak self] in
            guard let self = self else { return }
            guard let feedObj = try? JSONSerialization.jsonObject(with: video.rawFeedJSON) else {
                self.finishDownloadOnlySlotIfNeeded(andTranscribe: andTranscribe)
                self.updateVideoState(id: videoId, state: .failed(message: "Invalid feed payload"))
                return
            }

            let payload: [String: Any] = [
                "objects": [
                    [
                        "platform": "wxchannels",
                        "content": feedObj,
                        "download_dir": dlDir,
                        "auto_start": true,
                        "config": [
                            "download_cover": false,
                            "existing_action": "duplicate"
                        ]
                    ]
                ]
            ]

            guard let reqBody = try? JSONSerialization.data(withJSONObject: payload),
                  let url = URL(string: "http://127.0.0.1:\(WX_API_PORT)/api/v1/download_task/create") else {
                self.finishDownloadOnlySlotIfNeeded(andTranscribe: andTranscribe)
                self.updateVideoState(id: videoId, state: .failed(message: "Bad request"))
                return
            }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = reqBody
            req.timeoutInterval = 15

            let sem = DispatchSemaphore(value: 0)
            var respData: Data?
            var respErr: Error?
            URLSession.shared.dataTask(with: req) { d, _, e in
                respData = d
                respErr = e
                sem.signal()
            }.resume()
            sem.wait()

            if let err = respErr {
                self.finishDownloadOnlySlotIfNeeded(andTranscribe: andTranscribe)
                self.updateVideoState(id: videoId, state: .failed(message: err.localizedDescription))
                return
            }

            guard let data = respData,
                  let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let code = (root["code"] as? NSNumber)?.intValue, code == 0,
                  let dataDict = root["data"] as? [String: Any] else {
                let errMsg = ((try? JSONSerialization.jsonObject(with: respData ?? Data())) as? [String: Any])?["msg"] as? String ?? "API rejected task"
                self.finishDownloadOnlySlotIfNeeded(andTranscribe: andTranscribe)
                self.updateVideoState(id: videoId, state: .failed(message: errMsg))
                return
            }

            var taskId: Int? = nil
            var initialFilePath: String? = nil

            if let tasks = dataDict["tasks"] as? [[String: Any]], let first = tasks.first {
                let itemCode = (first["code"] as? NSNumber)?.intValue ?? 0
                if itemCode != 0 {
                    let msg = (first["msg"] as? String) ?? "Task creation failed"
                    self.finishDownloadOnlySlotIfNeeded(andTranscribe: andTranscribe)
                    self.updateVideoState(id: videoId, state: .failed(message: msg))
                    return
                }
                if let tData = first["data"] as? [String: Any] {
                    taskId = (tData["id"] as? NSNumber)?.intValue
                    if let resArr = tData["resources"] as? [[String: Any]], let r0 = resArr.first {
                        initialFilePath = r0["file_path"] as? String
                    }
                }
            }
            if taskId == nil, let ids = dataDict["ids"] as? [NSNumber], let firstId = ids.first {
                taskId = firstId.intValue
            }

            guard let tid = taskId else {
                self.finishDownloadOnlySlotIfNeeded(andTranscribe: andTranscribe)
                self.updateVideoState(id: videoId, state: .failed(message: "No task ID returned"))
                return
            }

            if let p = initialFilePath, !p.isEmpty {
                self.markSkipAutoTranscribe(path: p)
                self.markSkipAutoTranscribe(path: p + ".mp4")
            }

            self.updateVideoState(id: videoId, state: .downloading(progress: 1), taskId: tid)
            self.pollDownloadTask(videoId: videoId, videoTitle: video.title, taskId: tid, downloadDir: dlDir, andTranscribe: andTranscribe)
        }
    }

    private func markSkipAutoTranscribe(path: String) {
        let std = URL(fileURLWithPath: path).standardizedFileURL.path
        stateLock.lock()
        skipAutoTranscribePaths.insert(std)
        seenFiles.insert(std)
        stateLock.unlock()
    }

    private func finishDownloadOnlySlotIfNeeded(andTranscribe: Bool) {
        guard !andTranscribe else { return }
        stateLock.lock()
        activeDownloadOnlyCount = max(0, activeDownloadOnlyCount - 1)
        stateLock.unlock()
    }

    private func pollDownloadTask(videoId: String, videoTitle: String, taskId: Int, downloadDir: String, andTranscribe: Bool) {
        defer { finishDownloadOnlySlotIfNeeded(andTranscribe: andTranscribe) }

        guard let url = URL(string: "http://127.0.0.1:\(WX_API_PORT)/api/v1/download_task/list?task_id=\(taskId)") else {
            updateVideoState(id: videoId, state: .failed(message: "Bad poll URL"))
            return
        }

        let maxAttempts = 600 // up to 6 minutes for huge videos
        for _ in 0..<maxAttempts {
            Thread.sleep(forTimeInterval: 0.6)

            let sem = DispatchSemaphore(value: 0)
            var respData: Data?
            URLSession.shared.dataTask(with: url) { d, _, _ in
                respData = d
                sem.signal()
            }.resume()
            sem.wait()

            guard let data = respData,
                  let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let payload = root["data"] as? [String: Any] else {
                continue
            }

            // Task list endpoint may return either direct task object or { list: [task] }
            let taskObj: [String: Any]
            if let list = payload["list"] as? [[String: Any]], let first = list.first {
                taskObj = first
            } else {
                taskObj = payload
            }

            let status = (taskObj["status"] as? NSNumber)?.intValue ?? 0
            let progress = (taskObj["progress"] as? NSNumber)?.intValue ?? 0

            // Pre-register any reported file paths so Auto-Watcher doesn't race us
            var foundPath: String? = nil
            if let files = taskObj["files"] as? [[String: Any]] {
                for f in files {
                    if let fp = f["file_path"] as? String, !fp.isEmpty {
                        markSkipAutoTranscribe(path: fp)
                        if foundPath == nil || fp.lowercased().hasSuffix(".mp4") { foundPath = fp }
                    } else if let name = f["name"] as? String, !name.isEmpty {
                        let dir = (f["download_dir"] as? String) ?? downloadDir
                        let joined = URL(fileURLWithPath: dir).appendingPathComponent(name).path
                        markSkipAutoTranscribe(path: joined)
                        if foundPath == nil || joined.lowercased().hasSuffix(".mp4") { foundPath = joined }
                    }
                }
            }
            if foundPath == nil, let res = taskObj["resources"] as? [[String: Any]] {
                for r in res {
                    if let fp = r["file_path"] as? String, !fp.isEmpty {
                        markSkipAutoTranscribe(path: fp)
                        if foundPath == nil || fp.lowercased().hasSuffix(".mp4") { foundPath = fp }
                    }
                }
            }

            switch status {
            case 0, 1, 2, 4: // pending, preparing, downloading, merging
                updateVideoState(id: videoId, state: .downloading(progress: max(1, min(99, progress))), taskId: taskId)
            case 5: // completed
                var finalPath = foundPath ?? ""
                if finalPath.isEmpty || !FileManager.default.fileExists(atPath: finalPath) {
                    if !finalPath.isEmpty && FileManager.default.fileExists(atPath: finalPath + ".mp4") {
                        finalPath += ".mp4"
                    } else if let latest = newestMediaFile(in: URL(fileURLWithPath: downloadDir)) {
                        finalPath = latest.path
                    }
                }
                if !finalPath.isEmpty {
                    markSkipAutoTranscribe(path: finalPath)
                }

                if andTranscribe && !finalPath.isEmpty {
                    updateVideoState(id: videoId, state: .transcribing, taskId: taskId)
                    let fileURL = URL(fileURLWithPath: finalPath)
                    workerQueue.async { [weak self] in
                        self?.transcribeFile(fileURL)
                        self?.updateVideoState(id: videoId, state: .transcribed(path: fileURL.path), taskId: taskId)
                    }
                } else {
                    let savedTarget = finalPath.isEmpty ? downloadDir : finalPath
                    updateVideoState(id: videoId, state: .saved(path: savedTarget), taskId: taskId)
                    notify(
                        title: "Siphon · Video Saved",
                        subtitle: String(videoTitle.prefix(45)),
                        body: "Saved to \(abbreviatePath(downloadDir))"
                    )
                }
                return
            case 6, 7: // failed / canceled
                let errMsg = (taskObj["error"] as? String) ?? "Download failed"
                updateVideoState(id: videoId, state: .failed(message: errMsg.isEmpty ? "Download failed" : errMsg), taskId: taskId)
                return
            default:
                break
            }
        }
        updateVideoState(id: videoId, state: .failed(message: "Timed out"), taskId: taskId)
    }

    private func newestMediaFile(in folder: URL) -> URL? {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return nil }
        return files
            .filter { MEDIA_EXTS.contains($0.pathExtension.lowercased()) }
            .sorted {
                let d1 = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let d2 = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return d1 > d2
            }
            .first
    }

    @objc func handleChooseDownloadDir() {
        let panel = NSOpenPanel()
        panel.title = "Choose Default Download Folder"
        panel.prompt = "Select Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = downloadDirURL()
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            settings.download_dir = url.path
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            saveSettings()
            syncWxConfigAndHook()
            seedSeenFiles()
            refreshUI()
            notify(
                title: "Siphon · Download Folder",
                subtitle: abbreviatePath(url.path),
                body: isWxRunning() ? "Applying to Capture now…" : "New videos will save here."
            )
            // If Capture is active, cleanly restart wx_video_download so the in-WeChat button also uses the new folder
            if isWxRunning() {
                wxQueue.async { [weak self] in
                    self?.stopWxSync()
                    self?.startWxSync()
                }
            }
        }
    }

    @objc func handleOpenDownloads() {
        let url = downloadDirURL()
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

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
        feedServer.stop()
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

        syncWxConfigAndHook()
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
                if isTCPPortOpen(host: "127.0.0.1", port: WX_API_PORT) && isProxyOn2023() {
                    ok = true
                    break
                }
                Thread.sleep(forTimeInterval: 0.25)
            }
        }

        if ok {
            setStatus("Idle")
            let recentLog = (try? String(contentsOfFile: WX_LOG, encoding: .utf8)) ?? ""
            if recentLog.suffix(600).contains("微信仍在运行") {
                notify(
                    title: "Siphon · Restart WeChat Once",
                    subtitle: "Capture Active (LiteApp cache pending)",
                    body: "Quit (⌘Q) and reopen WeChat so Channels loads with Siphon."
                )
            } else {
                notify(title: "Siphon", subtitle: "Capture Active", body: "Download inside WeChat or from Siphon's Feed tab.")
            }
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
            if isTCPPortOpen(host: "127.0.0.1", port: WX_API_PORT) { break }
            Thread.sleep(forTimeInterval: 0.25)
        }
        setStatus("Idle")
        notify(title: "Siphon", subtitle: "Capture Active", body: "Download inside WeChat or from Siphon's Feed tab.")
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
        // Pause auto-scan of download_dir while an explicit "Save Only" download is in flight
        stateLock.lock()
        let dlOnlyInFlight = activeDownloadOnlyCount > 0
        stateLock.unlock()

        var foldersToScan: [URL] = [INBOX_URL]
        if !dlOnlyInFlight {
            let dlURL = downloadDirURL()
            if dlURL.standardizedFileURL.path != INBOX_URL.standardizedFileURL.path {
                foldersToScan.append(dlURL)
            }
        }

        for folder in foldersToScan {
            guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { continue }
            for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                stateLock.lock()
                let active = watcherRunning
                let key = f.standardizedFileURL.path
                let alreadyHandled = seenFiles.contains(key) || skipAutoTranscribePaths.contains(key)
                stateLock.unlock()
                if !active { return }
                if f.lastPathComponent.hasPrefix(".") { continue }
                guard MEDIA_EXTS.contains(f.pathExtension.lowercased()) else { continue }
                if alreadyHandled { continue }

                if waitUntilStable(f) {
                    stateLock.lock()
                    let skipNow = seenFiles.contains(key) || skipAutoTranscribePaths.contains(key)
                    stateLock.unlock()
                    if skipNow { continue }
                    transcribeFile(f)
                    stateLock.lock()
                    seenFiles.insert(key)
                    stateLock.unlock()
                }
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
