//
//  RoleplayStageView.swift
//  SmartwinnrCapacitorDaily
//
//  The themed backdrop behind the call, matching the web role-play stage
//  (two-way-coaching .tw-bg + logo-pattern):
//   - no background photo: theme gradient, two soft glows and a dotted grain;
//   - with a photo: the photo recoloured to the theme (CSS `mix-blend-mode: color`,
//     done here with Core Image) under a dark wash;
//   - on both: a faint white org-logo pattern in the side margins and bottom band.
//     The logo is never rotated.
//

import UIKit
import CoreImage

final class RoleplayStageView: UIView {

    private let baseGradient = CAGradientLayer()
    private let bottomFade = CAGradientLayer()
    private let glowA = CAGradientLayer()
    private let glowB = CAGradientLayer()
    private let grainLayer = CALayer()
    private let grainMask = CAGradientLayer()

    private let photoView = UIImageView()
    private let photoWash = CAGradientLayer()
    private let photoThemeWash = CAGradientLayer()

    private let logoPatternView = UIImageView()

    private var photo: UIImage?
    private var logoMark: UIImage?
    private var lastRenderedSize: CGSize = .zero
    private let renderQueue = DispatchQueue(label: "RoleplayStageView.render", qos: .userInitiated)

    /// True once a background photo has loaded; the dock fade uses a darker tone then.
    private(set) var hasPhoto = false
    var onPhotoStateChanged: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        let theme = CallStyle.theme
        backgroundColor = theme.primaryShade

        baseGradient.colors = theme.stageColors
        baseGradient.locations = theme.stageLocations
        Self.apply150Degrees(to: baseGradient)
        layer.addSublayer(baseGradient)

        for (glow, color) in [(glowA, UIColor.white.withAlphaComponent(0.16)),
                              (glowB, theme.primaryTint.withAlphaComponent(0.55))] {
            glow.type = .radial
            glow.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
            glow.locations = [0, 0.62]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            layer.addSublayer(glow)
        }

        grainLayer.opacity = 0.35
        grainLayer.backgroundColor = UIColor(patternImage: Self.grainTile()).cgColor
        grainMask.colors = [UIColor.black.cgColor, UIColor.clear.cgColor]
        grainMask.locations = [0, 0.7]
        grainLayer.mask = grainMask
        layer.addSublayer(grainLayer)

        photoView.contentMode = .scaleAspectFill
        photoView.clipsToBounds = true
        photoView.isHidden = true
        addSubview(photoView)

        photoThemeWash.colors = [theme.primary.withAlphaComponent(0.3).cgColor,
                                 theme.primaryShade.withAlphaComponent(0.38).cgColor]
        Self.apply150Degrees(to: photoThemeWash)
        photoThemeWash.isHidden = true
        layer.addSublayer(photoThemeWash)

        let ink = UIColor(red: 10 / 255, green: 14 / 255, blue: 24 / 255, alpha: 1)
        photoWash.colors = [ink.withAlphaComponent(0.08).cgColor,
                            ink.withAlphaComponent(0.22).cgColor,
                            ink.withAlphaComponent(0.5).cgColor]
        photoWash.locations = [0, 0.55, 1]
        photoWash.isHidden = true
        layer.addSublayer(photoWash)

        bottomFade.colors = [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.3).cgColor]
        layer.addSublayer(bottomFade)

        logoPatternView.alpha = 0.12
        logoPatternView.contentMode = .topLeft
        addSubview(logoPatternView)

        loadBranding()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        baseGradient.frame = bounds
        bottomFade.frame = bounds
        grainLayer.frame = bounds
        grainMask.frame = grainLayer.bounds
        photoView.frame = bounds
        photoWash.frame = bounds
        photoThemeWash.frame = bounds
        logoPatternView.frame = bounds

        // Glows sized from the longer side (CSS vmax).
        let vmax = max(bounds.width, bounds.height)
        let sizeA = vmax * 0.5
        glowA.frame = CGRect(x: bounds.width * 0.05, y: -bounds.height * 0.25, width: sizeA, height: sizeA)
        let sizeB = vmax * 0.55
        glowB.frame = CGRect(x: bounds.width * 1.2 - sizeB, y: bounds.height * 0.3, width: sizeB, height: sizeB)

        CATransaction.commit()

        if bounds.size != lastRenderedSize, bounds.width > 0, bounds.height > 0 {
            lastRenderedSize = bounds.size
            renderLogoPattern()
            renderTonedPhoto()
        }
    }

    // MARK: - Branding

    private func loadBranding() {
        let branding = CallStyle.branding
        if let logoURL = branding.orgLogoURL {
            CallImageLoader.shared.load(logoURL, svgSize: CGSize(width: 264, height: 68)) { [weak self] image in
                guard let self = self, let image = image else { return }
                self.logoMark = image.logoKnockoutMark()
                self.renderLogoPattern()
            }
        }
        if let backgroundURL = branding.backgroundImageURL {
            CallImageLoader.shared.load(backgroundURL, svgSize: CGSize(width: 1200, height: 1200)) { [weak self] image in
                guard let self = self, let image = image else { return }
                self.photo = image
                self.renderTonedPhoto()
            }
        }
    }

    private func renderTonedPhoto() {
        guard let photo = photo, bounds.width > 0, bounds.height > 0 else { return }
        let size = bounds.size
        let theme = CallStyle.theme
        renderQueue.async { [weak self] in
            let toned = Self.toneImage(photo, to: size, theme: theme)
            DispatchQueue.main.async {
                guard let self = self, let toned = toned else { return }
                self.photoView.image = toned
                self.setPhotoVisible(true)
            }
        }
    }

    private func setPhotoVisible(_ visible: Bool) {
        hasPhoto = visible
        photoView.isHidden = !visible
        photoWash.isHidden = !visible
        photoThemeWash.isHidden = !visible
        glowA.isHidden = visible
        glowB.isHidden = visible
        grainLayer.isHidden = visible
        onPhotoStateChanged?(visible)
    }

    private func renderLogoPattern() {
        guard let mark = logoMark, bounds.width > 0, bounds.height > 0 else { return }
        let compact = bounds.width < 768
        let logoSize = compact ? CGSize(width: 88, height: 22) : CGSize(width: 132, height: 34)
        let rowGap: CGFloat = compact ? 84 : 118
        let colGap: CGFloat = compact ? 112 : 176
        let offset: CGFloat = compact ? 98 : 148
        let rows = 10, cols = 9

        let gridWidth = CGFloat(cols) * logoSize.width + CGFloat(cols - 1) * colGap + offset
        let gridHeight = CGFloat(rows) * logoSize.height + CGFloat(rows - 1) * rowGap
        let origin = CGPoint(x: (bounds.width - gridWidth) / 2, y: (bounds.height - gridHeight) / 2)

        // `contain` fit of the logo inside its slot.
        let scale = min(logoSize.width / mark.size.width, logoSize.height / mark.size.height)
        let drawSize = CGSize(width: mark.size.width * scale, height: mark.size.height * scale)

        let pattern = UIGraphicsImageRenderer(size: bounds.size).image { _ in
            for row in 0..<rows {
                let y = origin.y + CGFloat(row) * (logoSize.height + rowGap)
                let rowX = origin.x + (row % 2 == 1 ? offset : 0)
                for col in 0..<cols {
                    let x = rowX + CGFloat(col) * (logoSize.width + colGap)
                    let rect = CGRect(x: x + (logoSize.width - drawSize.width) / 2,
                                      y: y + (logoSize.height - drawSize.height) / 2,
                                      width: drawSize.width, height: drawSize.height)
                    guard rect.intersects(CGRect(origin: .zero, size: bounds.size)) else { continue }
                    mark.draw(in: rect)
                }
            }
        }
        logoPatternView.image = pattern
        logoPatternView.layer.mask = Self.logoMask(for: bounds, compact: compact)
    }

    // MARK: - Drawing helpers

    /// CSS `linear-gradient(150deg, …)`: the line runs top-left-ish to bottom-right-ish.
    static func apply150Degrees(to gradient: CAGradientLayer) {
        gradient.startPoint = CGPoint(x: 0.25, y: 0.067)
        gradient.endPoint = CGPoint(x: 0.75, y: 0.933)
    }

    /// Side margins (13% each) plus the bottom 26% on wide screens; top and bottom
    /// 22% bands on phones. Never behind the call content.
    private static func logoMask(for bounds: CGRect, compact: Bool) -> CALayer {
        let mask = CALayer()
        mask.frame = bounds
        let black = UIColor.black.cgColor
        let clear = UIColor.clear.cgColor

        if compact {
            let bands = CAGradientLayer()
            bands.frame = bounds
            bands.colors = [black, clear, clear, black]
            bands.locations = [0, 0.22, 0.78, 1]
            mask.addSublayer(bands)
        } else {
            let sides = CAGradientLayer()
            sides.frame = bounds
            sides.startPoint = CGPoint(x: 0, y: 0.5)
            sides.endPoint = CGPoint(x: 1, y: 0.5)
            sides.colors = [black, clear, clear, black]
            sides.locations = [0, 0.13, 0.87, 1]
            mask.addSublayer(sides)

            let bottom = CAGradientLayer()
            bottom.frame = bounds
            bottom.colors = [clear, clear, black]
            bottom.locations = [0, 0.74, 1]
            mask.addSublayer(bottom)
        }
        return mask
    }

    /// 22pt tile with one 1pt dot, for the grain texture.
    private static func grainTile() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22)).image { context in
            UIColor.white.withAlphaComponent(0.12).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 10, y: 10, width: 2, height: 2))
        }
    }

    /// Aspect-fills the photo to `size`, then keeps its luminance and takes hue and
    /// saturation from the theme gradient (CIColorBlendMode = CSS `mix-blend-mode: color`).
    private static func toneImage(_ photo: UIImage, to size: CGSize, theme: CallTheme) -> UIImage? {
        let pixelScale: CGFloat = min(UIScreen.main.scale, 2)
        let target = CGSize(width: size.width * pixelScale, height: size.height * pixelScale)

        let fillScale = max(target.width / photo.size.width, target.height / photo.size.height)
        let drawSize = CGSize(width: photo.size.width * fillScale, height: photo.size.height * fillScale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let filled = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            photo.draw(in: CGRect(x: (target.width - drawSize.width) / 2, y: (target.height - drawSize.height) / 2,
                                  width: drawSize.width, height: drawSize.height))
        }

        let gradient = UIGraphicsImageRenderer(size: target, format: format).image { context in
            let colors = theme.stageColors as CFArray
            guard let cgGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.45, 1]) else { return }
            context.cgContext.drawLinearGradient(cgGradient,
                                                 start: CGPoint(x: target.width * 0.25, y: target.height * 0.067),
                                                 end: CGPoint(x: target.width * 0.75, y: target.height * 0.933),
                                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        guard let background = CIImage(image: filled), let source = CIImage(image: gradient),
              let filter = CIFilter(name: "CIColorBlendMode") else { return filled }
        filter.setValue(source, forKey: kCIInputImageKey)
        filter.setValue(background, forKey: kCIInputBackgroundImageKey)
        guard let output = filter.outputImage else { return filled }
        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(output, from: background.extent) else { return filled }
        return UIImage(cgImage: cgImage, scale: pixelScale, orientation: .up)
    }
}

extension UIImage {
    /// The web logo-pattern filter: dark ink becomes opaque white and light areas
    /// (such as a white box behind a JPG logo) drop out, then the result keeps the
    /// source alpha. alpha = clamp(2 - (0.43 r + 1.43 g + 0.14 b)) * sourceAlpha.
    func logoKnockoutMark() -> UIImage {
        guard let cgImage = cgImage else { return whiteMark() }
        let width = cgImage.width, height = cgImage.height
        let bytesPerRow = width * 4
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        // The context owns its buffer, so no Swift array pointer outlives its scope.
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo),
              let data = context.data else {
            return whiteMark()
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let rowBytes = context.bytesPerRow
        let pixels = data.bindMemory(to: UInt8.self, capacity: rowBytes * height)
        for y in 0..<height {
            for x in 0..<width {
                let index = y * rowBytes + x * 4
                let alpha = CGFloat(pixels[index + 3]) / 255
                guard alpha > 0 else { continue }
                // Un-premultiply to read the real colour.
                let r = CGFloat(pixels[index]) / 255 / alpha
                let g = CGFloat(pixels[index + 1]) / 255 / alpha
                let b = CGFloat(pixels[index + 2]) / 255 / alpha
                let ink = max(0, min(1, 2 - (0.43 * r + 1.43 * g + 0.14 * b)))
                let outAlpha = UInt8(max(0, min(255, (ink * alpha * 255).rounded())))
                // White, premultiplied.
                pixels[index] = outAlpha
                pixels[index + 1] = outAlpha
                pixels[index + 2] = outAlpha
                pixels[index + 3] = outAlpha
            }
        }

        guard let output = context.makeImage() else { return whiteMark() }
        return UIImage(cgImage: output, scale: scale, orientation: imageOrientation)
    }
}
