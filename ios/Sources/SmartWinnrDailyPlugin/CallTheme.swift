//
//  CallTheme.swift
//  SmartwinnrCapacitorDaily
//
//  One place for the call UI's colours, branding and text, so the native screens
//  match the app's web role-play screen. The app passes its org theme (the
//  `--ion-color-*` CSS variables), the org logo, the role-play background and the
//  translated labels in `joinCall`; anything left out falls back to the old
//  SmartWinnr blue and English text, so older app builds keep working.
//

import UIKit
import WebKit

// MARK: - Colours

struct CallTheme {
    var primary: UIColor
    var primaryShade: UIColor
    var primaryTint: UIColor
    var primaryContrast: UIColor
    var gradientTop: UIColor
    var gradientBottom: UIColor

    static let fallbackPrimary = UIColor(red: 0, green: 0, blue: 201.0 / 255.0, alpha: 1)

    static let `default` = CallTheme(dict: nil)

    /// Reads the `theme` join option. Each value may be a hex colour (`#0000c9`,
    /// `#00c`, `#0000c9ff`) or `rgb(…)`/`rgba(…)`, the forms `getComputedStyle`
    /// returns for the app's CSS variables.
    init(dict: [String: Any]?) {
        func color(_ key: String) -> UIColor? {
            guard let raw = dict?[key] as? String else { return nil }
            return UIColor(cssColor: raw)
        }
        let primary = color("primary") ?? CallTheme.fallbackPrimary
        self.primary = primary
        self.primaryShade = color("primaryShade") ?? primary.mixed(with: .black, amount: 0.12)
        self.primaryTint = color("primaryTint") ?? primary.mixed(with: .white, amount: 0.1)
        self.primaryContrast = color("primaryContrast") ?? .white
        self.gradientTop = color("gradientTop") ?? self.primaryTint
        self.gradientBottom = color("gradientBottom") ?? self.primaryShade
    }

    // Fixed colours shared with the web screen. Speaking/thinking deliberately do
    // not follow the theme so they read on any org colour.
    static let speaking = UIColor(hex: 0x22C55E)
    static let thinking = UIColor(hex: 0xFBBF24)
    static let thinkingDots = UIColor(hex: 0x78350F)
    static let danger = UIColor(hex: 0xDC2626)
    static let overTimeProgress = UIColor(hex: 0xF87171)
    static let slate900 = UIColor(hex: 0x0F172A)
    static let slate800 = UIColor(hex: 0x1E293B)
    static let pageBackground = UIColor(hex: 0xF5F5F5)
    static let textDark = UIColor(hex: 0x1F2937)
    static let textMuted = UIColor(hex: 0x4B5563)

    /// Dark glass used by the call bar, dock and pills over the themed stage.
    static func glass(_ alpha: CGFloat) -> UIColor { slate900.withAlphaComponent(alpha) }
    static func whiteAlpha(_ alpha: CGFloat) -> UIColor { UIColor.white.withAlphaComponent(alpha) }

    /// 150deg stage gradient: gradient-top → primary (45%) → gradient-bottom.
    var stageColors: [CGColor] { [gradientTop.cgColor, primary.cgColor, gradientBottom.cgColor] }
    var stageLocations: [NSNumber] { [0, 0.45, 1] }
}

/// Text that is not a colour: who the AI is, the org logo and the background.
struct CallBranding {
    var orgLogoURL: String?
    var backgroundImageURL: String?
    var aiSubtitle: String?
    var levelName: String?
    var languageName: String?

    init(dict: [String: Any]? = nil) {
        func string(_ key: String) -> String? {
            guard let value = dict?[key] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        orgLogoURL = string("orgLogoURL")
        backgroundImageURL = string("backgroundImageURL")
        aiSubtitle = string("aiSubtitle")
        levelName = string("levelName")
        languageName = string("languageName")
    }

    /// The call bar's second line: persona line, then the level.
    var callBarSubtitle: String? {
        let parts = [aiSubtitle, levelName].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Process-wide style for the call currently on screen. Only one call UI exists
/// at a time; the plugin sets this in `joinCall` before presenting it.
enum CallStyle {
    static var theme = CallTheme.default
    static var branding = CallBranding()
    static var labels: [String: String] = [:]
}

/// A view backed by a CAGradientLayer, so the gradient follows Auto Layout.
final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradientLayer: CAGradientLayer { layer as! CAGradientLayer }

    func setColors(_ colors: [UIColor], locations: [NSNumber]? = nil) {
        gradientLayer.colors = colors.map { $0.cgColor }
        gradientLayer.locations = locations
    }
}

// MARK: - Text

/// Translated label for an English source string, from the `labels` join option.
/// `{{name}}`-style placeholders are filled from `params`.
func L10n(_ english: String, _ params: [String: String] = [:]) -> String {
    var text = CallStyle.labels[english] ?? english
    for (key, value) in params {
        text = text.replacingOccurrences(of: "{{\(key)}}", with: value)
    }
    return text
}

// MARK: - Colour helpers

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }

    /// Parses `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb(r, g, b)`, `rgba(r, g, b, a)`
    /// and the bare `r, g, b` form used by the `--ion-color-*-rgb` variables.
    convenience init?(cssColor raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return nil }

        if value.hasPrefix("#") {
            var hex = String(value.dropFirst())
            if hex.count == 3 || hex.count == 4 {
                hex = hex.map { "\($0)\($0)" }.joined()
            }
            guard hex.count == 6 || hex.count == 8, let number = UInt64(hex, radix: 16) else { return nil }
            if hex.count == 6 {
                self.init(hex: UInt32(number))
            } else {
                self.init(hex: UInt32(number >> 8), alpha: CGFloat(number & 0xFF) / 255)
            }
            return
        }

        var body = value
        if let open = value.firstIndex(of: "("), let close = value.lastIndex(of: ")") {
            body = String(value[value.index(after: open)..<close])
        }
        let parts = body.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" })
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count >= 3 else { return nil }
        let alpha = parts.count >= 4 ? CGFloat(parts[3]) : 1
        self.init(red: CGFloat(parts[0]) / 255, green: CGFloat(parts[1]) / 255, blue: CGFloat(parts[2]) / 255, alpha: alpha)
    }

    /// Linear mix towards `other` (0 = self, 1 = other).
    func mixed(with other: UIColor, amount: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * amount,
                       green: g1 + (g2 - g1) * amount,
                       blue: b1 + (b2 - b1) * amount,
                       alpha: a1 + (a2 - a1) * amount)
    }
}

// MARK: - Images

/// Loads remote images for the call UI, including SVG (org logos and role-play
/// backgrounds are often SVG, which UIImage cannot decode). Results are cached for
/// the life of the process.
final class CallImageLoader {
    static let shared = CallImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private var svgRenderers: [SVGSnapshotRenderer] = []

    func load(_ urlString: String?, svgSize: CGSize = CGSize(width: 600, height: 600), completion: @escaping (UIImage?) -> Void) {
        guard let urlString = urlString, let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        let key = "\(urlString)|\(Int(svgSize.width))x\(Int(svgSize.height))" as NSString
        if let cached = cache.object(forKey: key) {
            completion(cached)
            return
        }

        URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            guard let self = self, error == nil, let data = data else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            if let image = UIImage(data: data) {
                self.cache.setObject(image, forKey: key)
                DispatchQueue.main.async { completion(image) }
                return
            }
            let mime = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
            let looksLikeSVG = mime.contains("svg") || url.pathExtension.lowercased() == "svg"
                || String(data: data.prefix(512), encoding: .utf8)?.contains("<svg") == true
            guard looksLikeSVG else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { completion(nil); return }
                let renderer = SVGSnapshotRenderer()
                self.svgRenderers.append(renderer)
                renderer.render(svgData: data, size: svgSize) { [weak self, weak renderer] image in
                    if let image = image { self?.cache.setObject(image, forKey: key) }
                    self?.svgRenderers.removeAll { $0 === renderer }
                    completion(image)
                }
            }
        }.resume()
    }
}

/// Rasterises an SVG by loading it in an off-screen WKWebView and snapshotting it
/// with a transparent background. Main thread only.
private final class SVGSnapshotRenderer: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var completion: ((UIImage?) -> Void)?
    private var size: CGSize = .zero

    func render(svgData: Data, size: CGSize, completion: @escaping (UIImage?) -> Void) {
        self.size = size
        self.completion = completion
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.navigationDelegate = self
        self.webView = webView

        let base64 = svgData.base64EncodedString()
        let html = """
        <html><head><meta name="viewport" content="width=\(Int(size.width)),initial-scale=1">
        <style>html,body{margin:0;padding:0;background:transparent;width:100%;height:100%;}
        img{width:100%;height:100%;object-fit:contain;display:block;}</style></head>
        <body><img src="data:image/svg+xml;base64,\(base64)"></body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)

        // Never hang the caller if the page never finishes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            self?.finish(nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Give the image decode a moment before snapshotting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self = self, let webView = self.webView else { return }
            let config = WKSnapshotConfiguration()
            config.rect = CGRect(origin: .zero, size: self.size)
            webView.takeSnapshot(with: config) { [weak self] image, _ in
                self?.finish(image)
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(nil)
    }

    private func finish(_ image: UIImage?) {
        guard let completion = completion else { return }
        self.completion = nil
        webView?.navigationDelegate = nil
        webView = nil
        completion(image)
    }
}

extension UIImage {
    /// The image as a solid white mark that keeps its alpha (the web screen's
    /// `feColorMatrix` trick for showing any org logo on the themed stage).
    func whiteMark() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let rect = CGRect(origin: .zero, size: size)
            draw(in: rect)
            context.cgContext.setBlendMode(.sourceIn)
            UIColor.white.setFill()
            context.fill(rect)
        }
    }
}

/// A circular image of a name's initials on the theme colour, for people with no
/// profile photo.
func callInitialsImage(for name: String, size: CGFloat = 80) -> UIImage {
    let initials = name.components(separatedBy: " ").prefix(2).compactMap { $0.first }.map { String($0).uppercased() }.joined()
    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    return UIGraphicsImageRenderer(size: rect.size).image { context in
        let theme = CallStyle.theme
        let colors = [theme.primaryTint.cgColor, theme.primaryShade.cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size, y: size), options: [])
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size * 0.4, weight: .bold),
            .foregroundColor: UIColor.white
        ]
        let textSize = initials.size(withAttributes: attrs)
        initials.draw(in: CGRect(x: (size - textSize.width) / 2, y: (size - textSize.height) / 2,
                                 width: textSize.width, height: textSize.height), withAttributes: attrs)
    }
}
