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
let LOGS_URL = ROOT_URL.appendingPathComponent("logs")
let SETTINGS_URL = ROOT_URL.appendingPathComponent("settings.json")
let API_KEY_URL = ROOT_URL.appendingPathComponent(".api_key")
let API_KEYS_URL = ROOT_URL.appendingPathComponent(".api_keys.json")
let VENV_PYTHON = ROOT_URL.appendingPathComponent(".venv/bin/python").path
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

func adaptiveColor(light: NSColor, dark: NSColor) -> NSColor {
    NSColor(name: nil) { appearance in
        let match = appearance.bestMatch(from: [.darkAqua, .aqua])
        return match == .darkAqua ? dark : light
    }
}

let ACCENT_TEAL = adaptiveColor(
    light: NSColor(calibratedRed: 0.00, green: 0.45, blue: 0.48, alpha: 1.0),
    dark:  NSColor(calibratedRed: 0.18, green: 0.88, blue: 0.84, alpha: 1.0)
)
let ACCENT_GOLD = adaptiveColor(
    light: NSColor(calibratedRed: 0.68, green: 0.40, blue: 0.00, alpha: 1.0),
    dark:  NSColor(calibratedRed: 1.00, green: 0.78, blue: 0.34, alpha: 1.0)
)
let INK_PRIMARY = adaptiveColor(
    light: NSColor(calibratedWhite: 0.04, alpha: 0.98),
    dark:  NSColor(calibratedWhite: 1.00, alpha: 0.98)
)
let INK_SECONDARY = adaptiveColor(
    light: NSColor(calibratedWhite: 0.10, alpha: 0.86),
    dark:  NSColor(calibratedWhite: 0.95, alpha: 0.82)
)
let INK_TERTIARY = adaptiveColor(
    light: NSColor(calibratedWhite: 0.16, alpha: 0.72),
    dark:  NSColor(calibratedWhite: 0.90, alpha: 0.68)
)
let SURFACE_FILL = adaptiveColor(
    light: NSColor(calibratedWhite: 1.0, alpha: 0.52),
    dark:  NSColor(calibratedWhite: 1.0, alpha: 0.11)
)
let SURFACE_HOVER = adaptiveColor(
    light: NSColor(calibratedWhite: 1.0, alpha: 0.70),
    dark:  NSColor(calibratedWhite: 1.0, alpha: 0.17)
)
let SURFACE_PRESSED = adaptiveColor(
    light: NSColor(calibratedWhite: 1.0, alpha: 0.82),
    dark:  NSColor(calibratedWhite: 1.0, alpha: 0.23)
)
let SURFACE_STROKE = adaptiveColor(
    light: NSColor(calibratedWhite: 1.0, alpha: 0.85),
    dark:  NSColor(calibratedWhite: 1.0, alpha: 0.24)
)
let SURFACE_OUTER_HAIRLINE = adaptiveColor(
    light: NSColor(calibratedWhite: 0.0, alpha: 0.10),
    dark:  NSColor(calibratedWhite: 1.0, alpha: 0.16)
)
let SURFACE_SPECULAR = adaptiveColor(
    light: NSColor(calibratedWhite: 1.0, alpha: 0.90),
    dark:  NSColor(calibratedWhite: 1.0, alpha: 0.30)
)

/// Adaptive glass card surface with crisp specular highlight for macOS 26 Liquid Glass.
class GlassCardView: NSView {
    var cornerRadius: CGFloat = 11
    var customFill: NSColor? = nil
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
        (customFill ?? SURFACE_FILL).setFill()
        path.fill()
        SURFACE_OUTER_HAIRLINE.setStroke()
        path.lineWidth = 1.0
        path.stroke()

        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), xRadius: max(1, cornerRadius - 1), yRadius: max(1, cornerRadius - 1))
        SURFACE_SPECULAR.withAlphaComponent(0.40).setStroke()
        inner.lineWidth = 0.75
        inner.stroke()
    }
}

/// Creates Apple's balanced macOS 26 Tahoe Liquid Glass backdrop (`NSGlassEffectView.Style.regular`
/// with luminous adaptive tint), matching the legibility & curved glass bevel of macOS 26
/// Notification banners ("Private Relay is Active") over both jet-black and pure-white windows.
func makeLiquidGlassBackdrop(frame: NSRect, cornerRadius: CGFloat = 22) -> (root: NSView, content: NSView) {
    let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
    content.autoresizingMask = [.width, .height]
    if #available(macOS 26.0, *),
       let glassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type {
        let glass = glassClass.init(frame: frame)
        glass.setValue(0, forKey: "style") // NSGlassEffectView.Style.regular
        glass.setValue(cornerRadius, forKey: "cornerRadius")
        glass.setValue(
            adaptiveColor(
                light: NSColor(calibratedWhite: 1.0, alpha: 0.22),
                dark:  NSColor(calibratedWhite: 0.08, alpha: 0.20)
            ),
            forKey: "tintColor"
        )
        glass.autoresizingMask = [.width, .height]
        glass.setValue(content, forKey: "contentView")
        return (glass, content)
    } else {
        let vib = NSVisualEffectView(frame: frame)
        vib.material = .popover
        vib.blendingMode = .behindWindow
        vib.state = .active
        vib.autoresizingMask = [.width, .height]
        vib.addSubview(content)
        return (vib, content)
    }
}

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
    var model: String = "1.7b" // "1.7b", "0.6b", or "api"
    var srt: Bool = true
    var auto_copy: Bool = true
    var menu_anim_style: String = "wave" // "wave" or "dot"
    var download_dir: String = defaultDownloadDirPath()
    var api_provider: String = "openai" // "openai" (OpenAI-compatible), "gemini", or "chat_audio"
    var api_base_url: String = "https://api.openai.com/v1"
    var api_model: String = "gpt-4o-mini-transcribe"
    var api_language: String = "auto"
    var preferred_lang: String = "en" // "en" (Prefer English), "zh" (Prefer Chinese), "original"
    var preferred_resolution: String = "1080" // "best", "1080", "720", "480"
    var verified_providers: [String: String] = [:] // Non-secret map: vaultSlot -> last verified model
    var provider_base_urls: [String: String] = [:] // Optional per-provider custom Base URLs (e.g. DashScope workspace host)

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = (try? c.decode(String.self, forKey: .model)) ?? "1.7b"
        srt = (try? c.decode(Bool.self, forKey: .srt)) ?? true
        auto_copy = (try? c.decode(Bool.self, forKey: .auto_copy)) ?? true
        menu_anim_style = (try? c.decode(String.self, forKey: .menu_anim_style)) ?? "wave"
        let decodedDir = (try? c.decode(String.self, forKey: .download_dir)) ?? ""
        download_dir = decodedDir.isEmpty ? defaultDownloadDirPath() : (decodedDir as NSString).expandingTildeInPath
        api_provider = (try? c.decode(String.self, forKey: .api_provider)) ?? "openai"
        let decodedBase = (try? c.decode(String.self, forKey: .api_base_url)) ?? ""
        api_base_url = decodedBase.isEmpty ? "https://api.openai.com/v1" : decodedBase
        let decodedModel = (try? c.decode(String.self, forKey: .api_model)) ?? ""
        api_model = decodedModel.isEmpty ? "gpt-4o-mini-transcribe" : decodedModel
        api_language = (try? c.decode(String.self, forKey: .api_language)) ?? "auto"
        let decodedPref = (try? c.decode(String.self, forKey: .preferred_lang)) ?? ""
        preferred_lang = ["en", "zh", "original"].contains(decodedPref) ? decodedPref : "en"
        let decodedRes = (try? c.decode(String.self, forKey: .preferred_resolution)) ?? ""
        preferred_resolution = ["best", "1080", "720", "480"].contains(decodedRes) ? decodedRes : "1080"
        verified_providers = (try? c.decode([String: String].self, forKey: .verified_providers)) ?? [:]
        provider_base_urls = (try? c.decode([String: String].self, forKey: .provider_base_urls)) ?? [:]
    }
}

/// Maps a Cloud ASR format + Base URL to a stable per-provider key vault slot.
func providerVaultSlot(provider: String, baseUrl: String) -> String {
    let low = baseUrl.lowercased()
    if low.contains("openrouter.ai") { return "openrouter" }
    if provider == "gemini" || low.contains("generativelanguage.googleapis.com") { return "gemini" }
    if low.contains("api.groq.com") { return "groq" }
    if low.contains("api.openai.com") { return "openai" }
    if low.contains("dashscope.aliyuncs.com") || low.contains("maas.aliyuncs.com") || low.contains("aliyuncs.com") { return "dashscope" }
    if low.contains("siliconflow.cn") || low.contains("siliconflow.com") { return "siliconflow" }
    return "custom"
}

func providerDisplayName(_ slot: String) -> String {
    switch slot {
    case "gemini": return "Gemini"
    case "groq": return "Groq"
    case "openai": return "OpenAI"
    case "openrouter": return "OpenRouter"
    case "dashscope": return "DashScope"
    case "siliconflow": return "SiliconFlow"
    default: return "Custom"
    }
}

/// Loads the bundled official provider brand icon (template-tinted for monochrome logos so they adapt to Dark/Light mode).
func providerBrandIcon(forSlot slot: String, size: CGFloat = 14) -> NSImage? {
    let resourceMap: [String: (name: String, isTemplate: Bool)] = [
        "gemini":      ("provider_gemini", false),
        "groq":        ("provider_groq", true),
        "openai":      ("provider_openai", true),
        "openrouter":  ("provider_openrouter", true),
        "dashscope":   ("provider_dashscope", false),
        "siliconflow": ("provider_siliconflow", false),
        "mistral":     ("provider_mistral", false),
        "nvidia":      ("provider_nvidia", false),
    ]
    if let entry = resourceMap[slot],
       let url = Bundle.main.url(forResource: entry.name, withExtension: "png"),
       let raw = NSImage(contentsOf: url) {
        let img = raw.copy() as! NSImage
        img.size = NSSize(width: size, height: size)
        img.isTemplate = entry.isTemplate
        return img
    }
    return sfImage("server.rack", pointSize: size - 1, weight: .medium)
}

func maskAPIKey(_ key: String) -> String {
    let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
    if k.isEmpty { return "" }
    if k.count <= 8 { return String(repeating: "•", count: k.count) }
    return "\(k.prefix(4))…\(k.suffix(4))"
}

func loadAllAPIKeys(fallbackProvider: String = "", fallbackBaseUrl: String = "") -> [String: String] {
    let fm = FileManager.default
    if let data = try? Data(contentsOf: API_KEYS_URL),
       let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
        return decoded.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    // One-time auto-migration from legacy single ~/Siphon/.api_key
    if let legacy = try? String(contentsOf: API_KEY_URL, encoding: .utf8) {
        let trimmed = legacy.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let inferredSlot: String
            if trimmed.hasPrefix("sk-or-") {
                inferredSlot = "openrouter"
            } else if trimmed.hasPrefix("gsk_") {
                inferredSlot = "groq"
            } else if trimmed.hasPrefix("AIza") {
                inferredSlot = "gemini"
            } else if !fallbackBaseUrl.isEmpty || !fallbackProvider.isEmpty {
                inferredSlot = providerVaultSlot(provider: fallbackProvider, baseUrl: fallbackBaseUrl)
            } else {
                inferredSlot = "openai"
            }
            let migrated = [inferredSlot: trimmed]
            saveAllAPIKeys(migrated)
            try? fm.removeItem(at: API_KEY_URL)
            return migrated
        }
    }
    return [:]
}

func saveAllAPIKeys(_ keys: [String: String]) {
    let fm = FileManager.default
    var cleaned: [String: String] = [:]
    for (k, v) in keys {
        let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { cleaned[k] = t }
    }
    if cleaned.isEmpty {
        try? fm.removeItem(at: API_KEYS_URL)
        try? fm.removeItem(at: API_KEY_URL)
        return
    }
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? enc.encode(cleaned) {
        try? data.write(to: API_KEYS_URL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: API_KEYS_URL.path)
    }
}

func loadAPIKey(forProvider provider: String, baseUrl: String) -> String {
    if let env = ProcessInfo.processInfo.environment["SIPHON_API_KEY"], !env.isEmpty {
        return env.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let all = loadAllAPIKeys(fallbackProvider: provider, fallbackBaseUrl: baseUrl)
    let slot = providerVaultSlot(provider: provider, baseUrl: baseUrl)
    return all[slot] ?? ""
}

func findExecutable(_ name: String) -> String {
    for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"] {
        let p = "\(dir)/\(name)"
        if FileManager.default.isExecutableFile(atPath: p) { return p }
    }
    return "/opt/homebrew/bin/\(name)"
}

func formatSRTTime(_ seconds: Double) -> String {
    let totalMs = max(0, Int(round(seconds * 1000.0)))
    let ms = totalMs % 1000
    let totalSec = totalMs / 1000
    let s = totalSec % 60
    let m = (totalSec / 60) % 60
    let h = totalSec / 3600
    return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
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
    let isAlbum: Bool
    let imageCount: Int
    let capturedAt: Date
    let rawFeedJSON: Data
    var state: VideoDownloadState = .idle
    var taskId: Int? = nil

    var metaSummary: String {
        var parts: [String] = []
        if !author.isEmpty { parts.append(author) }
        if isAlbum {
            parts.append(imageCount > 1 ? "Photo Post · \(imageCount) images" : "Photo Post")
            return parts.joined(separator: " · ")
        }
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
        let mediaType = intVal(descDict["mediaType"])
        let isAlbum = (mediaType == 2)

        let normalizedData = (try? JSONSerialization.data(withJSONObject: feed)) ?? data

        return CapturedVideo(
            id: idVal,
            title: rawTitle,
            author: author,
            durationSec: dur,
            fileSize: fsize,
            width: w,
            height: h,
            isAlbum: isAlbum,
            imageCount: max(1, mediaArr.count),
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
    let bp = NSBezierPath()
    transformed.applyWithBlock { elementPtr in
        let el = elementPtr.pointee
        switch el.type {
        case .moveToPoint:
            bp.move(to: el.points[0])
        case .addLineToPoint:
            bp.line(to: el.points[0])
        case .addQuadCurveToPoint:
            let cur = bp.currentPoint
            let q = el.points[0]
            let end = el.points[1]
            let c1 = NSPoint(x: cur.x + (2.0 / 3.0) * (q.x - cur.x), y: cur.y + (2.0 / 3.0) * (q.y - cur.y))
            let c2 = NSPoint(x: end.x + (2.0 / 3.0) * (q.x - end.x), y: end.y + (2.0 / 3.0) * (q.y - end.y))
            bp.curve(to: end, controlPoint1: c1, controlPoint2: c2)
        case .addCurveToPoint:
            bp.curve(to: el.points[2], controlPoint1: el.points[0], controlPoint2: el.points[1])
        case .closeSubpath:
            bp.close()
        @unknown default:
            break
        }
    }
    return bp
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
            let p = max(0.03, min(1.0, progress))
            let minY: CGFloat = 2.4
            let maxY: CGFloat = 15.8
            let levelY = minY + (maxY - minY) * p
            let edgeDamp = min(1.0, (1.0 - p) * 5.0 + 0.22)
            let amp: CGFloat = 1.65 * edgeDamp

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
            titleLabel.textColor = INK_PRIMARY
            subLabel.textColor = accentColor
        } else {
            iconView.contentTintColor = INK_SECONDARY
            titleLabel.textColor = INK_PRIMARY
            subLabel.textColor = INK_SECONDARY
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13)
        let bg: NSColor
        if isOn {
            let alpha: CGFloat = isPressed ? 0.30 : (isHovered ? 0.24 : 0.18)
            bg = accentColor.withAlphaComponent(alpha)
        } else {
            bg = isPressed ? SURFACE_PRESSED : (isHovered ? SURFACE_HOVER : SURFACE_FILL)
        }
        bg.setFill()
        path.fill()

        let strokeColor = isOn ? accentColor.withAlphaComponent(0.60) : SURFACE_OUTER_HAIRLINE
        strokeColor.setStroke()
        path.lineWidth = 1.0
        path.stroke()

        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), xRadius: 12, yRadius: 12)
        SURFACE_SPECULAR.withAlphaComponent(isOn ? 0.42 : 0.36).setStroke()
        inner.lineWidth = 0.75
        inner.stroke()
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
        iconView.contentTintColor = isOn ? accentColor : INK_SECONDARY
        label.textColor = isOn ? INK_PRIMARY : INK_SECONDARY
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        if isOn {
            accentColor.withAlphaComponent(isPressed ? 0.28 : (isHovered ? 0.22 : 0.16)).setFill()
        } else {
            (isPressed ? SURFACE_PRESSED : (isHovered ? SURFACE_HOVER : SURFACE_FILL)).setFill()
        }
        path.fill()
        (isOn ? accentColor.withAlphaComponent(0.55) : SURFACE_OUTER_HAIRLINE).setStroke()
        path.lineWidth = 1.0
        path.stroke()
        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), xRadius: 8, yRadius: 8)
        SURFACE_SPECULAR.withAlphaComponent(0.32).setStroke()
        inner.lineWidth = 0.75
        inner.stroke()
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
        iconView.contentTintColor = INK_SECONDARY
        addSubview(iconView)

        label.stringValue = title
        label.alignment = .center
        label.font = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        label.textColor = INK_SECONDARY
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
        let tint: NSColor = destructive ? .systemRed : INK_PRIMARY
        iconView.contentTintColor = tint
        label.textColor = tint
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
        iconView.contentTintColor = INK_SECONDARY
        label.textColor = INK_SECONDARY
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
        let onInk = adaptiveColor(light: .white, dark: NSColor(calibratedRed: 0.03, green: 0.11, blue: 0.15, alpha: 1.0))
        iconView.contentTintColor = isOn ? onInk : INK_PRIMARY
        label.textColor = isOn ? onInk : INK_PRIMARY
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
            ACCENT_TEAL.withAlphaComponent(isPressed ? 0.82 : (isHovered ? 0.92 : 1.0)).setFill()
        } else {
            (isPressed ? SURFACE_PRESSED : (isHovered ? SURFACE_HOVER : SURFACE_FILL)).setFill()
        }
        path.fill()
        if !isOn {
            SURFACE_OUTER_HAIRLINE.setStroke()
            path.lineWidth = 1.0
            path.stroke()
            let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), xRadius: (bounds.height - 2.5) / 2, yRadius: (bounds.height - 2.5) / 2)
            SURFACE_SPECULAR.withAlphaComponent(0.36).setStroke()
            inner.lineWidth = 0.75
            inner.stroke()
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
            if title.isEmpty {
                let sz: CGFloat = 11
                iconView.frame = NSRect(x: (frame.width - sz) / 2, y: (frame.height - sz) / 2, width: sz, height: sz)
            } else {
                iconView.frame = NSRect(x: 6, y: (frame.height - 12) / 2, width: 12, height: 12)
            }
            iconView.image = sfImage(sym, pointSize: title.isEmpty ? 10.0 : 10.5, weight: .semibold)
            iconView.imageScaling = .scaleProportionallyDown
            iconView.contentTintColor = accent ?? .secondaryLabelColor
            addSubview(iconView)
            textX = 20
        }

        label.stringValue = title
        label.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        label.alignment = symbol == nil ? .center : .left
        label.textColor = INK_PRIMARY
        label.isHidden = title.isEmpty
        label.frame = NSRect(x: symbol == nil ? 4 : textX, y: (frame.height - 14) / 2, width: frame.width - (symbol == nil ? 8 : textX + 4), height: 14)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateTitle(_ text: String) {
        label.stringValue = text
        needsDisplay = true
    }

    func updateAppearance(symbol: String?, title: String, accent: NSColor?) {
        self.accentColor = accent
        if let sym = symbol {
            iconView.image = sfImage(sym, pointSize: 10.5, weight: .semibold)
            iconView.contentTintColor = accent ?? .secondaryLabelColor
        }
        label.stringValue = title
        needsDisplay = true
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
        let rad = layer?.cornerRadius ?? 7
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: rad, yRadius: rad)
        if let accent = accentColor {
            accent.withAlphaComponent(isPressed ? 0.34 : (isHovered ? 0.26 : 0.19)).setFill()
            path.fill()
            accent.withAlphaComponent(0.58).setStroke()
        } else {
            (isPressed ? SURFACE_PRESSED : (isHovered ? SURFACE_HOVER : SURFACE_FILL)).setFill()
            path.fill()
            SURFACE_OUTER_HAIRLINE.setStroke()
        }
        path.lineWidth = 1.0
        path.stroke()
        let innerRad = max(2, rad - 1)
        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.2, dy: 1.2), xRadius: innerRad, yRadius: innerRad)
        SURFACE_SPECULAR.withAlphaComponent(0.30).setStroke()
        inner.lineWidth = 0.7
        inner.stroke()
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
        captionLbl.textColor = INK_SECONDARY
        captionLbl.frame = NSRect(x: 32, y: frame.height - 16, width: frame.width - 112, height: 12)
        addSubview(captionLbl)

        pathBtn.isBordered = false
        pathBtn.alignment = .left
        pathBtn.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        pathBtn.contentTintColor = INK_PRIMARY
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
        SURFACE_FILL.setFill()
        path.fill()
        SURFACE_OUTER_HAIRLINE.setStroke()
        path.lineWidth = 1.0
        path.stroke()
        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), xRadius: 10, yRadius: 10)
        SURFACE_SPECULAR.withAlphaComponent(0.35).setStroke()
        inner.lineWidth = 0.75
        inner.stroke()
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
        titleLbl.textColor = INK_PRIMARY
        titleLbl.lineBreakMode = .byTruncatingTail
        titleLbl.toolTip = video.title
        titleLbl.frame = NSRect(x: 11, y: frame.height - 24, width: frame.width - 22, height: 16)
        addSubview(titleLbl)

        let metaLbl = NSTextField(labelWithString: video.metaSummary)
        metaLbl.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        metaLbl.textColor = INK_SECONDARY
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
                frame: NSRect(x: 11, y: btnY, width: video.isAlbum ? 96 : 72, height: btnH),
                symbol: video.isAlbum ? "photo.on.rectangle" : "arrow.down.circle",
                title: video.isAlbum ? "Save Photos" : "Save",
                tooltip: video.isAlbum ? "Download photo album to Images/" : "Download video only to Videos/",
                accent: ACCENT_TEAL
            )
            saveBtn.onClick = onSave
            addSubview(saveBtn)

            if video.isAlbum {
                let copyBtn = CompactPillButton(
                    frame: NSRect(x: 113, y: btnY, width: 92, height: btnH),
                    symbol: "doc.on.doc",
                    title: "Copy Text",
                    tooltip: "Copy post caption to clipboard",
                    accent: ACCENT_GOLD
                )
                copyBtn.onClick = {
                    copyToClipboard(video.title)
                    notify(title: "Siphon · Copied", subtitle: "Post caption copied", body: String(video.title.prefix(80)))
                }
                addSubview(copyBtn)
            } else {
                let asrBtn = CompactPillButton(
                    frame: NSRect(x: 89, y: btnY, width: 106, height: btnH),
                    symbol: "waveform",
                    title: "Transcribe",
                    tooltip: "Download video & transcribe",
                    accent: ACCENT_GOLD
                )
                asrBtn.onClick = onTranscribe
                addSubview(asrBtn)
            }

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
        SURFACE_FILL.setFill()
        path.fill()
        SURFACE_OUTER_HAIRLINE.setStroke()
        path.lineWidth = 1.0
        path.stroke()
        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), xRadius: 10, yRadius: 10)
        SURFACE_SPECULAR.withAlphaComponent(0.35).setStroke()
        inner.lineWidth = 0.75
        inner.stroke()

        if let frac = progressFraction {
            let barW = (bounds.width - 22) * min(1.0, max(0.04, frac))
            let barRect = NSRect(x: 11, y: 2.5, width: barW, height: 2.5)
            ACCENT_TEAL.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: barRect, xRadius: 1.25, yRadius: 1.25).fill()
        }
    }
}

// MARK: - Unified Engine Selector Bar (1.7B Pro | 0.6B Fast | Cloud ⚙)

class EngineBarControl: NSControl {
    private var hoveredIdx: Int = -1
    private var trackingArea: NSTrackingArea?
    private let labels = ["1.7B Pro", "0.6B Fast", "Cloud"]

    var selectedIndex: Int = 0 { didSet { needsDisplay = true } }
    var onSelect: ((Int) -> Void)?
    var onOpenCloudConfig: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 9
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        trackingArea = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(trackingArea!)
    }

    private func segmentIndex(at pt: NSPoint) -> Int {
        let segW = bounds.width / 3.0
        return max(0, min(2, Int(pt.x / segW)))
    }

    override func mouseMoved(with event: NSEvent) {
        let idx = segmentIndex(at: convert(event.locationInWindow, from: nil))
        if idx != hoveredIdx { hoveredIdx = idx; needsDisplay = true }
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIdx = -1
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        guard bounds.contains(pt) else { return }
        let idx = segmentIndex(at: pt)
        if idx == 2 {
            // Clicking the gear region on the right edge of Cloud (or clicking Cloud when already selected) opens API config
            let segW = bounds.width / 3.0
            let gearZoneX = segW * 2.0 + segW * 0.66
            if selectedIndex == 2 || pt.x >= gearZoneX {
                onOpenCloudConfig?()
                return
            }
        }
        onSelect?(idx)
    }

    override func draw(_ dirtyRect: NSRect) {
        let bgPath = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        SURFACE_FILL.setFill()
        bgPath.fill()
        SURFACE_OUTER_HAIRLINE.setStroke()
        bgPath.lineWidth = 1.0
        bgPath.stroke()
        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), xRadius: 8, yRadius: 8)
        SURFACE_SPECULAR.withAlphaComponent(0.32).setStroke()
        inner.lineWidth = 0.75
        inner.stroke()

        let segW = bounds.width / 3.0
        for i in 0..<3 {
            let segRect = NSRect(x: CGFloat(i) * segW + 2, y: 2, width: segW - 4, height: bounds.height - 4)
            let isSel = (i == selectedIndex)
            let isHov = (i == hoveredIdx)

            if isSel || isHov {
                let pill = NSBezierPath(roundedRect: segRect, xRadius: 7, yRadius: 7)
                if isSel {
                    let accent = (i == 2) ? ACCENT_GOLD : ACCENT_TEAL
                    accent.withAlphaComponent(0.24).setFill()
                    pill.fill()
                    accent.withAlphaComponent(0.55).setStroke()
                    pill.lineWidth = 1.0
                    pill.stroke()
                } else {
                    SURFACE_HOVER.setFill()
                    pill.fill()
                }
            }

            let textColor: NSColor = isSel ? INK_PRIMARY : INK_SECONDARY
            let font = NSFont.systemFont(ofSize: 11.5, weight: isSel ? .semibold : .medium)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]

            if i == 2 {
                // Draw "Cloud" + crisp gear SF Symbol cleanly centered together
                let title = labels[i] as NSString
                let tSize = title.size(withAttributes: attrs)
                let iconSize: CGFloat = 11
                let gap: CGFloat = 4
                let totalW = tSize.width + gap + iconSize
                let startX = segRect.midX - totalW / 2
                title.draw(at: NSPoint(x: startX, y: segRect.midY - tSize.height / 2), withAttributes: attrs)

                if let gear = sfImage("gearshape.fill", pointSize: 10, weight: .semibold) {
                    let tinted = gear.copy() as! NSImage
                    tinted.lockFocus()
                    (isSel ? ACCENT_GOLD : INK_SECONDARY).set()
                    NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
                    tinted.unlockFocus()
                    tinted.draw(in: NSRect(x: startX + tSize.width + gap, y: segRect.midY - iconSize / 2, width: iconSize, height: iconSize))
                }
            } else {
                let title = labels[i] as NSString
                let tSize = title.size(withAttributes: attrs)
                title.draw(at: NSPoint(x: segRect.midX - tSize.width / 2, y: segRect.midY - tSize.height / 2), withAttributes: attrs)
            }
        }
    }
}

// MARK: - External ASR API Configuration Panel (Multi-Provider Vault + Live Verification)

enum ProviderTestState {
    case unknown
    case testing
    case connected
    case failed(String)
}

class ProviderVaultPill: NSControl {
    let slot: String
    private let titleText: String
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    var isSelectedSlot: Bool = false { didSet { needsDisplay = true; updateTypography() } }
    var hasKey: Bool = false { didSet { needsDisplay = true; updateTypography() } }
    var testState: ProviderTestState = .unknown { didSet { needsDisplay = true; updateTypography() } }
    var onClick: (() -> Void)?

    init(frame: NSRect, slot: String, title: String) {
        self.slot = slot
        self.titleText = title
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 9

        let iconSize: CGFloat = 14
        iconView.frame = NSRect(x: 9, y: (frame.height - iconSize) / 2, width: iconSize, height: iconSize)
        iconView.image = providerBrandIcon(forSlot: slot, size: iconSize)
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        titleLabel.stringValue = title
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.frame = NSRect(x: 27, y: (frame.height - 14) / 2, width: frame.width - 38, height: 14)
        addSubview(titleLabel)

        updateTypography()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateTypography() {
        let active = isSelectedSlot || hasKey
        titleLabel.font = NSFont.systemFont(ofSize: 11, weight: active ? .semibold : .medium)
        titleLabel.textColor = active ? INK_PRIMARY : INK_SECONDARY
        iconView.contentTintColor = active ? INK_PRIMARY : INK_SECONDARY
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        trackingArea = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 9, yRadius: 9)
        let dotColor: NSColor?
        switch testState {
        case .connected:
            dotColor = ACCENT_TEAL
        case .failed:
            dotColor = .systemRed
        case .testing:
            dotColor = ACCENT_GOLD
        case .unknown:
            dotColor = hasKey ? ACCENT_GOLD : nil
        }

        if isSelectedSlot {
            (dotColor ?? ACCENT_TEAL).withAlphaComponent(0.20).setFill()
            path.fill()
            (dotColor ?? ACCENT_TEAL).withAlphaComponent(0.85).setStroke()
            path.lineWidth = 1.5
            path.stroke()
        } else {
            (isHovered ? SURFACE_HOVER : SURFACE_FILL).setFill()
            path.fill()
            if let dc = dotColor {
                dc.withAlphaComponent(0.42).setStroke()
            } else {
                SURFACE_OUTER_HAIRLINE.setStroke()
            }
            path.lineWidth = 1.0
            path.stroke()
        }

        // Crisp status dot on the right edge (teal = verified, amber = saved/untested, red = failed)
        if let dc = dotColor {
            let r: CGFloat = 3.2
            let dotRect = NSRect(x: bounds.width - 11.5, y: bounds.midY - r, width: r * 2, height: r * 2)
            dc.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
        }
    }
}

class APIConfigPanel: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private let panel: NSWindow
    private var providerPills: [ProviderVaultPill] = []
    private let presetPopup: NSPopUpButton
    private let formatLbl: NSTextField
    private let providerSeg: NSSegmentedControl
    private let baseUrlLbl: NSTextField
    private let baseUrlField: NSTextField
    private let modelLbl: NSTextField
    private let modelField: NSTextField
    private let apiKeyLbl: NSTextField
    private let apiKeyField: NSSecureTextField
    private let keyBadgeLbl: NSTextField
    private let langLbl: NSTextField
    private let langField: NSTextField
    private let statusLbl: NSTextField

    private var draftKeys: [String: String]
    private var draftBaseUrls: [String: String]
    private var verifiedModels: [String: String]
    private var testStates: [String: ProviderTestState] = [:]
    private var activeSlot: String
    private var visiblePresets: [(name: String, slot: String, iconSlot: String, provider: String, baseUrl: String, model: String)] = []

    // (providerFormat, baseUrl, model, allKeys, verifiedModels, customBaseUrls, lang)
    var onSave: ((String, String, String, [String: String], [String: String], [String: String], String) -> Void)?

    private let providerSlots: [(slot: String, label: String)] = [
        ("gemini", "Gemini"),
        ("groq", "Groq"),
        ("openai", "OpenAI"),
        ("openrouter", "OpenRouter"),
        ("dashscope", "DashScope"),
        ("siliconflow", "SiliconFlow"),
        ("custom", "Custom"),
    ]

    private let presets: [(name: String, slot: String, iconSlot: String, provider: String, baseUrl: String, model: String)] = [
        ("Gemini 2.5 Pro · #1 Context", "gemini", "gemini", "gemini", "https://generativelanguage.googleapis.com", "gemini-2.5-pro"),
        ("Gemini 2.5 Flash · Fast · Free", "gemini", "gemini", "gemini", "https://generativelanguage.googleapis.com", "gemini-2.5-flash"),
        ("Whisper v3 Turbo · #4 Fastest · Free", "groq", "groq", "openai", "https://api.groq.com/openai/v1", "whisper-large-v3-turbo"),
        ("Whisper v3 · Multilingual · Free", "groq", "groq", "openai", "https://api.groq.com/openai/v1", "whisper-large-v3"),
        ("gpt-4o-transcribe · Best OpenAI", "openai", "openai", "openai", "https://api.openai.com/v1", "gpt-4o-transcribe"),
        ("gpt-4o-mini-transcribe · Fast", "openai", "openai", "openai", "https://api.openai.com/v1", "gpt-4o-mini-transcribe"),
        ("Qwen3.8 Omni Flash · #2 CN+EN", "openrouter", "dashscope", "chat_audio", "https://openrouter.ai/api/v1", "qwen/qwen3.8-omni-flash"),
        ("Voxtral Small 24B · #3 Open-Source", "openrouter", "mistral", "chat_audio", "https://openrouter.ai/api/v1", "mistralai/voxtral-small-24b-2507"),
        ("Nemotron 3 Omni · Free · Open", "openrouter", "nvidia", "chat_audio", "https://openrouter.ai/api/v1", "nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free"),
        ("GPT Audio Mini · Compact", "openrouter", "openai", "chat_audio", "https://openrouter.ai/api/v1", "openai/gpt-audio-mini"),
        ("GPT Audio · High Quality", "openrouter", "openai", "chat_audio", "https://openrouter.ai/api/v1", "openai/gpt-audio"),
        ("Qwen3-ASR-Flash · #2 Best CN+EN", "dashscope", "dashscope", "chat_audio", "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen3-asr-flash"),
        ("SenseVoiceSmall · Fast CN+EN", "siliconflow", "siliconflow", "openai", "https://api.siliconflow.cn/v1", "FunAudioLLM/SenseVoiceSmall"),
        ("TeleSpeechASR · Chinese", "siliconflow", "siliconflow", "openai", "https://api.siliconflow.cn/v1", "TeleAI/TeleSpeechASR"),
        ("Custom OpenAI-Compatible", "custom", "custom", "openai", "", ""),
    ]

    init(settings: AppSettings, savedKeys: [String: String]) {
        self.draftKeys = savedKeys
        self.draftBaseUrls = settings.provider_base_urls
        self.verifiedModels = settings.verified_providers
        self.activeSlot = providerVaultSlot(provider: settings.api_provider, baseUrl: settings.api_base_url)
        if !settings.api_base_url.isEmpty {
            self.draftBaseUrls[self.activeSlot] = settings.api_base_url
        }

        let w: CGFloat = 500
        let h: CGFloat = 418
        panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "Cloud ASR API Vault"
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false

        let glassPair = makeLiquidGlassBackdrop(frame: NSRect(x: 0, y: 0, width: w, height: h), cornerRadius: 20)
        panel.contentView = glassPair.root
        let vib = glassPair.content

        let titleLbl = NSTextField(labelWithString: "External Cloud ASR APIs")
        titleLbl.font = NSFont.systemFont(ofSize: 15.5, weight: .bold)
        titleLbl.textColor = INK_PRIMARY
        titleLbl.frame = NSRect(x: 20, y: h - 50, width: w - 40, height: 20)
        titleLbl.autoresizingMask = [.minYMargin]
        vib.addSubview(titleLbl)

        let subLbl = NSTextField(labelWithString: "Saved keys per provider (teal = ready & verified · amber = saved, untested · red = failed).")
        subLbl.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subLbl.textColor = INK_SECONDARY
        subLbl.frame = NSRect(x: 20, y: h - 68, width: w - 40, height: 15)
        subLbl.autoresizingMask = [.minYMargin]
        vib.addSubview(subLbl)

        func makeRowLabel(_ text: String, y: CGFloat) -> NSTextField {
            let l = NSTextField(labelWithString: text)
            l.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
            l.textColor = INK_SECONDARY
            l.frame = NSRect(x: 20, y: y + 3, width: 88, height: 16)
            vib.addSubview(l)
            return l
        }

        let fieldX: CGFloat = 112
        let fieldW: CGFloat = w - fieldX - 20

        let presetLbl = makeRowLabel("Model Preset", y: h - 178)
        presetLbl.autoresizingMask = [.minYMargin]
        presetPopup = NSPopUpButton(frame: NSRect(x: fieldX, y: h - 178, width: fieldW, height: 26), pullsDown: false)
        presetPopup.autoresizingMask = [.minYMargin]

        formatLbl = makeRowLabel("API Format", y: h - 212)
        providerSeg = NSSegmentedControl(labels: ["Audio API", "Gemini", "Chat Audio"], trackingMode: .selectOne, target: nil, action: nil)
        providerSeg.frame = NSRect(x: fieldX, y: h - 212, width: fieldW, height: 24)
        providerSeg.setWidth((fieldW - 6) / 3, forSegment: 0)
        providerSeg.setWidth((fieldW - 6) / 3, forSegment: 1)
        providerSeg.setWidth((fieldW - 6) / 3, forSegment: 2)

        baseUrlLbl = makeRowLabel("Base URL", y: h - 212)
        baseUrlField = NSTextField(frame: NSRect(x: fieldX, y: h - 212, width: fieldW, height: 22))
        baseUrlField.placeholderString = "https://api.groq.com/openai/v1"
        baseUrlField.stringValue = settings.api_base_url

        modelLbl = makeRowLabel("Model ID", y: h - 244)
        modelField = NSTextField(frame: NSRect(x: fieldX, y: h - 244, width: fieldW, height: 22))
        modelField.placeholderString = "whisper-large-v3-turbo or gemini-2.5-flash"
        modelField.stringValue = settings.api_model

        apiKeyLbl = makeRowLabel("API Key", y: h - 276)
        apiKeyField = NSSecureTextField(frame: NSRect(x: fieldX, y: h - 276, width: fieldW, height: 22))
        apiKeyField.placeholderString = "Paste API key for this provider (⌘V works)"
        apiKeyField.stringValue = savedKeys[activeSlot] ?? ""

        keyBadgeLbl = NSTextField(labelWithString: "")
        keyBadgeLbl.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        keyBadgeLbl.lineBreakMode = .byTruncatingTail
        keyBadgeLbl.frame = NSRect(x: fieldX, y: h - 296, width: fieldW, height: 14)

        langLbl = makeRowLabel("Language", y: h - 326)
        langField = NSTextField(frame: NSRect(x: fieldX, y: h - 326, width: fieldW, height: 22))
        langField.placeholderString = "auto (recommended for EN + ZH + all languages)"
        langField.stringValue = settings.api_language.isEmpty ? "auto" : settings.api_language

        statusLbl = NSTextField(labelWithString: "Keys stored locally in ~/Siphon/.api_keys.json (chmod 600)")
        statusLbl.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        statusLbl.textColor = INK_SECONDARY
        statusLbl.lineBreakMode = .byTruncatingTail
        statusLbl.frame = NSRect(x: 20, y: 50, width: w - 40, height: 16)

        super.init()

        panel.delegate = self
        apiKeyField.delegate = self

        for (slot, _) in verifiedModels where !(draftKeys[slot] ?? "").isEmpty {
            testStates[slot] = .connected
        }

        // Provider Quick-Switch Vault Grid (2 crisp rows: 4 pills + 3 pills with official brand icons + corner status dot)
        let gridW = w - 40
        let cols = 4
        let hGap: CGFloat = 6
        let vGap: CGFloat = 6
        let pillH: CGFloat = 28
        let pillW = (gridW - hGap * CGFloat(cols - 1)) / CGFloat(cols)
        let row1Y = h - 106
        let row2Y = row1Y - pillH - vGap

        for (i, item) in providerSlots.enumerated() {
            let row = i / cols
            let col = i % cols
            let y = (row == 0) ? row1Y : row2Y
            let x = 20 + CGFloat(col) * (pillW + hGap)
            let pill = ProviderVaultPill(
                frame: NSRect(x: x, y: y, width: pillW, height: pillH),
                slot: item.slot,
                title: item.label
            )
            pill.autoresizingMask = [.minYMargin]
            pill.onClick = { [weak self] in
                self?.switchToProviderSlot(item.slot)
            }
            vib.addSubview(pill)
            providerPills.append(pill)
        }

        rebuildPresetMenu(selectingModel: settings.api_model)
        presetPopup.target = self
        presetPopup.action = #selector(handlePresetChange)
        providerSeg.selectedSegment = settings.api_provider == "gemini" ? 1 : (settings.api_provider == "chat_audio" ? 2 : 0)

        vib.addSubview(presetPopup)
        vib.addSubview(providerSeg)
        vib.addSubview(baseUrlField)
        vib.addSubview(modelField)
        vib.addSubview(apiKeyField)
        vib.addSubview(keyBadgeLbl)
        vib.addSubview(langField)
        vib.addSubview(statusLbl)

        let testBtn = NSButton(title: "Test", target: self, action: #selector(handleTest))
        testBtn.bezelStyle = .rounded
        testBtn.frame = NSRect(x: 20, y: 14, width: 68, height: 26)
        vib.addSubview(testBtn)

        let testAllBtn = NSButton(title: "Test All", target: self, action: #selector(handleTestAll))
        testAllBtn.bezelStyle = .rounded
        testAllBtn.toolTip = "Verify every provider that has a saved API key"
        testAllBtn.frame = NSRect(x: 94, y: 14, width: 82, height: 26)
        vib.addSubview(testAllBtn)

        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(handleCancel))
        cancelBtn.bezelStyle = .rounded
        cancelBtn.frame = NSRect(x: w - 188, y: 14, width: 76, height: 26)
        vib.addSubview(cancelBtn)

        let saveBtn = NSButton(title: "Save", target: self, action: #selector(handleSave))
        saveBtn.bezelStyle = .rounded
        saveBtn.keyEquivalent = "\r"
        saveBtn.frame = NSRect(x: w - 104, y: 14, width: 84, height: 26)
        vib.addSubview(saveBtn)

        relayoutFormRows()
        refreshVaultIndicators()
    }

    /// Shows the technical API Format picker ONLY for Custom endpoints; auto-detects silently for all built-in providers.
    private func relayoutFormRows() {
        let isCustom = (activeSlot == "custom")
        let targetH: CGFloat = isCustom ? 450 : 418
        var frame = panel.frame
        if abs(frame.size.height - targetH) > 1 {
            let delta = targetH - frame.size.height
            frame.origin.y -= delta
            frame.size.height = targetH
            panel.setFrame(frame, display: true, animate: false)
        }
        let h = targetH
        formatLbl.isHidden = !isCustom
        providerSeg.isHidden = !isCustom

        // Anchor top section relative to top of panel
        var y = h - 212
        if isCustom {
            formatLbl.frame.origin.y = y + 3
            providerSeg.frame.origin.y = y
            y -= 34
        }
        baseUrlLbl.frame.origin.y = y + 3
        baseUrlField.frame.origin.y = y
        y -= 32
        modelLbl.frame.origin.y = y + 3
        modelField.frame.origin.y = y
        y -= 32
        apiKeyLbl.frame.origin.y = y + 3
        apiKeyField.frame.origin.y = y
        keyBadgeLbl.frame.origin.y = y - 20
        y -= 50
        langLbl.frame.origin.y = y + 3
        langField.frame.origin.y = y
    }

    func show(relativeTo parent: NSWindow?) {
        if let parent = parent {
            let pf = parent.frame
            let x = pf.midX - panel.frame.width / 2
            let y = pf.midY - panel.frame.height / 2
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            panel.center()
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func selectedProviderString() -> String {
        // Automatically recognize wire protocol for all built-in providers; allow manual override only on Custom
        if activeSlot != "custom" {
            if let match = presets.first(where: { $0.slot == activeSlot }) {
                return match.provider
            }
        }
        switch providerSeg.selectedSegment {
        case 1: return "gemini"
        case 2: return "chat_audio"
        default: return "openai"
        }
    }

    private func commitCurrentDrafts() {
        let newVal = apiKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldVal = (draftKeys[activeSlot] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if newVal.isEmpty {
            draftKeys.removeValue(forKey: activeSlot)
        } else {
            draftKeys[activeSlot] = newVal
        }
        if newVal != oldVal {
            testStates[activeSlot] = .unknown
            verifiedModels.removeValue(forKey: activeSlot)
        }
        let baseVal = baseUrlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !baseVal.isEmpty {
            draftBaseUrls[activeSlot] = baseVal
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        if let tf = obj.object as? NSTextField, tf === apiKeyField {
            commitCurrentDrafts()
            refreshVaultIndicators()
        }
    }

    private func switchToProviderSlot(_ newSlot: String) {
        commitCurrentDrafts()
        activeSlot = newSlot
        relayoutFormRows()
        rebuildPresetMenu(selectingModel: nil)
        if let first = visiblePresets.first {
            providerSeg.selectedSegment = first.provider == "gemini" ? 1 : (first.provider == "chat_audio" ? 2 : 0)
            let savedBase = draftBaseUrls[newSlot] ?? ""
            baseUrlField.stringValue = !savedBase.isEmpty ? savedBase : first.baseUrl
            modelField.stringValue = first.model
        }
        apiKeyField.stringValue = draftKeys[activeSlot] ?? ""
        refreshVaultIndicators()
    }

    @objc private func handlePresetChange() {
        commitCurrentDrafts()
        let idx = presetPopup.indexOfSelectedItem
        guard idx >= 0 && idx < visiblePresets.count else { return }
        let p = visiblePresets[idx]
        providerSeg.selectedSegment = p.provider == "gemini" ? 1 : (p.provider == "chat_audio" ? 2 : 0)
        let savedBase = draftBaseUrls[p.slot] ?? ""
        if !savedBase.isEmpty {
            baseUrlField.stringValue = savedBase
        } else if !p.baseUrl.isEmpty {
            baseUrlField.stringValue = p.baseUrl
        }
        if !p.model.isEmpty { modelField.stringValue = p.model }
        if langField.stringValue.trimmingCharacters(in: .whitespaces).isEmpty || langField.stringValue == "zh" {
            langField.stringValue = "auto"
        }
        refreshVaultIndicators()
    }

    private func rebuildPresetMenu(selectingModel targetModel: String?) {
        visiblePresets = presets.filter { $0.slot == activeSlot }
        presetPopup.removeAllItems()
        for p in visiblePresets {
            presetPopup.addItem(withTitle: p.name)
            if let item = presetPopup.lastItem {
                item.image = providerBrandIcon(forSlot: p.iconSlot, size: 15)
            }
        }
        if let tm = targetModel, let idx = visiblePresets.firstIndex(where: { $0.model == tm }) {
            presetPopup.selectItem(at: idx)
        } else if !visiblePresets.isEmpty {
            presetPopup.selectItem(at: 0)
        }
    }

    private func refreshVaultIndicators() {
        for pill in providerPills {
            let hasK = !(draftKeys[pill.slot] ?? "").isEmpty
            let st = hasK ? (testStates[pill.slot] ?? .unknown) : .unknown
            pill.isSelectedSlot = (pill.slot == activeSlot)
            pill.hasKey = hasK
            pill.testState = st
            let pName = providerDisplayName(pill.slot)
            switch st {
            case .connected where hasK:
                let vm = verifiedModels[pill.slot] ?? ""
                pill.toolTip = vm.isEmpty ? "\(pName): Key saved & verified ✓" : "\(pName): Verified ✓ (\(vm))"
            case .failed(let msg) where hasK:
                pill.toolTip = "\(pName): Test failed — \(msg)"
            default:
                pill.toolTip = hasK ? "\(pName): Key saved (click Test to verify)" : "\(pName): No key saved yet"
            }
        }

        let pName = providerDisplayName(activeSlot)
        let curKey = (draftKeys[activeSlot] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if curKey.isEmpty {
            keyBadgeLbl.stringValue = "No key saved for \(pName) yet"
            keyBadgeLbl.textColor = INK_TERTIARY
        } else {
            let masked = maskAPIKey(curKey)
            switch testStates[activeSlot] ?? .unknown {
            case .connected:
                keyBadgeLbl.stringValue = "\(pName) key (\(masked)) · Verified ✓"
                keyBadgeLbl.textColor = ACCENT_TEAL
            case .failed(let err):
                keyBadgeLbl.stringValue = "\(pName) key (\(masked)) · Failed: \(err)"
                keyBadgeLbl.textColor = .systemRed
            case .testing:
                keyBadgeLbl.stringValue = "\(pName) key (\(masked)) · Testing…"
                keyBadgeLbl.textColor = ACCENT_GOLD
            case .unknown:
                keyBadgeLbl.stringValue = "\(pName) key (\(masked)) · Saved — click Test to verify"
                keyBadgeLbl.textColor = ACCENT_GOLD
            }
        }

        let savedNames = providerSlots
            .filter { !(draftKeys[$0.slot] ?? "").isEmpty }
            .map { s -> String in
                if case .connected = (testStates[s.slot] ?? .unknown) { return "\(s.label) ✓" }
                return "\(s.label) •"
            }
        if statusLbl.stringValue.hasPrefix("Keys stored") || statusLbl.stringValue.hasPrefix("Saved vault") {
            if savedNames.isEmpty {
                statusLbl.stringValue = "Keys stored locally in ~/Siphon/.api_keys.json (chmod 600)"
                statusLbl.textColor = INK_SECONDARY
            } else {
                statusLbl.stringValue = "Saved vault (\(savedNames.count)): \(savedNames.joined(separator: "  ·  "))"
                statusLbl.textColor = INK_SECONDARY
            }
        }
    }

    private func parseAPIErrorMessage(from data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "" }
        if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if let errDict = json["error"] as? [String: Any], let msg = errDict["message"] as? String, !msg.isEmpty {
                return msg
            }
            if let msg = json["message"] as? String, !msg.isEmpty { return msg }
            if let errStr = json["error"] as? String, !errStr.isEmpty { return errStr }
        }
        return ""
    }

    private func runProviderProbe(
        slot: String,
        provider: String,
        base: String,
        model: String,
        key: String,
        completion: @escaping (Bool, Int, String) -> Void
    ) {
        let cleanBase = base.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let testURLStr: String
        if provider == "gemini" {
            let m = model.isEmpty ? "gemini-2.5-flash" : model
            testURLStr = "\(cleanBase)/v1beta/models/\(m)"
        } else {
            let stripped = cleanBase
                .replacingOccurrences(of: "/audio/transcriptions", with: "")
                .replacingOccurrences(of: "/chat/completions", with: "")
            testURLStr = "\(stripped)/models"
        }

        guard let url = URL(string: testURLStr) else {
            completion(false, 0, "Invalid Base URL")
            return
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 12
        if provider == "gemini" {
            req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        } else {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            if let err = err {
                completion(false, 0, err.localizedDescription)
                return
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code >= 200 && code < 300 {
                completion(true, code, "OK")
            } else {
                let apiMsg = self?.parseAPIErrorMessage(from: data) ?? ""
                let summary = apiMsg.isEmpty ? "HTTP \(code)" : "HTTP \(code): \(apiMsg)"
                completion(false, code, summary)
            }
        }.resume()
    }

    @objc private func handleTest() {
        commitCurrentDrafts()
        let provider = selectedProviderString()
        let base = baseUrlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let slot = providerVaultSlot(provider: provider, baseUrl: base)
        activeSlot = slot
        let pName = providerDisplayName(slot)

        guard !base.isEmpty, !key.isEmpty else {
            statusLbl.stringValue = "Enter both Base URL and \(pName) API Key first."
            statusLbl.textColor = .systemOrange
            return
        }

        testStates[slot] = .testing
        statusLbl.stringValue = "Testing \(pName) (\(model))…"
        statusLbl.textColor = INK_SECONDARY
        refreshVaultIndicators()

        runProviderProbe(slot: slot, provider: provider, base: base, model: model, key: key) { [weak self] ok, code, detail in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if ok {
                    self.testStates[slot] = .connected
                    self.verifiedModels[slot] = model
                    self.statusLbl.stringValue = "✓ \(pName) (\(model)) connected — HTTP \(code)!"
                    self.statusLbl.textColor = ACCENT_TEAL
                } else {
                    self.testStates[slot] = .failed(detail)
                    self.verifiedModels.removeValue(forKey: slot)
                    self.statusLbl.stringValue = "✗ \(pName) failed — \(detail)"
                    self.statusLbl.textColor = .systemRed
                }
                self.refreshVaultIndicators()
            }
        }
    }

    @objc private func handleTestAll() {
        commitCurrentDrafts()
        let toTest = providerSlots.filter { !(draftKeys[$0.slot] ?? "").isEmpty }
        guard !toTest.isEmpty else {
            statusLbl.stringValue = "No saved provider keys to test yet."
            statusLbl.textColor = .systemOrange
            return
        }

        for item in toTest {
            testStates[item.slot] = .testing
        }
        statusLbl.stringValue = "Testing \(toTest.count) saved provider\(toTest.count == 1 ? "" : "s")…"
        statusLbl.textColor = INK_SECONDARY
        refreshVaultIndicators()

        let group = DispatchGroup()
        let lock = NSLock()
        var results: [(String, Bool)] = []

        for item in toTest {
            guard let key = draftKeys[item.slot], !key.isEmpty else { continue }
            guard let p = presets.first(where: { $0.slot == item.slot }) else { continue }
            let useProvider = (item.slot == activeSlot) ? selectedProviderString() : p.provider
            let savedBase = draftBaseUrls[item.slot] ?? ""
            let useBase = (item.slot == activeSlot && !baseUrlField.stringValue.isEmpty)
                ? baseUrlField.stringValue
                : (!savedBase.isEmpty ? savedBase : p.baseUrl)
            let useModel = (item.slot == activeSlot && !modelField.stringValue.isEmpty) ? modelField.stringValue : p.model
            guard !useBase.isEmpty else { continue }

            group.enter()
            runProviderProbe(slot: item.slot, provider: useProvider, base: useBase, model: useModel, key: key) { [weak self] ok, _, detail in
                lock.lock()
                results.append((item.label, ok))
                lock.unlock()
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if ok {
                        self.testStates[item.slot] = .connected
                        self.verifiedModels[item.slot] = useModel
                    } else {
                        self.testStates[item.slot] = .failed(detail)
                        self.verifiedModels.removeValue(forKey: item.slot)
                    }
                    self.refreshVaultIndicators()
                }
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            let passed = results.filter { $0.1 }.count
            let summary = results.map { "\($0.0) \($0.1 ? "✓" : "✗")" }.joined(separator: " · ")
            self.statusLbl.stringValue = "Verified \(passed)/\(results.count): \(summary)"
            self.statusLbl.textColor = (passed == results.count) ? ACCENT_TEAL : .systemOrange
            self.refreshVaultIndicators()
        }
    }

    @objc private func handleCancel() {
        panel.orderOut(nil)
    }

    @objc private func handleSave() {
        commitCurrentDrafts()
        let provider = selectedProviderString()
        let base = baseUrlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let lang = langField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave?(provider, base, model, draftKeys, verifiedModels, draftBaseUrls, lang.isEmpty ? "auto" : lang)
        panel.orderOut(nil)
    }
}

// MARK: - Dynamic Probed Link Model

struct ProbedResolution {
    let id: String
    let label: String
    let fps: Int
    let isHDR: Bool
    let estBytes: Int64
}

struct ProbedAudioLang {
    let code: String
    let label: String
    let section: String
    let isOriginal: Bool
    let hasOfficialCC: Bool
    let hasAutoCC: Bool
    let useAutoCC: Bool
}

struct ProbedLinkInfo {
    let sourceInput: String
    let platform: String
    let mediaType: String
    let title: String
    let author: String
    let durationSec: Int
    let maxFPS: Int
    let isHDR: Bool
    let chapterCount: Int
    let imageCount: Int
    let hashtagCount: Int
    let officialCCCount: Int
    let autoCCCount: Int
    let resolutions: [ProbedResolution]
    let audioLangs: [ProbedAudioLang]
}

// MARK: - Concurrent Multi-Download Job Model & Compact Transfer Card

func compactDisplayTitle(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "Preparing download…" }
    if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
        let low = trimmed.lowercased()
        if low.contains("youtu") { return "YouTube video…" }
        if low.contains("bilibili") || low.contains("b23.tv") { return "Bilibili video…" }
        if low.contains("douyin") { return "Douyin post…" }
        if low.contains("xiaohongshu") || low.contains("rednote") || low.contains("xhslink") { return "RedNote post…" }
        if low.contains("instagram") || low.contains("instagr.am") { return "Instagram post…" }
        if low.contains("x.com") || low.contains("twitter.com") { return "X post…" }
        return "Resolving link…"
    }
    // Strip trailing SEO pipe suffixes (" | English Subtitles | 2026") while keeping the core recognizable title
    for sep in [" | ", " ｜ ", "|", "｜"] {
        if let range = trimmed.range(of: sep) {
            let prefix = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if prefix.count >= 10 {
                return prefix
            }
        }
    }
    return trimmed
}

enum LinkJobStatusKind {
    case active
    case transcribing
    case done
    case failed
}

class LinkDownloadJob {
    let id: String = UUID().uuidString
    let sourceInput: String
    let qualityId: String
    let qualityTag: String
    let andTranscribe: Bool

    var fullTitle: String
    var statusKind: LinkJobStatusKind = .active
    var statusText: String = "Resolving…"
    var progress: Int = 2
    var speedText: String = ""
    var metaLine: String = ""
    var revealPath: String = ""
    var errorMessage: String = ""

    var process: Process?
    var isPaused: Bool = false
    var isCancelled: Bool = false

    init(sourceInput: String, qualityId: String, qualityTag: String, andTranscribe: Bool, initialTitle: String) {
        self.sourceInput = sourceInput
        self.qualityId = qualityId
        self.qualityTag = qualityTag
        self.andTranscribe = andTranscribe
        self.fullTitle = initialTitle
    }
}

class LinkTransferRowView: NSView {
    private let titleLbl = NSTextField(labelWithString: "")
    private let subLbl = NSTextField(labelWithString: "")
    private let pauseBtn: CompactPillButton
    private let stopBtn: CompactPillButton
    private let revealBtn: CompactPillButton
    private let dismissBtn: NSButton

    private var progressFraction: CGFloat? = nil
    private var progressTint: NSColor = ACCENT_TEAL

    var onTogglePause: (() -> Void)?
    var onStop: (() -> Void)?
    var onReveal: (() -> Void)?
    var onDismiss: (() -> Void)?

    override init(frame: NSRect) {
        let w = frame.width
        pauseBtn = CompactPillButton(
            frame: NSRect(x: w - 10 - 22 - 5 - 22, y: 12, width: 22, height: 22),
            symbol: "pause.fill",
            title: "",
            tooltip: "Pause download",
            accent: ACCENT_GOLD
        )
        pauseBtn.layer?.cornerRadius = 11

        stopBtn = CompactPillButton(
            frame: NSRect(x: w - 10 - 22, y: 12, width: 22, height: 22),
            symbol: "stop.fill",
            title: "",
            tooltip: "Stop download and discard temp files",
            accent: .systemRed
        )
        stopBtn.layer?.cornerRadius = 11

        revealBtn = CompactPillButton(
            frame: NSRect(x: w - 26 - 62, y: 12, width: 62, height: 22),
            symbol: "folder",
            title: "Reveal",
            tooltip: "Show downloaded folder in Finder",
            accent: ACCENT_TEAL
        )

        dismissBtn = NSButton(frame: NSRect(x: w - 22, y: 15, width: 16, height: 16))
        dismissBtn.bezelStyle = .inline
        dismissBtn.isBordered = false
        dismissBtn.image = sfImage("xmark", pointSize: 9, weight: .semibold)
        dismissBtn.contentTintColor = INK_SECONDARY
        dismissBtn.toolTip = "Dismiss from list (keeps files on disk)"

        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10

        titleLbl.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        titleLbl.textColor = INK_PRIMARY
        titleLbl.lineBreakMode = .byTruncatingTail
        titleLbl.frame = NSRect(x: 10, y: 25, width: w - 68, height: 15)
        addSubview(titleLbl)

        subLbl.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        subLbl.textColor = ACCENT_TEAL
        subLbl.lineBreakMode = .byTruncatingTail
        subLbl.frame = NSRect(x: 10, y: 10, width: w - 68, height: 13)
        addSubview(subLbl)

        pauseBtn.onClick = { [weak self] in self?.onTogglePause?() }
        stopBtn.onClick = { [weak self] in self?.onStop?() }
        revealBtn.onClick = { [weak self] in self?.onReveal?() }
        dismissBtn.target = self
        dismissBtn.action = #selector(handleDismissClick)

        addSubview(pauseBtn)
        addSubview(stopBtn)
        addSubview(revealBtn)
        addSubview(dismissBtn)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func handleDismissClick() {
        onDismiss?()
    }

    func apply(job: LinkDownloadJob) {
        let w = bounds.width
        titleLbl.stringValue = compactDisplayTitle(job.fullTitle)

        switch job.statusKind {
        case .active:
            pauseBtn.isHidden = false
            stopBtn.isHidden = false
            revealBtn.isHidden = true
            dismissBtn.isHidden = true
            titleLbl.frame.size.width = w - 70
            subLbl.frame.size.width = w - 70

            let pct = max(1, min(100, job.progress))
            progressFraction = CGFloat(pct) / 100.0
            if job.isPaused {
                progressTint = ACCENT_GOLD
                pauseBtn.updateAppearance(symbol: "play.fill", title: "", accent: ACCENT_TEAL)
                pauseBtn.toolTip = "Resume download"
                subLbl.stringValue = job.qualityTag.isEmpty ? "Paused · \(pct)%" : "\(job.qualityTag) · Paused · \(pct)%"
                subLbl.textColor = ACCENT_GOLD
            } else {
                progressTint = ACCENT_TEAL
                pauseBtn.updateAppearance(symbol: "pause.fill", title: "", accent: ACCENT_GOLD)
                pauseBtn.toolTip = "Pause download"
                var parts: [String] = []
                if !job.qualityTag.isEmpty { parts.append(job.qualityTag) }
                if job.statusText == "Resolving…" || job.statusText == "Fetching…" {
                    parts.append(job.statusText)
                } else if job.statusText == "Merging…" {
                    parts.append("Merging · \(pct)%")
                } else if job.statusText == "Captions…" {
                    parts.append("Captions…")
                } else {
                    parts.append("\(pct)%")
                    if !job.speedText.isEmpty { parts.append(job.speedText) }
                }
                subLbl.stringValue = parts.joined(separator: " · ")
                subLbl.textColor = ACCENT_TEAL
            }
            toolTip = "\(job.fullTitle)\n\(subLbl.stringValue)"

        case .transcribing:
            pauseBtn.isHidden = true
            stopBtn.isHidden = true
            revealBtn.isHidden = true
            dismissBtn.isHidden = true
            titleLbl.frame.size.width = w - 20
            subLbl.frame.size.width = w - 20
            progressFraction = 1.0
            progressTint = ACCENT_GOLD
            subLbl.stringValue = job.statusText.isEmpty ? "Transcribing…" : job.statusText
            subLbl.textColor = ACCENT_GOLD
            toolTip = "\(job.fullTitle)\n\(subLbl.stringValue)"

        case .done:
            pauseBtn.isHidden = true
            stopBtn.isHidden = true
            revealBtn.isHidden = false
            dismissBtn.isHidden = false
            titleLbl.frame.size.width = w - 98
            subLbl.frame.size.width = w - 98
            progressFraction = nil
            subLbl.stringValue = job.metaLine
            subLbl.textColor = INK_SECONDARY
            toolTip = "\(job.fullTitle)\n\(job.metaLine)"

        case .failed:
            pauseBtn.isHidden = true
            stopBtn.isHidden = true
            revealBtn.isHidden = true
            dismissBtn.isHidden = false
            titleLbl.frame.size.width = w - 34
            subLbl.frame.size.width = w - 34
            progressFraction = nil
            subLbl.stringValue = job.errorMessage
            subLbl.textColor = .systemRed
            toolTip = "\(job.fullTitle)\n\(job.errorMessage)"
        }

        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        SURFACE_FILL.setFill()
        path.fill()
        SURFACE_OUTER_HAIRLINE.setStroke()
        path.lineWidth = 1.0
        path.stroke()
        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), xRadius: 9, yRadius: 9)
        SURFACE_SPECULAR.withAlphaComponent(0.32).setStroke()
        inner.lineWidth = 0.75
        inner.stroke()

        if let frac = progressFraction {
            let trackRect = NSRect(x: 10, y: 2.5, width: bounds.width - 20, height: 2.5)
            NSColor.labelColor.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: trackRect, xRadius: 1.25, yRadius: 1.25).fill()

            let barW = (bounds.width - 20) * min(1.0, max(0.03, frac))
            let barRect = NSRect(x: 10, y: 2.5, width: barW, height: 2.5)
            progressTint.withAlphaComponent(0.90).setFill()
            NSBezierPath(roundedRect: barRect, xRadius: 1.25, yRadius: 1.25).fill()
        }
    }
}

// MARK: - AppDelegate

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate {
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
    var mModelAPI: NSMenuItem!
    var mLangEN: NSMenuItem!
    var mLangZH: NSMenuItem!
    var mLangOrig: NSMenuItem!
    var mResBest: NSMenuItem!
    var mRes1080: NSMenuItem!
    var mRes720: NSMenuItem!
    var mRes480: NSMenuItem!
    var mAnimWave: NSMenuItem!
    var mAnimDot: NSMenuItem!
    var mSrt: NSMenuItem!
    var mCopy: NSMenuItem!

    // Minimal Frosted Control Center Window
    var window: NSWindow!
    var apiConfigPanel: APIConfigPanel?
    var statusLbl: NSTextField!
    var powerPill: PowerPillButton!
    var tabSeg: NSSegmentedControl!
    var controlView: NSView!
    var linkView: NSView!
    var feedView: NSView!
    var captureTile: GlassTileButton!
    var autoTile: GlassTileButton!
    var engineBar: EngineBarControl!
    var srtPill: IconPillToggle!
    var copyPill: IconPillToggle!
    var animPill: IconPillToggle!
    var folderRow: FolderRowView!

    // Universal Link Paste UI (Phase 2: Douyin · XHS · Bilibili · YouTube with dynamic probing + parallel downloads)
    var linkTextField: NSTextField!
    var linkQualityPopup: NSPopUpButton!
    var linkLangPopup: NSPopUpButton!
    var saveLinkBtn: CompactPillButton!
    var asrLinkBtn: CompactPillButton!
    var linkStatusLbl: NSTextField!
    var linkJobsScroll: NSScrollView!
    var linkJobsDocView: FlippedDocumentView!
    var linkJobs: [LinkDownloadJob] = []
    var linkRowViews: [String: LinkTransferRowView] = [:]
    var linkDownloadPaused = false
    var probedLink: ProbedLinkInfo?
    var probeDebounceTimer: Timer?
    var probeProcess: Process?
    var probeSeq: Int = 0
    var activeResolutionChoices: [(id: String, label: String)] = []
    var activeLangChoices: [(code: String, label: String, hasOfficialCC: Bool, useAutoCC: Bool)] = []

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
    var activeTransferLabel: String?
    var activeTransferProgress: CGFloat?
    var lastStatus = "Idle"
    var seenFiles: Set<String> = []
    var pollTimer: Timer?
    var watchTimer: DispatchSourceTimer?
    let workerQueue = DispatchQueue(label: "local.chinesesocial.siphon.worker", qos: .userInitiated)
    let wxQueue = DispatchQueue(label: "local.chinesesocial.siphon.wx", qos: .userInitiated)
    let downloadQueue = DispatchQueue(label: "local.toolbox.siphon.download", qos: .userInitiated, attributes: .concurrent)

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        let fm = FileManager.default
        try? fm.createDirectory(at: INBOX_URL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: LOGS_URL, withIntermediateDirectories: true)

        loadSettings()
        try? fm.createDirectory(at: outputRootURL(), withIntermediateDirectories: true)
        saveSettings() // Persist default unified output folder on first launch
        syncWxConfigAndHook()
        seedSeenFiles()

        feedServer.onFeedReceived = { [weak self] video in
            DispatchQueue.main.async {
                self?.ingestCapturedVideo(video)
            }
        }
        feedServer.start()

        buildMainMenu()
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
        stopAllLinkDownloads(silent: true)
        cancelActiveProbe()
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

    /// Unified user output root (default: ~/Downloads/Siphon).
    /// Each video or photo post gets its own clean bundle folder: <OutputRoot>/<Title>/
    /// containing media (.mp4 or 01.jpg..), post.md (title + caption + #hashtags), metadata.json, & transcript.txt/.srt/.vtt.
    func outputRootURL() -> URL {
        let raw = settings.download_dir.isEmpty ? defaultDownloadDirPath() : settings.download_dir
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
    }

    func sanitizeFolderName(_ raw: String, fallback: String = "post") -> String {
        let bad = CharacterSet(charactersIn: "\\/:*?\"<>|\r\n\t")
        let pieces = raw.components(separatedBy: bad).joined(separator: " ")
        let collapsed = pieces.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        let clipped = String(collapsed.prefix(80)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return clipped.isEmpty ? fallback : clipped
    }

    func bundleDir(forTitle title: String, fallback: String = "post") -> URL {
        let dir = outputRootURL().appendingPathComponent(sanitizeFolderName(title, fallback: fallback))
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func writeWeChatPostBundleMeta(bundleDir: URL, video: CapturedVideo) {
        try? FileManager.default.createDirectory(at: bundleDir, withIntermediateDirectories: true)
        var rawDesc = video.title
        var likes = 0
        var comments = 0
        var favs = 0
        var publishedAt = ""
        if let feed = (try? JSONSerialization.jsonObject(with: video.rawFeedJSON)) as? [String: Any] {
            let descDict = feed["objectDesc"] as? [String: Any] ?? [:]
            if let d = descDict["description"] as? String, !d.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                rawDesc = d.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            likes = (feed["likeCount"] as? NSNumber)?.intValue ?? 0
            comments = (feed["commentCount"] as? NSNumber)?.intValue ?? 0
            favs = (feed["favCount"] as? NSNumber)?.intValue ?? 0
            if let ct = (feed["createTime"] as? NSNumber)?.doubleValue, ct > 1_000_000_000 {
                let fmt = DateFormatter()
                fmt.dateFormat = "yyyy-MM-dd HH:mm"
                publishedAt = fmt.string(from: Date(timeIntervalSince1970: ct))
            }
        }

        // Extract deduplicated #hashtags from caption
        var hashtags: [String] = []
        var seenTags: Set<String> = []
        if let regex = try? NSRegularExpression(pattern: #"#([^#\s\[\]【】()（）,，。!！?？;；:：/\\|]+)"#) {
            let ns = rawDesc as NSString
            for m in regex.matches(in: rawDesc, range: NSRange(location: 0, length: ns.length)) {
                let t = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty && !seenTags.contains(t.lowercased()) {
                    seenTags.insert(t.lowercased())
                    hashtags.append("#\(t)")
                }
            }
        }

        var md = ["# \(video.title)", ""]
        if !video.author.isEmpty { md.append("- **Author:** \(video.author)") }
        md.append("- **Platform:** WeChat Channels")
        if !publishedAt.isEmpty { md.append("- **Published:** \(publishedAt)") }
        if video.durationSec > 0 { md.append("- **Duration:** \(formatDuration(video.durationSec))") }
        var statBits: [String] = []
        if likes > 0 { statBits.append("Likes: \(likes)") }
        if comments > 0 { statBits.append("Comments: \(comments)") }
        if favs > 0 { statBits.append("Favorites: \(favs)") }
        if !statBits.isEmpty { md.append("- **Stats:** \(statBits.joined(separator: " · "))") }
        if !hashtags.isEmpty { md.append("- **Hashtags:** \(hashtags.joined(separator: " "))") }
        if !rawDesc.isEmpty {
            md.append("")
            md.append("## Caption / Description")
            md.append("")
            md.append(rawDesc)
        }
        try? (md.joined(separator: "\n") + "\n").write(to: bundleDir.appendingPathComponent("post.md"), atomically: true, encoding: .utf8)

        let meta: [String: Any] = [
            "platform": "wxchannels",
            "id": video.id,
            "title": video.title,
            "author": video.author,
            "published_at": publishedAt,
            "duration_sec": video.durationSec,
            "media_type": video.isAlbum ? "images" : "video",
            "caption": rawDesc,
            "hashtags": hashtags,
            "stats": ["likes": likes, "comments": comments, "favorites": favs]
        ]
        if let jsonData = try? JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys]) {
            try? jsonData.write(to: bundleDir.appendingPathComponent("metadata.json"))
        }
    }

    func updateBundleMetadataTranscript(in bundleDir: URL, transcriptFileName: String) {
        let metaURL = bundleDir.appendingPathComponent("metadata.json")
        guard let data = try? Data(contentsOf: metaURL),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return
        }
        obj["transcript_file"] = transcriptFileName
        if let out = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
            try? out.write(to: metaURL)
        }
    }

    func findNewestTextFile(in root: URL) -> URL? {
        let fm = FileManager.default
        guard let en = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        var bestTranscript: (URL, Date)? = nil
        var bestPost: (URL, Date)? = nil
        for case let url as URL in en {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let name = url.lastPathComponent.lowercased()
            let ext = url.pathExtension.lowercased()
            let mdate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if ext == "txt" {
                if bestTranscript == nil || mdate > bestTranscript!.1 {
                    bestTranscript = (url, mdate)
                }
            } else if name == "post.md" {
                if bestPost == nil || mdate > bestPost!.1 {
                    bestPost = (url, mdate)
                }
            }
        }
        if let t = bestTranscript, let p = bestPost {
            return t.1 >= p.1 ? t.0 : p.0
        }
        return bestTranscript?.0 ?? bestPost?.0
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

        // 1. Install/update passive feed hook script with a content-hashed filename
        //    so WeChat Chromium never serves a stale cached global.js after updates.
        var activeScriptName = "global.js"
        if let bundledHook = Bundle.main.url(forResource: "siphon_feed_hook", withExtension: "js"),
           let hookData = try? Data(contentsOf: bundledHook) {
            var fnv: UInt32 = 2166136261
            for b in hookData {
                fnv ^= UInt32(b)
                fnv = fnv &* 16777619
            }
            activeScriptName = String(format: "siphon_hook_%08x.js", fnv)
            let destURL = wxDirURL.appendingPathComponent(activeScriptName)
            try? hookData.write(to: destURL)
            // Clean up older versioned hook scripts
            if let entries = try? fm.contentsOfDirectory(at: wxDirURL, includingPropertiesForKeys: nil) {
                for entry in entries where entry.lastPathComponent.hasPrefix("siphon_hook_") && entry.lastPathComponent != activeScriptName {
                    try? fm.removeItem(at: entry)
                }
            }
        }

        // 2. Sync download.dir (unified output root) & inject.globalScript in config.yaml
        let dlPath = outputRootURL().path
        try? fm.createDirectory(atPath: dlPath, withIntermediateDirectories: true)

        guard var yaml = try? String(contentsOfFile: WX_CONFIG, encoding: .utf8) else { return }
        let escapedDir = dlPath.replacingOccurrences(of: "\"", with: "\\\"")

        // Update download.dir and inject.globalScript lines cleanly
        var lines = yaml.components(separatedBy: "\n")
        var currentSection = ""
        var updatedDir = false
        var hasDefaultAction = false
        var updatedGlobalScript = false
        for i in 0..<lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if !lines[i].hasPrefix(" ") && !lines[i].hasPrefix("\t") && !trimmed.isEmpty && !trimmed.hasPrefix("#") {
                currentSection = trimmed
            } else if currentSection == "download:" {
                if trimmed.hasPrefix("dir:") {
                    lines[i] = "  dir: \"\(escapedDir)\""
                    updatedDir = true
                } else if trimmed.hasPrefix("defaultActionWhenExisting:") {
                    hasDefaultAction = true
                }
            } else if currentSection == "inject:" {
                if trimmed.hasPrefix("globalScript:") {
                    lines[i] = "  globalScript: \"\(activeScriptName)\""
                    updatedGlobalScript = true
                }
            }
        }
        if updatedDir && !hasDefaultAction {
            if let idx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("dir:") }) {
                lines.insert("  defaultActionWhenExisting: \"duplicate\"", at: idx + 1)
            }
        }
        yaml = lines.joined(separator: "\n")

        if !updatedGlobalScript {
            if !yaml.hasSuffix("\n") { yaml += "\n" }
            yaml += "\ninject:\n  globalScript: \"\(activeScriptName)\"\n"
        }

        try? yaml.write(toFile: WX_CONFIG, atomically: true, encoding: .utf8)
    }

    func currentModelRepo() -> String {
        settings.model == "0.6b" ? "Qwen/Qwen3-ASR-0.6B" : "Qwen/Qwen3-ASR-1.7B"
    }

    func seedSeenFiles() {
        let folders = [INBOX_URL, outputRootURL()]
        for folder in folders {
            guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { continue }
            for f in files {
                guard MEDIA_EXTS.contains(f.pathExtension.lowercased()) else { continue }
                seenFiles.insert(f.standardizedFileURL.path)
            }
        }
    }

    // MARK: Standard macOS Main Menu (Enables ⌘C, ⌘V, ⌘X, ⌘A, ⌘Z in all text fields)

    func buildMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Siphon")
        appMenu.addItem(withTitle: "Hide Siphon", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: "Quit Siphon", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // Edit menu (routes ⌘C / ⌘V / ⌘X / ⌘A / ⌘Z through FirstResponder)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Window menu
        let winItem = NSMenuItem()
        let winMenu = NSMenu(title: "Window")
        winMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = winMenu
        mainMenu.addItem(winItem)

        NSApp.mainMenu = mainMenu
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
        mModel17 = makeMenuItem("Qwen3-ASR 1.7B  (Local Pro)", #selector(handleModel17))
        mModel06 = makeMenuItem("Qwen3-ASR 0.6B  (Local Fast)", #selector(handleModel06))
        mModelAPI = makeMenuItem("External Cloud API", #selector(handleModelAPI))
        modelSub.addItem(mModel17)
        modelSub.addItem(mModel06)
        modelSub.addItem(mModelAPI)
        modelSub.addItem(NSMenuItem.separator())
        modelSub.addItem(makeMenuItem("Configure External API…", #selector(handleOpenAPIConfig)))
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

        let langParent = NSMenuItem(title: "Preferred Audio Track", action: nil, keyEquivalent: "")
        let langSub = NSMenu()
        mLangEN = makeMenuItem("Prefer English (Default)", #selector(handleLangEN))
        mLangZH = makeMenuItem("Prefer Chinese", #selector(handleLangZH))
        mLangOrig = makeMenuItem("Original Audio", #selector(handleLangOrig))
        langSub.addItem(mLangEN)
        langSub.addItem(mLangZH)
        langSub.addItem(mLangOrig)
        langParent.submenu = langSub

        let resParent = NSMenuItem(title: "Video Resolution", action: nil, keyEquivalent: "")
        let resSub = NSMenu()
        mResBest = makeMenuItem("Best (4K / Max)", #selector(handleResBest))
        mRes1080 = makeMenuItem("1080p HD (Default)", #selector(handleRes1080))
        mRes720 = makeMenuItem("720p HD", #selector(handleRes720))
        mRes480 = makeMenuItem("480p Compact", #selector(handleRes480))
        resSub.addItem(mResBest)
        resSub.addItem(mRes1080)
        resSub.addItem(mRes720)
        resSub.addItem(mRes480)
        resParent.submenu = resSub

        mSrt = makeMenuItem("SRT / VTT Subtitles", #selector(handleMenuSrtToggle))
        mCopy = makeMenuItem("Auto-Copy Clipboard", #selector(handleMenuCopyToggle))

        menu.addItem(mShow)
        menu.addItem(makeMenuItem("Paste Link…", #selector(handleShowLinkTab)))
        menu.addItem(mFeed)
        menu.addItem(mStatus)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(mMaster)
        menu.addItem(mWx)
        menu.addItem(mWatch)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(modelParent)
        menu.addItem(langParent)
        menu.addItem(resParent)
        menu.addItem(animParent)
        menu.addItem(mSrt)
        menu.addItem(mCopy)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeMenuItem("Transcribe File...", #selector(handlePickFile)))
        menu.addItem(makeMenuItem("Copy Latest Text", #selector(handleCopyLatest)))
        menu.addItem(makeMenuItem("Open Siphon Folder", #selector(handleOpenOutputRoot)))
        menu.addItem(makeMenuItem("Reveal Latest Post Bundle", #selector(handleOpenTranscripts)))
        menu.addItem(makeMenuItem("Change Output Folder…", #selector(handleChooseDownloadDir)))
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

        // Balanced macOS 26 Liquid Glass backdrop (matching Notification Banner legibility over dark & light apps)
        let glassPair = makeLiquidGlassBackdrop(frame: NSRect(x: 0, y: 0, width: w, height: h), cornerRadius: 22)
        window.contentView = glassPair.root
        let vib = glassPair.content

        // 1. Header Row (Logo + Siphon + Quiet Status + Power Pill)
        let headerY = h - 76
        if let appIcon = NSApp.applicationIconImage {
            let iconView = NSImageView(frame: NSRect(x: 18, y: headerY, width: 42, height: 42))
            iconView.image = appIcon
            vib.addSubview(iconView)
        }

        let nameLbl = NSTextField(labelWithString: "Siphon")
        nameLbl.font = NSFont.systemFont(ofSize: 16, weight: .bold)
        nameLbl.textColor = INK_PRIMARY
        nameLbl.frame = NSRect(x: 68, y: headerY + 19, width: 170, height: 20)
        vib.addSubview(nameLbl)

        statusLbl = NSTextField(labelWithString: "Idle")
        statusLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        statusLbl.textColor = INK_SECONDARY
        statusLbl.lineBreakMode = .byTruncatingMiddle
        statusLbl.frame = NSRect(x: 68, y: headerY + 3, width: 186, height: 16)
        vib.addSubview(statusLbl)

        powerPill = PowerPillButton(frame: NSRect(x: w - 82, y: headerY + 7, width: 64, height: 28))
        powerPill.onClick = { [weak self] in self?.handleMasterToggle() }
        vib.addSubview(powerPill)

        // 2. Native 3-Tab Switcher (Control | Link | Feed)
        let tabY = h - 114
        tabSeg = NSSegmentedControl(labels: ["Control", "Link", "Feed"], trackingMode: .selectOne, target: self, action: #selector(handleTabChange(_:)))
        tabSeg.frame = NSRect(x: 18, y: tabY, width: w - 36, height: 26)
        tabSeg.setWidth((w - 42) / 3, forSegment: 0)
        tabSeg.setWidth((w - 42) / 3, forSegment: 1)
        tabSeg.setWidth((w - 42) / 3, forSegment: 2)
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

        // Unified Engine Bar (1.7B Pro | 0.6B Fast | Cloud ⚙ — no separate gear clutter)
        let modelY = tileY - 40
        engineBar = EngineBarControl(frame: NSRect(x: 18, y: modelY, width: w - 36, height: 28))
        engineBar.toolTip = "1.7B Pro (Local) · 0.6B Fast (Local) · Cloud ⚙ (Click Cloud or gear to configure API)"
        engineBar.onSelect = { [weak self] idx in
            switch idx {
            case 0: self?.setModel("1.7b")
            case 1: self?.setModel("0.6b")
            default: self?.handleModelAPI()
            }
        }
        engineBar.onOpenCloudConfig = { [weak self] in self?.handleOpenAPIConfig() }
        controlView.addSubview(engineBar)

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

        // Unified Output Folder Row (Videos/ + Transcripts/, with Change… picker)
        let folderY = pillY - 54
        folderRow = FolderRowView(frame: NSRect(x: 18, y: folderY, width: w - 36, height: 42))
        folderRow.setPath(settings.download_dir)
        folderRow.onOpenFolder = { [weak self] in self?.handleOpenOutputRoot() }
        folderRow.onChangeFolder = { [weak self] in self?.handleChooseDownloadDir() }
        controlView.addSubview(folderRow)

        // --- TAB 1: UNIVERSAL LINK PASTE VIEW (Dynamic Per-Platform Resolution · Audio · Captions) ---
        linkView = NSView(frame: contentFrame)
        linkView.isHidden = true
        vib.addSubview(linkView)

        let linkHint = NSTextField(labelWithString: "Douyin · XHS · Bili · YT · IG")
        linkHint.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        linkHint.textColor = INK_SECONDARY
        linkHint.frame = NSRect(x: 18, y: contentH - 20, width: 200, height: 15)
        linkView.addSubview(linkHint)

        let pasteBtn = CompactPillButton(
            frame: NSRect(x: w - 114, y: contentH - 23, width: 48, height: 22),
            symbol: nil,
            title: "Paste",
            tooltip: "Paste link or share text from clipboard (auto-inspects resolutions & captions)",
            accent: ACCENT_TEAL
        )
        pasteBtn.onClick = { [weak self] in self?.handlePasteIntoLink() }
        linkView.addSubview(pasteBtn)

        let linkClearBtn = CompactPillButton(
            frame: NSRect(x: w - 62, y: contentH - 23, width: 44, height: 22),
            symbol: nil,
            title: "Clear",
            tooltip: "Clear link field",
            accent: nil
        )
        linkClearBtn.onClick = { [weak self] in self?.handleClearLinkField() }
        linkView.addSubview(linkClearBtn)

        let linkBoxCard = GlassCardView(frame: NSRect(x: 18, y: contentH - 70, width: w - 36, height: 44))
        linkBoxCard.cornerRadius = 11
        linkBoxCard.customFill = adaptiveColor(
            light: NSColor(calibratedWhite: 1.0, alpha: 0.68),
            dark:  NSColor(calibratedWhite: 0.06, alpha: 0.42)
        )
        linkView.addSubview(linkBoxCard)

        linkTextField = NSTextField(frame: NSRect(x: 8, y: 4, width: linkBoxCard.frame.width - 16, height: linkBoxCard.frame.height - 8))
        linkTextField.placeholderString = "Paste any video, photo post, or share link…"
        linkTextField.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        linkTextField.textColor = INK_PRIMARY
        linkTextField.drawsBackground = false
        linkTextField.isBezeled = false
        linkTextField.focusRingType = .none
        linkTextField.usesSingleLineMode = false
        linkTextField.cell?.wraps = true
        linkTextField.cell?.isScrollable = false
        linkTextField.lineBreakMode = .byWordWrapping
        linkTextField.delegate = self
        linkBoxCard.addSubview(linkTextField)

        // Dynamic Options Bar (auto-populated with real Resolutions + Audio/Caption Tracks on paste)
        let optY = contentH - 99
        let halfW = (w - 36 - 8) / 2
        linkQualityPopup = NSPopUpButton(frame: NSRect(x: 18, y: optY, width: halfW, height: 24), pullsDown: false)
        linkQualityPopup.controlSize = .small
        linkQualityPopup.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        linkQualityPopup.target = self
        linkQualityPopup.action = #selector(handleLinkQualitySelection)
        linkQualityPopup.toolTip = "Detected resolutions with FPS, HDR, estimated size & Audio Only (M4A)"
        linkView.addSubview(linkQualityPopup)

        linkLangPopup = NSPopUpButton(frame: NSRect(x: 18 + halfW + 8, y: optY, width: halfW, height: 24), pullsDown: false)
        linkLangPopup.controlSize = .small
        linkLangPopup.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        linkLangPopup.target = self
        linkLangPopup.action = #selector(handleLinkLangSelection)
        linkLangPopup.toolTip = "Detected audio tracks, official captions & AI auto-captions"
        linkView.addSubview(linkLangPopup)

        let actionY = contentH - 132
        saveLinkBtn = CompactPillButton(
            frame: NSRect(x: 18, y: actionY, width: halfW, height: 28),
            symbol: "arrow.down.circle",
            title: "Save Media",
            tooltip: "Save video or photos + post caption & hashtags into one folder (supports multiple parallel downloads)",
            accent: ACCENT_TEAL
        )
        saveLinkBtn.onClick = { [weak self] in self?.handleLinkAction(andTranscribe: false) }
        linkView.addSubview(saveLinkBtn)

        asrLinkBtn = CompactPillButton(
            frame: NSRect(x: 18 + halfW + 8, y: actionY, width: halfW, height: 28),
            symbol: "waveform",
            title: "Transcribe",
            tooltip: "Bundle official captions or ASR transcript + post caption & hashtags",
            accent: ACCENT_GOLD
        )
        asrLinkBtn.onClick = { [weak self] in self?.handleLinkAction(andTranscribe: true) }
        linkView.addSubview(asrLinkBtn)

        linkStatusLbl = NSTextField(labelWithString: "Paste a link — resolutions & captions auto-detect")
        linkStatusLbl.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        linkStatusLbl.textColor = INK_SECONDARY
        linkStatusLbl.lineBreakMode = .byTruncatingTail
        linkStatusLbl.frame = NSRect(x: 18, y: actionY - 18, width: w - 36, height: 14)
        linkView.addSubview(linkStatusLbl)

        // Scrollable concurrent download tray (1 card sits cleanly; 2+ cards visibly peek & scroll)
        let jobsFrame = NSRect(x: 18, y: 0, width: w - 36, height: max(54, actionY - 22))
        linkJobsScroll = NSScrollView(frame: jobsFrame)
        linkJobsScroll.drawsBackground = false
        linkJobsScroll.scrollerStyle = .overlay
        linkJobsScroll.hasVerticalScroller = true
        linkJobsScroll.autohidesScrollers = true
        linkJobsScroll.borderType = .noBorder
        linkJobsDocView = FlippedDocumentView(frame: NSRect(x: 0, y: 0, width: jobsFrame.width, height: jobsFrame.height))
        linkJobsScroll.documentView = linkJobsDocView
        linkView.addSubview(linkJobsScroll)

        resetLinkDynamicOptions()

        // --- TAB 2: CAPTURED FEED VIEW (WeChat Channels) ---
        feedView = NSView(frame: contentFrame)
        feedView.isHidden = true
        vib.addSubview(feedView)

        feedHeaderLbl = NSTextField(labelWithString: "Videos opened in WeChat appear here")
        feedHeaderLbl.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        feedHeaderLbl.textColor = INK_SECONDARY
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

        feedEmptyLbl = NSTextField(wrappingLabelWithString: "Turn Capture ON and open any video or photo post in WeChat Channels.\n\nDownload directly inside WeChat OR right here in Siphon — zero ban risk.")
        feedEmptyLbl.alignment = .center
        feedEmptyLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        feedEmptyLbl.textColor = INK_SECONDARY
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
            ("doc.on.doc", "Copy", "Copy latest transcript or post caption", false, { [weak self] in self?.handleCopyLatest() }),
            ("doc.text", "Latest", "Reveal latest saved post bundle", false, { [weak self] in self?.handleOpenTranscripts() }),
            ("folder", "Folder", "Open Siphon output folder", false, { [weak self] in self?.handleOpenOutputRoot() }),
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
        stateLock.lock()
        let initialGoal = (transcribingName != nil) ? targetProgress : (activeTransferProgress ?? 0.02)
        stateLock.unlock()
        displayProgress = min(0.04, initialGoal)
        let timer = Timer(timeInterval: 1.0 / 18.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.stateLock.lock()
            let paused = self.linkDownloadPaused && (self.transcribingName == nil)
            self.stateLock.unlock()
            if !paused {
                self.animPhase += 0.22
            }

            var goal: CGFloat
            if let pStart = self.previewStart, let pEnd = self.previewUntil, pEnd > Date() {
                let total = max(0.1, pEnd.timeIntervalSince(pStart))
                let frac = CGFloat(min(1.0, max(0.0, Date().timeIntervalSince(pStart) / total)))
                goal = frac
            } else {
                self.stateLock.lock()
                if self.transcribingName != nil {
                    goal = self.targetProgress
                } else if let tp = self.activeTransferProgress {
                    goal = tp
                } else {
                    goal = self.targetProgress
                }
                self.stateLock.unlock()
            }

            // Fluidly ease menu bar liquid level to exact synced progress (0.0...1.0)
            self.displayProgress += (goal - self.displayProgress) * 0.14
            let mode = self.settings.menu_anim_style == "dot" ? "dot" : "wave"
            if let btn = self.statusItem.button {
                btn.image = renderSiphonMenuIcon(mode: mode, phase: self.animPhase, progress: self.displayProgress)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animTimer = timer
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
        let transferLabel = activeTransferLabel
        let transferProg = activeTransferProgress
        let statusNote = lastStatus
        let liveProg = targetProgress
        stateLock.unlock()

        let isPreviewing = (previewUntil != nil && previewUntil! > Date())
        if !isPreviewing {
            previewStart = nil
            previewUntil = nil
        }
        let isBusy = (transcribing != nil) || (transferLabel != nil) || isPreviewing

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
        } else if let tLabel = transferLabel {
            let showPct = tLabel.hasPrefix("Downloading") || tLabel.hasPrefix("Paused") || tLabel == "Merging…"
            if let tp = transferProg, tp > 0.0, showPct {
                let pct = Int(round(min(100, max(1, tp * 100))))
                statusLbl.stringValue = "\(tLabel) · \(pct)%"
                mStatus.title = "\(tLabel) · \(pct)%"
            } else {
                statusLbl.stringValue = tLabel
                mStatus.title = tLabel
            }
            statusLbl.textColor = tLabel.hasPrefix("Paused") ? ACCENT_GOLD : ACCENT_TEAL
        } else if isPreviewing {
            let styleName = settings.menu_anim_style == "dot" ? "Corner Dot" : "Liquid Fill"
            let pct = Int(round(min(100, max(0, displayProgress * 100))))
            statusLbl.stringValue = settings.menu_anim_style == "dot" ? "Preview · \(styleName)" : "Preview · \(pct)%"
            statusLbl.textColor = ACCENT_GOLD
            mStatus.title = "Preview · \(styleName)"
        } else if wxOn && watchOn {
            let tag = settings.model == "api" ? "API" : settings.model.uppercased()
            statusLbl.stringValue = "Listening · \(tag)"
            statusLbl.textColor = ACCENT_TEAL
            mStatus.title = "Listening · \(tag)"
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

        let segIdx: Int = (settings.model == "api") ? 2 : (settings.model == "0.6b" ? 1 : 0)
        engineBar.selectedIndex = segIdx
        engineBar.toolTip = segIdx == 2
            ? "Active Cloud Model: \(settings.api_model) · Click Cloud ⚙ again to edit API"
            : "1.7B Pro (Local) · 0.6B Fast (Local) · Cloud ⚙ (\(settings.api_model))"
        mModel17.state = segIdx == 0 ? .on : .off
        mModel06.state = segIdx == 1 ? .on : .off
        mModelAPI.state = segIdx == 2 ? .on : .off
        mModelAPI.title = "Cloud API (\(settings.api_model))"

        srtPill.isOn = settings.srt
        mSrt.state = settings.srt ? .on : .off

        copyPill.isOn = settings.auto_copy
        mCopy.state = settings.auto_copy ? .on : .off

        let isWave = settings.menu_anim_style != "dot"
        animPill.updateContent(symbol: isWave ? "waveform" : "circle.inset.filled", text: isWave ? "Wave" : "Dot")
        mAnimWave.state = isWave ? .on : .off
        mAnimDot.state = isWave ? .off : .on

        let pref = settings.preferred_lang
        mLangEN.state = pref == "en" ? .on : .off
        mLangZH.state = pref == "zh" ? .on : .off
        mLangOrig.state = pref == "original" ? .on : .off

        let res = settings.preferred_resolution
        mResBest.state = res == "best" ? .on : .off
        mRes1080.state = res == "1080" ? .on : .off
        mRes720.state = res == "720" ? .on : .off
        mRes480.state = res == "480" ? .on : .off

        folderRow.setPath(settings.download_dir)

        let feedCount = capturedVideos.count
        tabSeg.setLabel(feedCount > 0 ? "Feed (\(feedCount))" : "Feed", forSegment: 2)
        mFeed.title = "Captured Feed (\(feedCount))"
        feedHeaderLbl.stringValue = wxOn
            ? (feedCount > 0 ? "\(feedCount) video\(feedCount == 1 ? "" : "s") captured from WeChat" : "Listening for WeChat Channels videos…")
            : (feedCount > 0 ? "\(feedCount) captured · Turn Capture ON to download" : "Turn Capture ON to capture WeChat videos")
    }

    // MARK: Actions, Universal Link Paste & Captured Feed

    @objc func handleShowPanel() { showWindow() }

    @objc func handleShowLinkTab() {
        tabSeg.selectedSegment = 1
        updateVisibleTab()
        showWindow()
        window.makeFirstResponder(linkTextField)
    }

    @objc func handleShowFeedTab() {
        tabSeg.selectedSegment = 2
        updateVisibleTab()
        showWindow()
    }

    @objc func handleTabChange(_ sender: NSSegmentedControl) {
        updateVisibleTab()
    }

    func updateVisibleTab() {
        let idx = tabSeg.selectedSegment
        controlView.isHidden = (idx != 0)
        linkView.isHidden = (idx != 1)
        feedView.isHidden = (idx != 2)
        if idx == 2 {
            rebuildFeedList()
        }
    }

    // MARK: Universal Link Paste (Douyin · Xiaohongshu · Bilibili · YouTube)

    @objc func handleLangEN() { setPreferredLang("en") }
    @objc func handleLangZH() { setPreferredLang("zh") }
    @objc func handleLangOrig() { setPreferredLang("original") }

    func cyclePreferredLang() {
        let next: String
        switch settings.preferred_lang {
        case "en": next = "zh"
        case "zh": next = "original"
        default: next = "en"
        }
        setPreferredLang(next)
    }

    func setPreferredLang(_ lang: String) {
        settings.preferred_lang = lang
        saveSettings()
        if let info = probedLink {
            applyProbedLinkInfo(info)
        } else {
            resetLinkDynamicOptions()
        }
        refreshUI()
    }

    @objc func handleResBest() { setPreferredResolution("best") }
    @objc func handleRes1080() { setPreferredResolution("1080") }
    @objc func handleRes720() { setPreferredResolution("720") }
    @objc func handleRes480() { setPreferredResolution("480") }

    func setPreferredResolution(_ res: String) {
        settings.preferred_resolution = res
        saveSettings()
        if let info = probedLink {
            applyProbedLinkInfo(info)
        } else {
            resetLinkDynamicOptions()
        }
        refreshUI()
    }

    // MARK: Dynamic Per-Platform Resolution, Audio & Caption Probing

    func controlTextDidChange(_ obj: Notification) {
        if let tf = obj.object as? NSTextField, tf === linkTextField {
            let txt = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if txt.isEmpty {
                cancelActiveProbe()
                probedLink = nil
                resetLinkDynamicOptions()
                linkStatusLbl.stringValue = "Paste a link — resolutions & captions auto-detect"
                linkStatusLbl.textColor = INK_SECONDARY
            } else if txt.contains("http") || txt.contains("www.") {
                scheduleLinkProbe(for: txt, delay: 0.45)
            }
        }
    }

    func resetLinkDynamicOptions() {
        guard linkQualityPopup != nil && linkLangPopup != nil else { return }
        activeResolutionChoices = [
            ("best", "Best (4K / Max)"),
            ("1080", "1080p HD"),
            ("720", "720p HD"),
            ("480", "480p Compact"),
            ("audio", "Audio Only (M4A)"),
        ]
        linkQualityPopup.removeAllItems()
        for (i, c) in activeResolutionChoices.enumerated() {
            if c.id == "audio" {
                linkQualityPopup.menu?.addItem(NSMenuItem.separator())
            }
            let item = NSMenuItem(title: c.label, action: nil, keyEquivalent: "")
            item.tag = i
            linkQualityPopup.menu?.addItem(item)
        }
        linkQualityPopup.isEnabled = true
        if let idx = activeResolutionChoices.firstIndex(where: { $0.id == settings.preferred_resolution }) {
            linkQualityPopup.selectItem(withTag: idx)
        } else {
            linkQualityPopup.selectItem(withTag: 1)
        }

        activeLangChoices = [
            ("en", "Audio/CC: English", false, false),
            ("zh", "Audio/CC: Chinese", false, false),
            ("original", "Audio: Original", false, false),
        ]
        linkLangPopup.removeAllItems()
        for (i, c) in activeLangChoices.enumerated() {
            let item = NSMenuItem(title: c.label, action: nil, keyEquivalent: "")
            item.tag = i
            linkLangPopup.menu?.addItem(item)
        }
        linkLangPopup.isEnabled = true
        if let idx = activeLangChoices.firstIndex(where: { $0.code == settings.preferred_lang }) {
            linkLangPopup.selectItem(withTag: idx)
        } else {
            linkLangPopup.selectItem(withTag: 0)
        }

        saveLinkBtn?.updateTitle("Save Media")
        asrLinkBtn?.updateTitle("Transcribe")
    }

    func applyProbedLinkInfo(_ info: ProbedLinkInfo) {
        probedLink = info
        if info.mediaType == "images" {
            let pWord = info.imageCount == 1 ? "1 Photo" : "\(info.imageCount) Photos"
            activeResolutionChoices = [("best", pWord)]
            linkQualityPopup.removeAllItems()
            let rItem = NSMenuItem(title: "Photos · \(pWord)", action: nil, keyEquivalent: "")
            rItem.tag = 0
            linkQualityPopup.menu?.addItem(rItem)
            linkQualityPopup.selectItem(withTag: 0)
            linkQualityPopup.isEnabled = false

            let tagHint = info.hashtagCount > 0 ? "Caption + \(info.hashtagCount) Tags" : "Post Caption"
            activeLangChoices = [("original", tagHint, false, false)]
            linkLangPopup.removeAllItems()
            let lItem = NSMenuItem(title: tagHint, action: nil, keyEquivalent: "")
            lItem.tag = 0
            linkLangPopup.menu?.addItem(lItem)
            linkLangPopup.selectItem(withTag: 0)
            linkLangPopup.isEnabled = false

            saveLinkBtn?.updateTitle("Save Photos")
            asrLinkBtn?.updateTitle("Copy Text")
            return
        }

        // Video post: populate ONLY the real available resolutions (+ FPS & estimated size) + Audio Only (M4A)
        if !info.resolutions.isEmpty {
            activeResolutionChoices = info.resolutions.map { ($0.id, $0.label) }
            linkQualityPopup.removeAllItems()
            for (i, r) in activeResolutionChoices.enumerated() {
                if r.id == "audio" && i > 0 {
                    linkQualityPopup.menu?.addItem(NSMenuItem.separator())
                }
                let item = NSMenuItem(title: r.label, action: nil, keyEquivalent: "")
                item.tag = i
                linkQualityPopup.menu?.addItem(item)
            }
            linkQualityPopup.isEnabled = activeResolutionChoices.count > 1

            // Auto-select closest match to user's saved resolution preference (ignoring "audio")
            if settings.preferred_resolution == "best" {
                linkQualityPopup.selectItem(withTag: 0)
            } else if let targetH = Int(settings.preferred_resolution) {
                if let exact = activeResolutionChoices.firstIndex(where: { Int($0.id) == targetH }) {
                    linkQualityPopup.selectItem(withTag: exact)
                } else if let under = activeResolutionChoices.firstIndex(where: {
                    if let h = Int($0.id) { return h <= targetH }
                    return false
                }) {
                    linkQualityPopup.selectItem(withTag: under)
                } else {
                    linkQualityPopup.selectItem(withTag: 0)
                }
            } else {
                linkQualityPopup.selectItem(withTag: 0)
            }
        } else {
            activeResolutionChoices = [("best", "Best Available")]
            linkQualityPopup.removeAllItems()
            let item = NSMenuItem(title: "Best Available", action: nil, keyEquivalent: "")
            item.tag = 0
            linkQualityPopup.menu?.addItem(item)
            linkQualityPopup.selectItem(withTag: 0)
            linkQualityPopup.isEnabled = false
        }

        // Populate real audio tracks, official captions, and AI auto captions with clean menu separators
        if !info.audioLangs.isEmpty {
            activeLangChoices = info.audioLangs.map { a in
                let badge: String
                if a.hasOfficialCC {
                    badge = "\(a.label) · ⚡ CC"
                } else if a.useAutoCC {
                    badge = "\(a.label) ⚡"
                } else {
                    badge = a.label
                }
                return (a.code, badge, a.hasOfficialCC, a.useAutoCC)
            }
            linkLangPopup.removeAllItems()
            var lastSection = ""
            for (i, a) in info.audioLangs.enumerated() {
                if !lastSection.isEmpty && a.section != lastSection {
                    linkLangPopup.menu?.addItem(NSMenuItem.separator())
                }
                lastSection = a.section
                let item = NSMenuItem(title: activeLangChoices[i].label, action: nil, keyEquivalent: "")
                item.tag = i
                linkLangPopup.menu?.addItem(item)
            }
            linkLangPopup.isEnabled = activeLangChoices.count > 1

            // Auto-select preferred language (prefer audio/official CC over AI Auto CC by default)
            let pref = settings.preferred_lang
            if pref == "original" {
                if let origIdx = info.audioLangs.firstIndex(where: { $0.isOriginal && !$0.useAutoCC }) {
                    linkLangPopup.selectItem(withTag: origIdx)
                } else {
                    linkLangPopup.selectItem(withTag: 0)
                }
            } else if let prefIdx = activeLangChoices.firstIndex(where: { $0.code == pref && !$0.useAutoCC }) {
                linkLangPopup.selectItem(withTag: prefIdx)
            } else if let prefIdx = activeLangChoices.firstIndex(where: { $0.code == pref }) {
                linkLangPopup.selectItem(withTag: prefIdx)
            } else {
                linkLangPopup.selectItem(withTag: 0)
            }
        } else {
            activeLangChoices = [("original", "Original Audio", false, false)]
            linkLangPopup.removeAllItems()
            let item = NSMenuItem(title: "Original Audio", action: nil, keyEquivalent: "")
            item.tag = 0
            linkLangPopup.menu?.addItem(item)
            linkLangPopup.selectItem(withTag: 0)
            linkLangPopup.isEnabled = false
        }

        updateDynamicActionButtons()
    }

    func updateDynamicActionButtons() {
        let chosenQuality = currentSelectedQuality()
        guard let info = probedLink else {
            saveLinkBtn?.updateTitle(chosenQuality == "audio" ? "Save Audio" : "Save Media")
            asrLinkBtn?.updateTitle("Transcribe")
            return
        }
        if info.mediaType == "images" {
            saveLinkBtn?.updateTitle("Save Photos")
            asrLinkBtn?.updateTitle("Copy Text")
            return
        }
        saveLinkBtn?.updateTitle(chosenQuality == "audio" ? "Save Audio" : "Save Video")
        let langTag = linkLangPopup.selectedTag()
        if langTag >= 0 && langTag < activeLangChoices.count {
            let choice = activeLangChoices[langTag]
            if choice.hasOfficialCC {
                asrLinkBtn?.updateTitle("Official CC ⚡")
            } else if choice.useAutoCC {
                asrLinkBtn?.updateTitle("Auto CC ⚡")
            } else {
                asrLinkBtn?.updateTitle("Transcribe")
            }
        } else {
            asrLinkBtn?.updateTitle("Transcribe")
        }
    }

    @objc func handleLinkQualitySelection() {
        let tag = linkQualityPopup.selectedTag()
        guard tag >= 0 && tag < activeResolutionChoices.count else { return }
        let chosenId = activeResolutionChoices[tag].id
        if probedLink == nil && ["best", "1080", "720", "480"].contains(chosenId) {
            settings.preferred_resolution = chosenId
            saveSettings()
            refreshUI()
        }
        updateDynamicActionButtons()
    }

    @objc func handleLinkLangSelection() {
        let tag = linkLangPopup.selectedTag()
        guard tag >= 0 && tag < activeLangChoices.count else { return }
        let chosen = activeLangChoices[tag]
        if probedLink == nil && !chosen.useAutoCC && ["en", "zh", "original"].contains(chosen.code) {
            settings.preferred_lang = chosen.code
            saveSettings()
            refreshUI()
        }
        updateDynamicActionButtons()
    }

    func currentSelectedQuality() -> String {
        let tag = linkQualityPopup?.selectedTag() ?? -1
        if tag >= 0 && tag < activeResolutionChoices.count {
            return activeResolutionChoices[tag].id
        }
        return settings.preferred_resolution
    }

    func currentSelectedLang() -> String {
        let tag = linkLangPopup?.selectedTag() ?? -1
        if tag >= 0 && tag < activeLangChoices.count {
            return activeLangChoices[tag].code
        }
        return settings.preferred_lang
    }

    func currentSelectedUseAutoCC() -> Bool {
        let tag = linkLangPopup?.selectedTag() ?? -1
        if tag >= 0 && tag < activeLangChoices.count {
            return activeLangChoices[tag].useAutoCC
        }
        return false
    }

    func cancelActiveProbe() {
        probeDebounceTimer?.invalidate()
        probeDebounceTimer = nil
        probeSeq += 1
        if let p = probeProcess, p.isRunning {
            p.terminate()
        }
        probeProcess = nil
    }

    func scheduleLinkProbe(for rawText: String, delay: TimeInterval) {
        cancelActiveProbe()
        let seq = probeSeq
        probeDebounceTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.runLinkProbe(rawText: rawText, seq: seq)
        }
    }

    func runLinkProbe(rawText: String, seq: Int) {
        guard let scriptURL = Bundle.main.url(forResource: "fetch_link", withExtension: "py") else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.probeSeq == seq else { return }
            self.linkStatusLbl.stringValue = "Inspecting resolutions, audio & captions…"
            self.linkStatusLbl.textColor = ACCENT_TEAL
        }

        let prefLang = settings.preferred_lang
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let pythonBin = FileManager.default.isExecutableFile(atPath: VENV_PYTHON) ? VENV_PYTHON : "/usr/bin/python3"
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: pythonBin)
            proc.arguments = [scriptURL.path, rawText, "--probe", "--lang", prefLang]
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = ENV_PATH
            env["PYTHONUNBUFFERED"] = "1"
            env["SIPHON_HOME"] = ROOT_PATH
            proc.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if self.probeSeq == seq {
                    self.probeProcess = proc
                } else {
                    proc.terminate()
                }
            }

            guard (try? proc.run()) != nil else { return }
            proc.waitUntilExit()
            let outStr = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            var parsed: [String: Any]? = nil
            for line in outStr.components(separatedBy: "\n") {
                let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if s.hasPrefix("RESULT:") {
                    let payload = String(s.dropFirst("RESULT:".count))
                    if let d = payload.data(using: .utf8),
                       let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                        parsed = obj
                    }
                }
            }

            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.probeSeq == seq else { return }
                self.probeProcess = nil
                guard let obj = parsed, (obj["ok"] as? Bool) == true else {
                    self.probedLink = nil
                    self.resetLinkDynamicOptions()
                    self.linkStatusLbl.stringValue = "Ready — click Save Media or Transcribe"
                    self.linkStatusLbl.textColor = INK_SECONDARY
                    return
                }

                let platform = ((obj["platform"] as? String) ?? "web").capitalized
                let mediaType = (obj["media_type"] as? String) ?? "video"
                let title = (obj["title"] as? String) ?? ""
                let author = (obj["author"] as? String) ?? ""
                let dur = (obj["duration"] as? NSNumber)?.intValue ?? 0
                let maxFPS = (obj["max_fps"] as? NSNumber)?.intValue ?? 0
                let isHDR = (obj["is_hdr"] as? Bool) == true
                let chapterCount = (obj["chapter_count"] as? NSNumber)?.intValue ?? 0
                let imgCount = (obj["image_count"] as? NSNumber)?.intValue ?? 0
                let tagCount = (obj["hashtag_count"] as? NSNumber)?.intValue ?? 0
                let officialCCList = (obj["caption_langs"] as? [String]) ?? []
                let autoCCList = (obj["auto_caption_langs"] as? [String]) ?? []

                let resList: [ProbedResolution] = ((obj["resolutions"] as? [[String: Any]]) ?? []).compactMap { d in
                    guard let id = d["id"] as? String, let lbl = d["label"] as? String else { return nil }
                    return ProbedResolution(
                        id: id,
                        label: lbl,
                        fps: (d["fps"] as? NSNumber)?.intValue ?? 0,
                        isHDR: (d["is_hdr"] as? Bool) == true,
                        estBytes: (d["est_bytes"] as? NSNumber)?.int64Value ?? 0
                    )
                }
                let langList: [ProbedAudioLang] = ((obj["audio_langs"] as? [[String: Any]]) ?? []).compactMap { d in
                    guard let code = d["code"] as? String, let lbl = d["label"] as? String else { return nil }
                    return ProbedAudioLang(
                        code: code,
                        label: lbl,
                        section: (d["section"] as? String) ?? "audio",
                        isOriginal: (d["is_original"] as? Bool) == true,
                        hasOfficialCC: (d["has_official_cc"] as? Bool) == true,
                        hasAutoCC: (d["has_auto_cc"] as? Bool) == true,
                        useAutoCC: (d["use_auto_cc"] as? Bool) == true
                    )
                }

                let info = ProbedLinkInfo(
                    sourceInput: rawText,
                    platform: platform,
                    mediaType: mediaType,
                    title: title,
                    author: author,
                    durationSec: dur,
                    maxFPS: maxFPS,
                    isHDR: isHDR,
                    chapterCount: chapterCount,
                    imageCount: imgCount,
                    hashtagCount: tagCount,
                    officialCCCount: officialCCList.count,
                    autoCCCount: autoCCList.count,
                    resolutions: resList,
                    audioLangs: langList
                )
                self.applyProbedLinkInfo(info)

                // Concise, high-signal 1-line status; full title/author/chapters inside hover tooltip
                var bits = [platform]
                if mediaType == "images" {
                    bits.append("\(imgCount) photos")
                    if tagCount > 0 { bits.append("\(tagCount) tags") }
                } else {
                    if dur > 0 { bits.append(formatDuration(dur)) }
                    if maxFPS > 0 { bits.append("\(maxFPS)fps") }
                    if isHDR { bits.append("HDR") }
                    if !officialCCList.isEmpty {
                        bits.append("\(officialCCList.count) CC")
                    } else if !autoCCList.isEmpty {
                        bits.append("Auto CC")
                    }
                    if chapterCount > 0 { bits.append("\(chapterCount) ch") }
                }
                self.linkStatusLbl.stringValue = bits.joined(separator: " · ")

                var tipLines: [String] = []
                if !title.isEmpty { tipLines.append(title) }
                var tipMeta: [String] = []
                if !author.isEmpty { tipMeta.append(author) }
                if dur > 0 { tipMeta.append(formatDuration(dur)) }
                if maxFPS > 0 { tipMeta.append("\(maxFPS)fps max") }
                if isHDR { tipMeta.append("HDR") }
                if !officialCCList.isEmpty { tipMeta.append("\(officialCCList.count) Official CC") }
                if !autoCCList.isEmpty { tipMeta.append("\(autoCCList.count) AI Auto CC") }
                if chapterCount > 0 { tipMeta.append("\(chapterCount) Chapters") }
                if !tipMeta.isEmpty { tipLines.append(tipMeta.joined(separator: " · ")) }
                self.linkStatusLbl.toolTip = tipLines.joined(separator: "\n")
                self.linkStatusLbl.textColor = ACCENT_TEAL
            }
        }
    }

    @objc func handlePasteIntoLink() {
        if let str = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty {
            linkTextField.stringValue = str
            scheduleLinkProbe(for: str, delay: 0.05)
        }
    }

    @objc func handleClearLinkField() {
        cancelActiveProbe()
        probedLink = nil
        linkTextField.stringValue = ""
        resetLinkDynamicOptions()
        linkStatusLbl.stringValue = "Paste a link — resolutions & captions auto-detect"
        linkStatusLbl.toolTip = nil
        linkStatusLbl.textColor = INK_SECONDARY
    }

    func revealPathInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            handleOpenOutputRoot()
        }
    }

    private func descendantPids(of rootPid: Int32) -> [Int32] {
        var result: [Int32] = []
        var queue: [Int32] = [rootPid]
        while !queue.isEmpty {
            let cur = queue.removeFirst()
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            p.arguments = ["-P", "\(cur)"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            if (try? p.run()) != nil {
                p.waitUntilExit()
                let txt = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                for tok in txt.split(whereSeparator: { $0.isWhitespace || $0.isNewline }) {
                    if let child = Int32(tok), child > 1, !result.contains(child) {
                        result.append(child)
                        queue.append(child)
                    }
                }
            }
        }
        return result
    }

    private func signalProcessTree(rootPid: Int32, sig: Int32) {
        guard rootPid > 1 else { return }
        let children = descendantPids(of: rootPid)
        for pid in children.reversed() {
            Darwin.kill(pid, sig)
        }
        Darwin.kill(rootPid, sig)
    }

    func syncAggregateTransferStatus() {
        stateLock.lock()
        let active = linkJobs.filter { $0.statusKind == .active && !$0.isCancelled }
        if active.isEmpty {
            linkDownloadPaused = false
            // Preserve Feed tab download status if a Feed download is active
            let feedActive = capturedVideos.contains {
                if case .downloading = $0.state { return true }
                return false
            }
            if !feedActive {
                activeTransferLabel = nil
                activeTransferProgress = nil
            }
        } else if active.count == 1, let j = active.first {
            linkDownloadPaused = j.isPaused
            if j.isPaused {
                activeTransferLabel = "Paused"
            } else if j.statusText == "Merging…" {
                activeTransferLabel = "Merging…"
            } else if j.statusText == "Captions…" {
                activeTransferLabel = "Captions…"
            } else if j.statusText == "Resolving…" || j.statusText == "Fetching…" {
                activeTransferLabel = j.statusText
            } else {
                activeTransferLabel = "Downloading"
            }
            activeTransferProgress = CGFloat(max(1, min(100, j.progress))) / 100.0
        } else {
            let allPaused = active.allSatisfy { $0.isPaused }
            let sumPct = active.reduce(0) { $0 + max(1, min(100, $1.progress)) }
            let avgFrac = CGFloat(sumPct) / (CGFloat(active.count) * 100.0)
            linkDownloadPaused = allPaused
            activeTransferLabel = allPaused ? "Paused (\(active.count))" : "Downloading (\(active.count))"
            activeTransferProgress = avgFrac
        }
        stateLock.unlock()
        DispatchQueue.main.async { [weak self] in self?.refreshUI() }
    }

    func rebuildLinkJobsList() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.linkJobsDocView != nil else { return }
            self.stateLock.lock()
            let snapshot = self.linkJobs
            self.stateLock.unlock()

            self.linkJobsDocView.subviews.forEach { $0.removeFromSuperview() }
            self.linkRowViews.removeAll()

            let rowH: CGFloat = 46
            let gap: CGFloat = 6
            let docW = self.linkJobsScroll.frame.width
            var y: CGFloat = 0

            for job in snapshot {
                let row = LinkTransferRowView(frame: NSRect(x: 0, y: y, width: docW, height: rowH))
                let jobId = job.id
                row.onTogglePause = { [weak self] in self?.togglePauseLinkJob(id: jobId) }
                row.onStop = { [weak self] in self?.stopLinkJob(id: jobId) }
                row.onReveal = { [weak self] in
                    self?.stateLock.lock()
                    let target = self?.linkJobs.first(where: { $0.id == jobId })?.revealPath ?? ""
                    self?.stateLock.unlock()
                    if !target.isEmpty { self?.revealPathInFinder(target) }
                }
                row.onDismiss = { [weak self] in self?.dismissLinkJob(id: jobId) }
                row.apply(job: job)
                self.linkJobsDocView.addSubview(row)
                self.linkRowViews[jobId] = row
                y += rowH + gap
            }
            let totalH = max(self.linkJobsScroll.frame.height, y)
            self.linkJobsDocView.frame = NSRect(x: 0, y: 0, width: docW, height: totalH)
        }
    }

    func updateLinkJobRow(_ jobId: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.stateLock.lock()
            let job = self.linkJobs.first(where: { $0.id == jobId })
            self.stateLock.unlock()
            if let j = job, let row = self.linkRowViews[jobId] {
                row.apply(job: j)
            } else if job != nil {
                self.rebuildLinkJobsList()
            }
        }
    }

    func dismissLinkJob(id: String) {
        stateLock.lock()
        linkJobs.removeAll { $0.id == id }
        stateLock.unlock()
        rebuildLinkJobsList()
        syncAggregateTransferStatus()
    }

    func togglePauseLinkJob(id: String) {
        stateLock.lock()
        guard let job = linkJobs.first(where: { $0.id == id }),
              let proc = job.process, proc.isRunning else {
            stateLock.unlock()
            return
        }
        let pid = proc.processIdentifier
        let newPaused = !job.isPaused
        job.isPaused = newPaused
        stateLock.unlock()

        signalProcessTree(rootPid: pid, sig: newPaused ? SIGSTOP : SIGCONT)
        updateLinkJobRow(id)
        syncAggregateTransferStatus()
    }

    func stopLinkJob(id: String) {
        stateLock.lock()
        guard let job = linkJobs.first(where: { $0.id == id }) else {
            stateLock.unlock()
            return
        }
        let proc = job.process
        let pid = proc?.processIdentifier ?? 0
        let wasPaused = job.isPaused
        job.isCancelled = true
        job.isPaused = false
        job.process = nil
        linkJobs.removeAll { $0.id == id }
        stateLock.unlock()

        if pid > 1 {
            if wasPaused { signalProcessTree(rootPid: pid, sig: SIGCONT) }
            signalProcessTree(rootPid: pid, sig: SIGTERM)
            let outRoot = outputRootURL()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.65) { [weak self] in
                if let p = proc, p.isRunning {
                    self?.signalProcessTree(rootPid: pid, sig: SIGKILL)
                }
                let stageDir = outRoot.appendingPathComponent(".siphon_stage_\(pid)")
                try? FileManager.default.removeItem(at: stageDir)
            }
        }

        rebuildLinkJobsList()
        syncAggregateTransferStatus()
    }

    func stopAllLinkDownloads(silent: Bool) {
        stateLock.lock()
        let activeJobs = linkJobs.filter { $0.statusKind == .active }
        for job in activeJobs {
            job.isCancelled = true
            job.isPaused = false
        }
        if !silent {
            linkJobs.removeAll { $0.statusKind == .active }
        }
        stateLock.unlock()

        let outRoot = outputRootURL()
        for job in activeJobs {
            if let proc = job.process, proc.isRunning {
                let pid = proc.processIdentifier
                signalProcessTree(rootPid: pid, sig: SIGCONT)
                signalProcessTree(rootPid: pid, sig: SIGTERM)
                let stageDir = outRoot.appendingPathComponent(".siphon_stage_\(pid)")
                try? FileManager.default.removeItem(at: stageDir)
            }
        }
        if !silent {
            rebuildLinkJobsList()
            syncAggregateTransferStatus()
        }
    }

    func handleLinkAction(andTranscribe: Bool) {
        let rawInput = linkTextField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if rawInput.isEmpty {
            // Auto-pull from clipboard if user clicked Save/Transcribe with empty box
            if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
               clip.contains("http") {
                linkTextField.stringValue = clip
                runLinkFetch(rawText: clip, andTranscribe: andTranscribe)
            } else {
                linkStatusLbl.stringValue = "Paste a video link or share text first."
                linkStatusLbl.textColor = .systemOrange
            }
            return
        }
        runLinkFetch(rawText: rawInput, andTranscribe: andTranscribe)
    }

    private func selectedQualityShortTag(qualityId: String, andTranscribe: Bool, allowAutoCC: Bool) -> String {
        if andTranscribe {
            if let info = probedLink, info.mediaType == "images" { return "Post Text" }
            let langTag = linkLangPopup?.selectedTag() ?? -1
            if langTag >= 0 && langTag < activeLangChoices.count {
                if activeLangChoices[langTag].hasOfficialCC { return "Official CC" }
                if allowAutoCC { return "Auto CC" }
            }
            return "Transcribe"
        }
        if let info = probedLink, info.mediaType == "images" { return "Photos" }
        if qualityId == "audio" { return "Audio M4A" }
        let tag = linkQualityPopup?.selectedTag() ?? -1
        if tag >= 0 && tag < activeResolutionChoices.count {
            let lbl = activeResolutionChoices[tag].label
            return lbl.components(separatedBy: "·").first?.trimmingCharacters(in: .whitespaces) ?? lbl
        }
        return qualityId == "best" ? "Best" : "\(qualityId)p"
    }

    func runLinkFetch(rawText: String, andTranscribe: Bool) {
        let chosenLang = currentSelectedLang()
        let chosenQuality = currentSelectedQuality()
        let allowAutoCC = currentSelectedUseAutoCC()

        let initialTitle: String
        if let p = probedLink, p.sourceInput == rawText, !p.title.isEmpty {
            initialTitle = p.title
        } else {
            initialTitle = rawText
        }
        let qTag = selectedQualityShortTag(qualityId: chosenQuality, andTranscribe: andTranscribe, allowAutoCC: allowAutoCC)

        guard let scriptURL = Bundle.main.url(forResource: "fetch_link", withExtension: "py") else {
            linkStatusLbl.stringValue = "Missing fetch_link.py in app bundle."
            linkStatusLbl.textColor = .systemRed
            return
        }

        // Prevent accidental duplicate clicks on the exact same active URL + quality + mode
        stateLock.lock()
        let isDup = linkJobs.contains {
            $0.statusKind == .active && !$0.isCancelled &&
            $0.sourceInput == rawText && $0.qualityId == chosenQuality && $0.andTranscribe == andTranscribe
        }
        if isDup {
            stateLock.unlock()
            return
        }
        let job = LinkDownloadJob(
            sourceInput: rawText,
            qualityId: chosenQuality,
            qualityTag: qTag,
            andTranscribe: andTranscribe,
            initialTitle: initialTitle
        )
        linkJobs.insert(job, at: 0)
        if linkJobs.count > 24 {
            // Keep all active jobs + most recent completed jobs
            let actives = linkJobs.filter { $0.statusKind == .active || $0.statusKind == .transcribing }
            let finished = linkJobs.filter { $0.statusKind == .done || $0.statusKind == .failed }.prefix(max(4, 24 - actives.count))
            linkJobs = actives + finished
        }
        if !andTranscribe { activeDownloadOnlyCount += 1 }
        stateLock.unlock()

        let outRoot = outputRootURL()
        try? FileManager.default.createDirectory(at: outRoot, withIntermediateDirectories: true)
        rebuildLinkJobsList()
        syncAggregateTransferStatus()

        downloadQueue.async { [weak self] in
            guard let self = self else { return }
            defer {
                self.stateLock.lock()
                job.process = nil
                job.isPaused = false
                if !andTranscribe { self.activeDownloadOnlyCount = max(0, self.activeDownloadOnlyCount - 1) }
                self.stateLock.unlock()
                self.syncAggregateTransferStatus()
            }

            let pythonBin = FileManager.default.isExecutableFile(atPath: VENV_PYTHON) ? VENV_PYTHON : "/usr/bin/python3"
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: pythonBin)
            var cliArgs = [
                scriptURL.path,
                rawText,
                "--out", outRoot.path,
                "--mode", andTranscribe ? "audio" : "video",
                "--lang", chosenLang,
                "--quality", chosenQuality
            ]
            if allowAutoCC {
                cliArgs.append("--allow-auto-cc")
            }
            proc.arguments = cliArgs
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = ENV_PATH
            env["PYTHONUNBUFFERED"] = "1"
            env["SIPHON_HOME"] = ROOT_PATH
            proc.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            var resultJSON: [String: Any]? = nil
            var lineBuf = ""
            let bufLock = NSLock()

            let processLines: (Data) -> Void = { [weak self] data in
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                bufLock.lock()
                lineBuf += chunk
                let parts = lineBuf.components(separatedBy: "\n")
                lineBuf = parts.last ?? ""
                let complete = Array(parts.dropLast())
                bufLock.unlock()

                for line in complete {
                    let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if s.hasPrefix("TITLE:") {
                        let t = String(s.dropFirst("TITLE:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !t.isEmpty {
                            self?.stateLock.lock()
                            if !job.isCancelled { job.fullTitle = t }
                            self?.stateLock.unlock()
                            self?.updateLinkJobRow(job.id)
                        }
                    } else if s.hasPrefix("STATUS:") {
                        let msg = String(s.dropFirst("STATUS:".count))
                        let isMerging = msg.localizedCaseInsensitiveContains("merging")
                        let isCaptions = msg.localizedCaseInsensitiveContains("caption")
                        self?.stateLock.lock()
                        let cancelled = job.isCancelled
                        let paused = job.isPaused
                        if !cancelled {
                            if isMerging {
                                job.statusText = "Merging…"
                                job.progress = max(job.progress, 96)
                                job.speedText = ""
                            } else if isCaptions {
                                job.statusText = "Captions…"
                                job.progress = max(job.progress, 45)
                            } else if msg.hasPrefix("Downloading") {
                                job.statusText = "Downloading"
                                job.progress = max(job.progress, 3)
                            } else {
                                job.statusText = "Fetching…"
                                job.progress = max(job.progress, 3)
                            }
                        }
                        self?.stateLock.unlock()
                        if !cancelled && !paused {
                            self?.updateLinkJobRow(job.id)
                            self?.syncAggregateTransferStatus()
                        }
                    } else if s.hasPrefix("PROGRESS:") {
                        let payload = String(s.dropFirst("PROGRESS:".count))
                        let pieces = payload.components(separatedBy: "|")
                        if let rawPct = Int(pieces[0].trimmingCharacters(in: .whitespaces)) {
                            let pct = max(1, min(100, rawPct))
                            let spd = pieces.count > 1 ? pieces[1].trimmingCharacters(in: .whitespaces) : ""
                            self?.stateLock.lock()
                            let cancelled = job.isCancelled
                            let paused = job.isPaused
                            if !cancelled {
                                job.progress = pct
                                if !spd.isEmpty { job.speedText = spd }
                                if !paused { job.statusText = "Downloading" }
                            }
                            self?.stateLock.unlock()
                            if !cancelled && !paused {
                                self?.updateLinkJobRow(job.id)
                                self?.syncAggregateTransferStatus()
                            }
                        }
                    } else if s.hasPrefix("RESULT:") {
                        let payload = String(s.dropFirst("RESULT:".count))
                        if let d = payload.data(using: .utf8),
                           let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                            bufLock.lock()
                            resultJSON = obj
                            bufLock.unlock()
                        }
                    }
                }
            }

            outPipe.fileHandleForReading.readabilityHandler = { fh in processLines(fh.availableData) }

            var rc: Int32 = -1
            if (try? proc.run()) != nil {
                self.stateLock.lock()
                job.process = proc
                self.stateLock.unlock()
                proc.waitUntilExit()
                rc = proc.terminationStatus
            }
            outPipe.fileHandleForReading.readabilityHandler = nil
            var tail = outPipe.fileHandleForReading.readDataToEndOfFile()
            tail.append(Data("\n".utf8))
            processLines(tail)
            let errOut = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""

            self.stateLock.lock()
            let wasCancelled = job.isCancelled
            self.stateLock.unlock()
            if wasCancelled { return }

            bufLock.lock()
            let parsed = resultJSON
            bufLock.unlock()

            let ok = (parsed?["ok"] as? Bool) == true && rc == 0
            if !ok {
                let errMsg = (parsed?["error"] as? String)
                    ?? errOut.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").last
                    ?? "Failed to resolve link."
                self.stateLock.lock()
                job.statusKind = .failed
                job.errorMessage = errMsg
                self.stateLock.unlock()
                self.updateLinkJobRow(job.id)
                notify(title: "Siphon · Link Error", subtitle: String(job.fullTitle.prefix(40)), body: String(errMsg.prefix(120)))
                return
            }

            let filePath = (parsed?["file_path"] as? String) ?? ""
            let bundleDirPath = (parsed?["bundle_dir"] as? String) ?? ""
            let postMdPath = (parsed?["post_md_path"] as? String) ?? ""
            let transcriptPath = (parsed?["transcript_path"] as? String) ?? ""
            let mediaType = (parsed?["media_type"] as? String) ?? "video"
            let usedOfficialSubs = (parsed?["used_official_subs"] as? Bool) == true
            let usedAutoCC = (parsed?["used_auto_cc"] as? Bool) == true
            let subLang = (parsed?["sub_lang"] as? String) ?? ""
            let imageCount = (parsed?["image_count"] as? NSNumber)?.intValue ?? 0
            let hashtagCount = (parsed?["hashtag_count"] as? NSNumber)?.intValue ?? 0
            let title = (parsed?["title"] as? String) ?? URL(fileURLWithPath: filePath).deletingPathExtension().lastPathComponent
            let author = (parsed?["author"] as? String) ?? ""
            let platform = ((parsed?["platform"] as? String) ?? "web").capitalized
            let durSec = (parsed?["duration"] as? NSNumber)?.intValue ?? 0
            let revealTarget = !bundleDirPath.isEmpty ? bundleDirPath : filePath

            if !filePath.isEmpty {
                self.markSkipAutoTranscribe(path: filePath)
            }

            let ccBadge = usedAutoCC ? "AI Auto" : "Official"
            var metaParts = [platform]
            if usedOfficialSubs {
                metaParts.append("\(ccBadge) \(subLang.uppercased())")
            } else if mediaType == "images" {
                metaParts.append(imageCount > 1 ? "\(imageCount) photos" : "1 photo")
            } else if mediaType == "audio" && !andTranscribe {
                metaParts.append("Audio M4A")
                let durStr = formatDuration(durSec)
                if !durStr.isEmpty { metaParts.append(durStr) }
            } else {
                if !job.qualityTag.isEmpty && job.qualityTag != "Transcribe" { metaParts.append(job.qualityTag) }
                let durStr = formatDuration(durSec)
                if !durStr.isEmpty { metaParts.append(durStr) }
            }
            if !author.isEmpty && metaParts.count < 3 { metaParts.append(author) }
            if hashtagCount > 0 && mediaType == "images" { metaParts.append("\(hashtagCount) tags") }
            let metaLine = metaParts.joined(separator: " · ")

            // Case 1: Official or opt-in AI auto captions fast-path
            if usedOfficialSubs && !transcriptPath.isEmpty {
                let txt = (try? String(contentsOfFile: transcriptPath, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if self.settings.auto_copy && !txt.isEmpty {
                    copyToClipboard(txt)
                }
                self.setStatus("Done · \(ccBadge) \(subLang.uppercased()) (\(txt.count) chars)")
                self.stateLock.lock()
                job.fullTitle = title
                job.statusKind = .done
                job.metaLine = self.settings.auto_copy ? "\(metaLine) · Copied" : metaLine
                job.revealPath = revealTarget
                self.stateLock.unlock()
                self.updateLinkJobRow(job.id)
                notify(
                    title: "Siphon · \(ccBadge) Captions Ready",
                    subtitle: String(title.prefix(45)),
                    body: "\(txt.count) chars (\(subLang.uppercased())) · Bundled with post.md"
                )
                return
            }

            // Case 2: Image / Photo Carousel post
            if mediaType == "images" {
                var captionCopied = false
                if andTranscribe && !postMdPath.isEmpty,
                   let cap = try? String(contentsOfFile: postMdPath, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
                   !cap.isEmpty {
                    if self.settings.auto_copy {
                        copyToClipboard(cap)
                        captionCopied = true
                    }
                }
                let photoWord = imageCount == 1 ? "1 photo" : "\(imageCount) photos"
                self.stateLock.lock()
                job.fullTitle = title
                job.statusKind = .done
                job.metaLine = captionCopied ? "\(metaLine) · Copied" : metaLine
                job.revealPath = revealTarget
                self.stateLock.unlock()
                self.updateLinkJobRow(job.id)
                notify(
                    title: "Siphon · \(platform) Post Bundled",
                    subtitle: String(title.prefix(45)),
                    body: "\(photoWord) + caption & hashtags saved"
                )
                return
            }

            // Case 3: Video/Audio -> Local MLX or Cloud ASR transcription
            if andTranscribe && !filePath.isEmpty {
                self.stateLock.lock()
                job.fullTitle = title
                job.statusKind = .transcribing
                job.statusText = "Transcribing…"
                job.revealPath = revealTarget
                self.stateLock.unlock()
                self.updateLinkJobRow(job.id)
                let fileURL = URL(fileURLWithPath: filePath)
                let targetBundleDir = !bundleDirPath.isEmpty ? URL(fileURLWithPath: bundleDirPath) : fileURL.deletingLastPathComponent()
                self.workerQueue.async { [weak self] in
                    self?.transcribeFile(fileURL, outputDir: targetBundleDir)
                    self?.stateLock.lock()
                    job.statusKind = .done
                    job.metaLine = "\(platform) · Transcript Ready"
                    self?.stateLock.unlock()
                    self?.updateLinkJobRow(job.id)
                }
            } else {
                // Case 4: Video or Audio M4A + post.md + metadata.json bundled cleanly
                self.stateLock.lock()
                job.fullTitle = title
                job.statusKind = .done
                job.metaLine = metaLine
                job.revealPath = revealTarget
                self.stateLock.unlock()
                self.updateLinkJobRow(job.id)
                notify(
                    title: "Siphon · \(platform) Bundled",
                    subtitle: String(title.prefix(45)),
                    body: mediaType == "audio" ? "Audio (M4A) + caption & hashtags saved in one folder" : "Video + caption & hashtags saved in one folder"
                )
            }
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
                        self?.transcribeFile(url, outputDir: url.deletingLastPathComponent())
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

        let postBundleDir = bundleDir(forTitle: video.title, fallback: "wechat_\(video.id.suffix(6))")
        writeWeChatPostBundleMeta(bundleDir: postBundleDir, video: video)
        let dlDir = postBundleDir.path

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
        stateLock.lock()
        activeTransferLabel = "Downloading"
        activeTransferProgress = 0.02
        stateLock.unlock()
        DispatchQueue.main.async { [weak self] in self?.refreshUI() }
        defer {
            finishDownloadOnlySlotIfNeeded(andTranscribe: andTranscribe)
            stateLock.lock()
            activeTransferLabel = nil
            activeTransferProgress = nil
            stateLock.unlock()
        }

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
                let pct = max(1, min(99, progress))
                updateVideoState(id: videoId, state: .downloading(progress: pct), taskId: taskId)
                stateLock.lock()
                activeTransferLabel = "Downloading"
                activeTransferProgress = CGFloat(pct) / 100.0
                stateLock.unlock()
                DispatchQueue.main.async { [weak self] in self?.refreshUI() }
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
                    let targetDir = URL(fileURLWithPath: downloadDir)
                    workerQueue.async { [weak self] in
                        self?.transcribeFile(fileURL, outputDir: targetDir)
                        self?.updateVideoState(id: videoId, state: .transcribed(path: downloadDir), taskId: taskId)
                    }
                } else {
                    updateVideoState(id: videoId, state: .saved(path: downloadDir), taskId: taskId)
                    notify(
                        title: "Siphon · WeChat Post Bundled",
                        subtitle: String(videoTitle.prefix(45)),
                        body: "Saved with post.md in \(abbreviatePath(downloadDir))"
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
        panel.title = "Choose Output Folder (Videos/ + Transcripts/)"
        panel.prompt = "Select Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = outputRootURL()
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            settings.download_dir = url.path
            try? FileManager.default.createDirectory(at: outputRootURL(), withIntermediateDirectories: true)
            saveSettings()
            syncWxConfigAndHook()
            seedSeenFiles()
            refreshUI()
            notify(
                title: "Siphon · Output Folder Updated",
                subtitle: abbreviatePath(url.path),
                body: isWxRunning() ? "Per-post bundles synced · Restarting Capture…" : "Each post & video will bundle here."
            )
            if isWxRunning() {
                wxQueue.async { [weak self] in
                    self?.stopWxSync()
                    self?.startWxSync()
                }
            }
        }
    }

    @objc func handleOpenOutputRoot() {
        let url = outputRootURL()
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    @objc func handleOpenVideos() {
        handleOpenOutputRoot()
    }

    @objc func handleOpenImages() {
        handleOpenOutputRoot()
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
        switch sender.selectedSegment {
        case 0: setModel("1.7b")
        case 1: setModel("0.6b")
        default: handleModelAPI()
        }
    }

    @objc func handleModel17() { setModel("1.7b") }
    @objc func handleModel06() { setModel("0.6b") }
    @objc func handleModelAPI() {
        setModel("api")
        if loadAPIKey(forProvider: settings.api_provider, baseUrl: settings.api_base_url).isEmpty {
            handleOpenAPIConfig()
        }
    }

    @objc func handleOpenAPIConfig() {
        let existingKeys = loadAllAPIKeys(fallbackProvider: settings.api_provider, fallbackBaseUrl: settings.api_base_url)
        let sheet = APIConfigPanel(settings: settings, savedKeys: existingKeys)
        sheet.onSave = { [weak self] provider, baseUrl, model, allKeys, verified, customBaseUrls, lang in
            guard let self = self else { return }
            self.settings.api_provider = provider
            if !baseUrl.isEmpty { self.settings.api_base_url = baseUrl }
            if !model.isEmpty { self.settings.api_model = model }
            self.settings.api_language = lang
            self.settings.verified_providers = verified
            self.settings.provider_base_urls = customBaseUrls
            saveAllAPIKeys(allKeys)
            let activeSlot = providerVaultSlot(provider: self.settings.api_provider, baseUrl: self.settings.api_base_url)
            if !(allKeys[activeSlot] ?? "").isEmpty {
                self.settings.model = "api"
            }
            self.saveSettings()
            self.refreshUI()
            let savedCount = allKeys.count
            let pName = providerDisplayName(activeSlot)
            notify(
                title: "Siphon · Cloud API Vault Saved",
                subtitle: "Active: \(pName) (\(self.settings.api_model))",
                body: savedCount == 0
                    ? "All API keys cleared."
                    : "\(savedCount) provider key\(savedCount == 1 ? "" : "s") stored securely (chmod 600)."
            )
        }
        apiConfigPanel = sheet
        sheet.show(relativeTo: window.isVisible ? window : nil)
    }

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
        let root = outputRootURL()
        guard let latest = findNewestTextFile(in: root),
              let text = try? String(contentsOf: latest, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            notify(title: "Siphon", subtitle: "No text saved yet", body: "Capture a video, paste a link, or choose a local file first.")
            return
        }
        copyToClipboard(text)
        let folderName = latest.deletingLastPathComponent().lastPathComponent
        notify(title: "Siphon · Copied", subtitle: String(folderName.prefix(45)), body: "\(latest.lastPathComponent) · \(text.count) chars copied.")
    }

    @objc func handleOpenTranscripts() {
        let root = outputRootURL()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let latest = findNewestTextFile(in: root) {
            NSWorkspace.shared.activateFileViewerSelecting([latest.deletingLastPathComponent()])
        } else {
            NSWorkspace.shared.open(root)
        }
    }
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
            let dlURL = outputRootURL()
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

    func resolveTranscriptBundleDir(for mediaURL: URL, explicit outputDir: URL?) -> URL {
        if let dir = outputDir {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let rootStd = outputRootURL().standardizedFileURL.path
        let parent = mediaURL.deletingLastPathComponent()
        let parentStd = parent.standardizedFileURL.path
        if parentStd.hasPrefix(rootStd + "/") {
            return parent
        }
        let stem = mediaURL.deletingPathExtension().lastPathComponent
        return bundleDir(forTitle: stem, fallback: "transcript")
    }

    func transcribeFile(_ mediaURL: URL, outputDir: URL? = nil) {
        if settings.model == "api" {
            transcribeWithExternalAPI(mediaURL, outputDir: outputDir)
            return
        }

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

        let tDir = resolveTranscriptBundleDir(for: mediaURL, explicit: outputDir)
        try? FileManager.default.createDirectory(at: tDir, withIntermediateDirectories: true)

        var args = [
            mediaURL.path,
            "--model", modelRepo,
            "--context", autoCtx,
            "-o", tDir.path,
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

        // Normalize MLX output filenames to clean transcript.{txt,srt,vtt,json,tsv} inside the bundle folder
        let fm = FileManager.default
        for ext in ["txt", "srt", "vtt", "json", "tsv"] {
            let src = tDir.appendingPathComponent("\(stem).\(ext)")
            let dst = tDir.appendingPathComponent("transcript.\(ext)")
            if fm.fileExists(atPath: src.path), src.standardizedFileURL.path != dst.standardizedFileURL.path {
                try? fm.removeItem(at: dst)
                try? fm.moveItem(at: src, to: dst)
            }
        }
        let txtURL = tDir.appendingPathComponent("transcript.txt")
        updateBundleMetadataTranscript(in: tDir, transcriptFileName: "transcript.txt")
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

    // MARK: External Cloud ASR Engine (OpenAI-Compatible & Google Gemini)

    func transcribeWithExternalAPI(_ mediaURL: URL, outputDir: URL? = nil) {
        let apiKey = loadAPIKey(forProvider: settings.api_provider, baseUrl: settings.api_base_url)
        guard !apiKey.isEmpty else {
            let pName = providerDisplayName(providerVaultSlot(provider: settings.api_provider, baseUrl: settings.api_base_url))
            notify(title: "Siphon · API Key Missing", subtitle: "Add \(pName) Key", body: "Click Cloud ⚙ to add your \(pName) API key.")
            DispatchQueue.main.async { [weak self] in self?.handleOpenAPIConfig() }
            return
        }

        let provider = settings.api_provider
        let baseUrl = settings.api_base_url.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let modelName = settings.api_model.trimmingCharacters(in: .whitespacesAndNewlines)
        let lang = settings.api_language.trimmingCharacters(in: .whitespacesAndNewlines)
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
        notify(title: "Siphon · Cloud ASR", subtitle: String(mediaURL.lastPathComponent.prefix(45)), body: "\(modelName) · \(durHint)")

        let t0 = Date()
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("siphon_api_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // 1. Extract lightweight 16kHz mono 48kbps MP3 (10 min ~= 3.5 MB)
        let mp3URL = tmpDir.appendingPathComponent("audio.mp3")
        let ffmpeg = findExecutable("ffmpeg")
        let (ffRc, _, ffErr) = runShell(ffmpeg, [
            "-y", "-i", mediaURL.path,
            "-vn", "-ac", "1", "-ar", "16000", "-b:a", "48k",
            mp3URL.path
        ])
        guard ffRc == 0, FileManager.default.fileExists(atPath: mp3URL.path) else {
            notify(title: "Siphon · Audio Error", subtitle: String(mediaURL.lastPathComponent.prefix(40)), body: String(ffErr.suffix(120)))
            return
        }

        stateLock.lock()
        targetProgress = 0.25
        stateLock.unlock()

        // Split into 15-minute chunks if MP3 exceeds 12 MB (keeps Gemini & Groq well under upload limits)
        let mp3Size = ((try? FileManager.default.attributesOfItem(atPath: mp3URL.path)[.size]) as? NSNumber)?.int64Value ?? 0
        var chunkFiles: [URL] = [mp3URL]
        let chunkDurationSec: Double = 900.0
        if mp3Size > 12 * 1024 * 1024 {
            let segPattern = tmpDir.appendingPathComponent("chunk_%03d.mp3").path
            let (segRc, _, _) = runShell(ffmpeg, [
                "-y", "-i", mp3URL.path,
                "-f", "segment", "-segment_time", "\(Int(chunkDurationSec))",
                "-c", "copy", segPattern
            ])
            if segRc == 0,
               let parts = try? FileManager.default.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: nil)
                .filter({ $0.lastPathComponent.hasPrefix("chunk_") && $0.pathExtension == "mp3" })
                .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }),
               !parts.isEmpty {
                chunkFiles = parts
            }
        }

        var allTexts: [String] = []
        var allSrtBlocks: [String] = []
        var srtIndex = 1

        for (idx, chunkURL) in chunkFiles.enumerated() {
            let offsetSec = Double(idx) * chunkDurationSec
            let result: (text: String, segments: [(Double, Double, String)], rawSRT: String?, error: String?)

            if provider == "gemini" {
                result = callGeminiASR(audioURL: chunkURL, baseUrl: baseUrl, model: modelName, apiKey: apiKey, lang: lang, wantSrt: withSrt)
            } else if provider == "chat_audio" {
                result = callChatAudioASR(audioURL: chunkURL, baseUrl: baseUrl, model: modelName, apiKey: apiKey, lang: lang, wantSrt: withSrt)
            } else {
                result = callOpenAICompatibleASR(audioURL: chunkURL, baseUrl: baseUrl, model: modelName, apiKey: apiKey, lang: lang, wantSrt: withSrt)
            }

            if let err = result.error {
                notify(title: "Siphon · Cloud ASR Error", subtitle: modelName, body: String(err.prefix(140)))
                return
            }

            if !result.text.isEmpty {
                allTexts.append(result.text)
            }
            if !result.segments.isEmpty {
                for seg in result.segments {
                    let sStr = formatSRTTime(seg.0 + offsetSec)
                    let eStr = formatSRTTime(seg.1 + offsetSec)
                    allSrtBlocks.append("\(srtIndex)\n\(sStr) --> \(eStr)\n\(seg.2)")
                    srtIndex += 1
                }
            } else if let rawSRT = result.rawSRT, !rawSRT.isEmpty {
                allSrtBlocks.append(rawSRT)
            }

            let frac = CGFloat(idx + 1) / CGFloat(max(1, chunkFiles.count))
            stateLock.lock()
            targetProgress = 0.25 + 0.70 * frac
            stateLock.unlock()
        }

        let finalText = allTexts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalText.isEmpty else {
            notify(title: "Siphon · Empty Transcript", subtitle: modelName, body: "API returned empty text.")
            return
        }

        let tDir = resolveTranscriptBundleDir(for: mediaURL, explicit: outputDir)
        try? FileManager.default.createDirectory(at: tDir, withIntermediateDirectories: true)
        let txtURL = tDir.appendingPathComponent("transcript.txt")
        try? finalText.write(to: txtURL, atomically: true, encoding: .utf8)

        if withSrt && !allSrtBlocks.isEmpty {
            let srtURL = tDir.appendingPathComponent("transcript.srt")
            try? allSrtBlocks.joined(separator: "\n\n").write(to: srtURL, atomically: true, encoding: .utf8)
        }
        updateBundleMetadataTranscript(in: tDir, transcriptFileName: "transcript.txt")

        stateLock.lock()
        targetProgress = 1.0
        stateLock.unlock()
        Thread.sleep(forTimeInterval: 0.35)

        let elapsed = Date().timeIntervalSince(t0)
        if autoCopy { copyToClipboard(finalText) }
        let rtf = (dur != nil && elapsed > 0) ? String(format: " · %.1fx", dur! / elapsed) : ""
        let copied = autoCopy ? " · Copied" : ""
        setStatus("Done · \(finalText.count) chars")
        notify(
            title: "Siphon · Ready (Cloud)",
            subtitle: String(mediaURL.lastPathComponent.prefix(45)),
            body: "\(finalText.count) chars in \(String(format: "%.1fs", elapsed))\(rtf)\(copied)"
        )
    }

    private func callOpenAICompatibleASR(
        audioURL: URL,
        baseUrl: String,
        model: String,
        apiKey: String,
        lang: String,
        wantSrt: Bool
    ) -> (text: String, segments: [(Double, Double, String)], rawSRT: String?, error: String?) {
        let endpoint = baseUrl.hasSuffix("/audio/transcriptions") ? baseUrl : "\(baseUrl)/audio/transcriptions"
        guard let url = URL(string: endpoint),
              let audioData = try? Data(contentsOf: audioURL) else {
            return ("", [], nil, "Invalid endpoint URL or unreadable audio.")
        }

        func sendMultipart(responseFormat: String) -> (Int, Data?, Error?) {
            let boundary = "SiphonBoundary-\(UUID().uuidString)"
            var body = Data()

            func addField(_ name: String, _ value: String) {
                body.append(Data("--\(boundary)\r\n".utf8))
                body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
                body.append(Data("\(value)\r\n".utf8))
            }

            addField("model", model)
            addField("response_format", responseFormat)
            if !lang.isEmpty && lang.lowercased() != "auto" {
                addField("language", lang)
            }

            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"audio.mp3\"\r\n".utf8))
            body.append(Data("Content-Type: audio/mpeg\r\n\r\n".utf8))
            body.append(audioData)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 300
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            req.httpBody = body

            let sem = DispatchSemaphore(value: 0)
            var outData: Data?
            var statusCode = 0
            var outErr: Error?
            URLSession.shared.dataTask(with: req) { d, r, e in
                outData = d
                statusCode = (r as? HTTPURLResponse)?.statusCode ?? 0
                outErr = e
                sem.signal()
            }.resume()
            sem.wait()
            return (statusCode, outData, outErr)
        }

        var (code, data, err) = sendMultipart(responseFormat: wantSrt ? "verbose_json" : "json")
        // Some newer models (e.g. gpt-4o-transcribe) only accept response_format=json
        if wantSrt && code == 400 {
            (code, data, err) = sendMultipart(responseFormat: "json")
        }

        if let err = err {
            return ("", [], nil, err.localizedDescription)
        }
        guard let respData = data else {
            return ("", [], nil, "Empty API response (HTTP \(code)).")
        }
        if code < 200 || code >= 300 {
            let errBody = String(data: respData, encoding: .utf8) ?? "HTTP \(code)"
            return ("", [], nil, "HTTP \(code): \(errBody)")
        }

        if let json = (try? JSONSerialization.jsonObject(with: respData)) as? [String: Any] {
            let text = ((json["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var segs: [(Double, Double, String)] = []
            if let rawSegs = json["segments"] as? [[String: Any]] {
                for s in rawSegs {
                    let st = (s["start"] as? NSNumber)?.doubleValue ?? 0
                    let en = (s["end"] as? NSNumber)?.doubleValue ?? st
                    let tx = ((s["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !tx.isEmpty { segs.append((st, en, tx)) }
                }
            }
            return (text, segs, nil, nil)
        }

        let plain = (String(data: respData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (plain, [], nil, nil)
    }

    private func callGeminiASR(
        audioURL: URL,
        baseUrl: String,
        model: String,
        apiKey: String,
        lang: String,
        wantSrt: Bool
    ) -> (text: String, segments: [(Double, Double, String)], rawSRT: String?, error: String?) {
        let cleanModel = model.hasPrefix("models/") ? String(model.dropFirst("models/".count)) : model
        let endpoint = "\(baseUrl)/v1beta/models/\(cleanModel):generateContent"
        guard let url = URL(string: endpoint),
              let audioData = try? Data(contentsOf: audioURL) else {
            return ("", [], nil, "Invalid Gemini URL or unreadable audio.")
        }

        let langHint = (!lang.isEmpty && lang.lowercased() != "auto") ? " Primary language: \(lang)." : " Auto-detect the spoken language (Chinese, English, mixed Chinese+English, or any other language)."
        let prompt: String
        if wantSrt {
            prompt = "Transcribe this audio with maximum accuracy in its original spoken language. Use full contextual understanding to spell technical terms, brand names, proper nouns, and mixed-language phrases correctly.\(langHint) Output ONLY valid SRT subtitle format (index, HH:MM:SS,mmm --> HH:MM:SS,mmm, text). Do not add markdown fences or commentary."
        } else {
            prompt = "Transcribe this audio with maximum accuracy in its original spoken language. Use full contextual understanding to spell technical terms, brand names, proper nouns, and mixed-language phrases correctly, with natural punctuation and paragraph breaks.\(langHint) Output ONLY the transcript text with no commentary."
        }

        let bodyObj: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt],
                        [
                            "inline_data": [
                                "mime_type": "audio/mpeg",
                                "data": audioData.base64EncodedString()
                            ]
                        ]
                    ]
                ]
            ]
        ]

        guard let reqBody = try? JSONSerialization.data(withJSONObject: bodyObj) else {
            return ("", [], nil, "Failed to serialize Gemini payload.")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = reqBody

        let sem = DispatchSemaphore(value: 0)
        var respData: Data?
        var statusCode = 0
        var respErr: Error?
        URLSession.shared.dataTask(with: req) { d, r, e in
            respData = d
            statusCode = (r as? HTTPURLResponse)?.statusCode ?? 0
            respErr = e
            sem.signal()
        }.resume()
        sem.wait()

        if let err = respErr {
            return ("", [], nil, err.localizedDescription)
        }
        guard let data = respData else {
            return ("", [], nil, "Empty Gemini response (HTTP \(statusCode)).")
        }
        if statusCode < 200 || statusCode >= 300 {
            let errBody = String(data: data, encoding: .utf8) ?? "HTTP \(statusCode)"
            return ("", [], nil, "HTTP \(statusCode): \(errBody)")
        }

        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return ("", [], nil, "Unexpected Gemini response format.")
        }

        var rawOut = parts.compactMap { $0["text"] as? String }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if rawOut.hasPrefix("```") {
            let lines = rawOut.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            rawOut = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if wantSrt && rawOut.contains("-->") {
            // Also derive clean plain text for .txt from SRT blocks
            let plainLines = rawOut.components(separatedBy: "\n").filter { line in
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.isEmpty { return false }
                if Int(t) != nil { return false }
                if t.contains("-->") { return false }
                return true
            }
            return (plainLines.joined(separator: "\n"), [], rawOut, nil)
        }
        return (rawOut, [], nil, nil)
    }

    /// OpenAI-compatible Chat Completions audio endpoint (Alibaba DashScope Qwen3-ASR-Flash, OpenRouter audio, etc.)
    private func callChatAudioASR(
        audioURL: URL,
        baseUrl: String,
        model: String,
        apiKey: String,
        lang: String,
        wantSrt: Bool
    ) -> (text: String, segments: [(Double, Double, String)], rawSRT: String?, error: String?) {
        let endpoint = baseUrl.hasSuffix("/chat/completions") ? baseUrl : "\(baseUrl)/chat/completions"
        guard let url = URL(string: endpoint),
              let audioData = try? Data(contentsOf: audioURL) else {
            return ("", [], nil, "Invalid Chat Audio endpoint URL or unreadable audio.")
        }

        let b64 = audioData.base64EncodedString()
        let lowBase = baseUrl.lowercased()
        let isDashScope = lowBase.contains("dashscope")
        let audioPayloadData = isDashScope ? "data:audio/mpeg;base64,\(b64)" : b64
        let langHint = (!lang.isEmpty && lang.lowercased() != "auto") ? " Primary language: \(lang)." : " Auto-detect the spoken language (Chinese, English, mixed CN+EN, or any other language)."
        let promptText = "Transcribe this audio with maximum accuracy in its original spoken language. Use full contextual understanding to spell technical terms, brand names, proper nouns, and mixed-language phrases correctly, with natural punctuation.\(langHint) Output ONLY the transcript text with no commentary."

        var bodyObj: [String: Any] = [
            "model": model,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "input_audio",
                            "input_audio": [
                                "data": audioPayloadData,
                                "format": "mp3"
                            ]
                        ],
                        [
                            "type": "text",
                            "text": promptText
                        ]
                    ]
                ]
            ]
        ]
        if model.lowercased().contains("qwen3-asr") {
            bodyObj["asr_options"] = ["enable_itn": true]
        }

        guard let reqBody = try? JSONSerialization.data(withJSONObject: bodyObj) else {
            return ("", [], nil, "Failed to serialize Chat Audio payload.")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        if lowBase.contains("openrouter.ai") {
            req.setValue("https://github.com/lukez42/toolbox", forHTTPHeaderField: "HTTP-Referer")
            req.setValue("Siphon", forHTTPHeaderField: "X-Title")
        }
        req.httpBody = reqBody

        let sem = DispatchSemaphore(value: 0)
        var respData: Data?
        var statusCode = 0
        var respErr: Error?
        URLSession.shared.dataTask(with: req) { d, r, e in
            respData = d
            statusCode = (r as? HTTPURLResponse)?.statusCode ?? 0
            respErr = e
            sem.signal()
        }.resume()
        sem.wait()

        if let err = respErr {
            return ("", [], nil, err.localizedDescription)
        }
        guard let data = respData else {
            return ("", [], nil, "Empty Chat Audio response (HTTP \(statusCode)).")
        }
        if statusCode < 200 || statusCode >= 300 {
            let errBody = String(data: data, encoding: .utf8) ?? "HTTP \(statusCode)"
            return ("", [], nil, "HTTP \(statusCode): \(errBody)")
        }

        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any],
              let content = msg["content"] as? String else {
            return ("", [], nil, "Unexpected Chat Audio response format.")
        }
        return (content.trimmingCharacters(in: .whitespacesAndNewlines), [], nil, nil)
    }
}

// MARK: - Main Entry

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
