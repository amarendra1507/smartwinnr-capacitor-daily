//
//  DocumentSharePromptViewController.swift
//  SmartwinnrCapacitorDaily
//
//  Pre-broadcast informational popup shown before iOS surfaces
//  `RPSystemBroadcastPickerView` when a document-share session begins.
//  Parity with the web `showInlineSharePromptAlert` flow, presented as a
//  centered white alert card (web alert/sheet look) over a dimmed backdrop,
//  coloured from the org theme (`CallStyle`).
//
//  Design goals — idiot-proof, zero ambiguity:
//    - ONE obviously-tappable action: the primary pill CTA pulses + glows so
//      there's no doubt which button starts the flow.
//    - The "Not now" option is a quiet plain-text secondary so it can't be
//      mistaken for the primary action.
//    - A compact, numbered STEP-BY-STEP guide previews the two things the
//      user must do on Apple's next screen (1 pick SmartWinnr, 2 tap Start
//      Broadcast). The little preview chips are small and clearly illustrative
//      so they don't compete with the real CTA.
//    - Explains WHY sharing is needed (the recording already runs from join —
//      this only shares the screen so what they present is captured).
//
//  Supports two modes:
//    - .initial  first-time request
//    - .retry    shown by the recovery flow if the broadcast never started
//                (e.g. the user cancelled Apple's picker)
//
//  All copy goes through `L10n`, keyed by the English text below.
//

import UIKit

protocol DocumentSharePromptDelegate: AnyObject {
    func documentSharePromptDidConfirm()
    func documentSharePromptDidCancel()
}

final class DocumentSharePromptViewController: UIViewController {

    enum Mode {
        case initial
        case retry
    }

    weak var delegate: DocumentSharePromptDelegate?
    var mode: Mode = .initial

    private weak var ctaButton: UIButton?
    // Kept so viewDidLayoutSubviews can pin their preferredMaxLayoutWidth to the
    // real laid-out width — otherwise a multiline label inside the scroll view
    // can size its height at the wrong width and clip the last line.
    private weak var promptTitleLabel: UILabel?
    private weak var promptIntroLabel: UILabel?

    // Org theme accent; neutrals are the web alert's (#1f2937 / #4b5563).
    private var primary: UIColor { CallStyle.theme.primary }
    private var onPrimary: UIColor { CallStyle.theme.primaryContrast }
    private let textTertiary = CallTheme.textMuted.withAlphaComponent(0.8)
    private let hairline = CallTheme.textDark.withAlphaComponent(0.08)

    // Copy shared across both modes. NOTE: the session recording runs
    // automatically from the moment the user joins — this step is only about
    // SHARING the screen so what the user presents is captured with the session.
    // Copy must not imply that recording starts here.
    private enum Copy {
        static var stepsCaption: String { L10n("ON THE NEXT SCREEN, JUST:") }
        static var step1: String { L10n("Make sure \u{201C}ScreenBroadcast\u{201D} is ticked") }
        static var step2: String { L10n("Tap \u{201C}Start Sharing\u{201D}") }
        // After the broadcast starts iOS shows a red recording indicator at the
        // top (and the timer starts) — it never says "sharing started". Apple's
        // sharing box can linger, so tapping the dimmed area outside it dismisses
        // it and returns the user to the role play.
        static var step3: String { L10n("Once you see the red recording dot at the top of the screen, tap the greyed-out area outside the box to close it and return to your role play") }
        static var guidance: String { L10n("Your whole screen is shared, so turn on Do Not Disturb to avoid interruptions.") }
        static var privacy: String { L10n("Your screen is shared only during this role play and stops when you end the session.") }
        static var notNow: String { L10n("Not now") }
        static var mockStartButton: String { L10n("Start Sharing") }
    }

    // Mode-dependent copy.
    private var titleText: String {
        mode == .retry ? L10n("Let\u{2019}s try that again") : L10n("Ready to Share Your Screen")
    }
    private var introText: String {
        mode == .retry
            ? L10n("Screen sharing didn\u{2019}t start, so what you present isn\u{2019}t being shared yet. This role play needs your screen shared so the avatar can follow along.")
            : L10n("This role play uses a shareable document, so please share your screen. That way the avatar can follow what you present and your session is captured correctly.")
    }
    private var ctaText: String {
        mode == .retry ? L10n("Try again") : L10n("Share Screen to Continue")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        isModalInPresentation = true
        view.backgroundColor = CallTheme.glass(0.55)
        setupUI()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startCtaPulse()

    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Pin each multiline label's wrap width to its actual width so it reports
        // the correct (taller) intrinsic height and never clips its last line.
        // Guarded so it only relayouts when the width actually changed (no loop).
        var needsRelayout = false
        for label in [promptTitleLabel, promptIntroLabel].compactMap({ $0 }) {
            let width = label.bounds.width
            if width > 0 && abs(label.preferredMaxLayoutWidth - width) > 0.5 {
                label.preferredMaxLayoutWidth = width
                needsRelayout = true
            }
        }
        if needsRelayout {
            view.layoutIfNeeded()
        }
    }
    

    /// Gentle, infinite scale pulse on the CTA so the user's eye is drawn to the
    /// one button they should tap — the single clearest signal that this (and
    /// not the small preview pill or "Not now") is the action.
    private func startCtaPulse() {
        guard let cta = ctaButton else { return }
        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 1.0
        pulse.toValue = 1.035
        pulse.duration = 0.9
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cta.layer.add(pulse, forKey: "ctaPulse")
    }

    private func setupUI() {
        // Shadow wrapper (can't clip) + rounded card (clips content).
        let shadowView = UIView()
        shadowView.backgroundColor = .clear
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowOpacity = 0.28
        shadowView.layer.shadowRadius = 24
        shadowView.layer.shadowOffset = CGSize(width: 0, height: 8)
        shadowView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(shadowView)

        let card = UIView()
        card.backgroundColor = .white
        card.layer.cornerRadius = 18
        card.layer.masksToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        shadowView.addSubview(card)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.showsVerticalScrollIndicator = false
        card.addSubview(scroll)

        let badge = makeIconBadge()

        let titleLabel = UILabel()
        titleLabel.text = titleText
        titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        titleLabel.textColor = CallTheme.textDark
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)

        let introLabel = UILabel()
        introLabel.text = introText
        introLabel.font = .systemFont(ofSize: 14, weight: .regular)
        introLabel.textColor = CallTheme.textMuted
        introLabel.textAlignment = .center
        introLabel.numberOfLines = 0
        introLabel.lineBreakMode = .byWordWrapping
        // Never truncate the intro — it must wrap to its full height (the scroll
        // view absorbs any overflow on short screens).
        introLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        self.promptTitleLabel = titleLabel
        self.promptIntroLabel = introLabel

        let stepsGuide = makeStepsGuide()

        let guidanceLabel = UILabel()
        guidanceLabel.text = Copy.guidance
        guidanceLabel.font = .systemFont(ofSize: 12, weight: .regular)
        guidanceLabel.textColor = textTertiary
        guidanceLabel.textAlignment = .center
        guidanceLabel.numberOfLines = 0

        let privacyRow = makePrivacyRow()

        // The ONE unmistakable action: primary pill + soft glow + pulse.
        let cta = UIButton(type: .system)
        cta.backgroundColor = primary
        cta.setTitle(ctaText, for: .normal)
        cta.setTitleColor(onPrimary, for: .normal)
        cta.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        cta.titleLabel?.adjustsFontSizeToFitWidth = true
        cta.titleLabel?.minimumScaleFactor = 0.8
        cta.contentEdgeInsets = UIEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)
        cta.layer.cornerRadius = 25
        cta.layer.shadowColor = primary.cgColor
        cta.layer.shadowOpacity = 0.35
        cta.layer.shadowRadius = 12
        cta.layer.shadowOffset = CGSize(width: 0, height: 6)
        cta.addTarget(self, action: #selector(ctaTapped), for: .touchUpInside)
        cta.translatesAutoresizingMaskIntoConstraints = false
        cta.heightAnchor.constraint(equalToConstant: 50).isActive = true
        self.ctaButton = cta

        // Quiet secondary — plain text, no fill, clearly not the main action.
        let notNowButton = UIButton(type: .system)
        notNowButton.setTitle(Copy.notNow, for: .normal)
        notNowButton.setTitleColor(CallTheme.textMuted, for: .normal)
        notNowButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        notNowButton.addTarget(self, action: #selector(notNowTapped), for: .touchUpInside)
        notNowButton.translatesAutoresizingMaskIntoConstraints = false
        notNowButton.heightAnchor.constraint(equalToConstant: 36).isActive = true

        let stack = UIStackView(arrangedSubviews: [badge, titleLabel, introLabel, stepsGuide, guidanceLabel, privacyRow, cta, notNowButton])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 16
        stack.setCustomSpacing(16, after: badge)
        stack.setCustomSpacing(10, after: titleLabel)
        stack.setCustomSpacing(20, after: introLabel)
        stack.setCustomSpacing(12, after: stepsGuide)
        stack.setCustomSpacing(16, after: guidanceLabel)
        stack.setCustomSpacing(22, after: privacyRow)
        stack.setCustomSpacing(6, after: cta)
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        // Prefer 400pt wide, shrink to 20pt margins on narrow screens; cap height
        // at 90% of the safe area and scroll internally beyond that.
        let preferredWidth = shadowView.widthAnchor.constraint(equalToConstant: 400)
        preferredWidth.priority = .defaultHigh
        let hugHeight = scroll.heightAnchor.constraint(equalTo: scroll.contentLayoutGuide.heightAnchor)
        hugHeight.priority = .defaultHigh

        NSLayoutConstraint.activate([
            shadowView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            shadowView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            shadowView.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            shadowView.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            shadowView.heightAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.heightAnchor, multiplier: 0.9),
            preferredWidth,

            card.topAnchor.constraint(equalTo: shadowView.topAnchor),
            card.bottomAnchor.constraint(equalTo: shadowView.bottomAnchor),
            card.leadingAnchor.constraint(equalTo: shadowView.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: shadowView.trailingAnchor),

            scroll.topAnchor.constraint(equalTo: card.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            hugHeight,

            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 28),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -24)
        ])
    }

    /// Soft primary-tinted icon badge at the top of the card.
    private func makeIconBadge() -> UIView {
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let badge = UIView()
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.backgroundColor = primary.withAlphaComponent(0.1)
        badge.layer.cornerRadius = 28
        badge.layer.masksToBounds = true
        badge.widthAnchor.constraint(equalToConstant: 56).isActive = true
        badge.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let icon = UIImageView(image: UIImage(systemName: "airplayvideo"))
        icon.tintColor = primary
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 28).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 28).isActive = true
        badge.addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: badge.centerYAnchor)
        ])

        container.addSubview(badge)
        NSLayoutConstraint.activate([
            badge.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            badge.topAnchor.constraint(equalTo: container.topAnchor),
            badge.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    /// Short privacy-reassurance row: lock icon + one honest sentence about what
    /// is shared and for how long.
    private func makePrivacyRow() -> UIView {
        let lock = UIImageView(image: UIImage(systemName: "lock.fill"))
        lock.tintColor = textTertiary
        lock.contentMode = .scaleAspectFit
        lock.translatesAutoresizingMaskIntoConstraints = false
        lock.widthAnchor.constraint(equalToConstant: 14).isActive = true
        lock.heightAnchor.constraint(equalToConstant: 14).isActive = true
        lock.setContentHuggingPriority(.required, for: .horizontal)

        let label = UILabel()
        label.text = Copy.privacy
        label.font = .systemFont(ofSize: 12, weight: .regular)
        label.textColor = textTertiary
        label.numberOfLines = 0

        let row = UIStackView(arrangedSubviews: [lock, label])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    // MARK: - Step-by-step guide

    /// Compact, numbered preview of what the user must do on Apple's next
    /// screen. Small illustrative chips (NOT full-size buttons) sit beside each
    /// step so they read as "here's what it'll look like", never as the action
    /// to tap right now.
    private func makeStepsGuide() -> UIView {
        let card = UIView()
        card.backgroundColor = CallTheme.pageBackground
        card.layer.cornerRadius = 14
        card.layer.borderWidth = 1
        card.layer.borderColor = hairline.cgColor
        card.layer.masksToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false

        let caption = UILabel()
        caption.attributedText = NSAttributedString(
            string: Copy.stepsCaption,
            attributes: [.kern: 0.8]
        )
        caption.font = .systemFont(ofSize: 11, weight: .bold)
        caption.textColor = textTertiary

        let step1 = makeStepRow(number: 1, text: Copy.step1, accessory: makeExtensionChip())
        let step2 = makeStepRow(number: 2, text: Copy.step2, accessory: makeStartPill())
        let step3 = makeStepRow(number: 3, text: Copy.step3, accessory: makeTapHintChip())

        let content = UIStackView(arrangedSubviews: [caption, step1, step2, step3])
        content.axis = .vertical
        content.alignment = .fill
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)

        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])

        return card
    }

    private func makeStepRow(number: Int, text: String, accessory: UIView? = nil) -> UIView {
        let badge = makeStepNumber(number)

        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = CallTheme.textDark
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Never clip the instruction vertically — it must wrap to as many lines
        // as needed rather than truncate.
        label.setContentCompressionResistancePriority(.required, for: .vertical)

        var arranged: [UIView] = [badge, label]
        if let accessory = accessory {
            accessory.setContentHuggingPriority(.required, for: .horizontal)
            accessory.setContentCompressionResistancePriority(.required, for: .horizontal)
            arranged.append(accessory)
        }

        let row = UIStackView(arrangedSubviews: arranged)
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    /// Step 3 illustrative chip: a small "tap outside" hint icon.
    private func makeTapHintChip() -> UIView {
        let icon = UIImageView(image: UIImage(systemName: "hand.tap.fill"))
        icon.tintColor = primary
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 20).isActive = true
        return icon
    }

    /// Small primary number badge (1, 2, …).
    private func makeStepNumber(_ number: Int) -> UIView {
        let badge = UIView()
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.backgroundColor = primary
        badge.layer.cornerRadius = 12
        badge.layer.masksToBounds = true
        badge.widthAnchor.constraint(equalToConstant: 24).isActive = true
        badge.heightAnchor.constraint(equalToConstant: 24).isActive = true
        badge.setContentHuggingPriority(.required, for: .horizontal)

        let label = UILabel()
        label.text = "\(number)"
        label.font = .systemFont(ofSize: 13, weight: .bold)
        label.textColor = onPrimary
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: badge.centerYAnchor)
        ])
        return badge
    }

    /// Resolves the host app's icon (the same glyph iOS shows next to
    /// "ScreenBroadcast" in the picker) via the bundle's icon manifest.
    private func appIconImage() -> UIImage? {
        guard let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String],
              let lastName = files.last else { return nil }
        return UIImage(named: lastName)
    }

    /// Step 1 illustrative chip: the real app icon (matching what shows next to
    /// "ScreenBroadcast" in the picker) + checkmark = "it's selected".
    private func makeExtensionChip() -> UIView {
        let appIcon: UIView
        if let icon = appIconImage() {
            let iv = UIImageView(image: icon)
            iv.contentMode = .scaleAspectFill
            iv.translatesAutoresizingMaskIntoConstraints = false
            iv.layer.cornerRadius = 5
            iv.layer.masksToBounds = true
            appIcon = iv
        } else {
            // Fallback: a drawn primary tile with "S", close to the real glyph.
            let tile = UIView()
            tile.translatesAutoresizingMaskIntoConstraints = false
            tile.backgroundColor = primary
            tile.layer.cornerRadius = 5
            tile.layer.masksToBounds = true

            let letter = UILabel()
            letter.text = "S"
            letter.font = .boldSystemFont(ofSize: 13)
            letter.textColor = onPrimary
            letter.textAlignment = .center
            letter.translatesAutoresizingMaskIntoConstraints = false
            tile.addSubview(letter)
            NSLayoutConstraint.activate([
                letter.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
                letter.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
            ])
            appIcon = tile
        }
        appIcon.widthAnchor.constraint(equalToConstant: 22).isActive = true
        appIcon.heightAnchor.constraint(equalToConstant: 22).isActive = true

        let check = UIImageView(image: UIImage(systemName: "checkmark"))
        check.tintColor = primary
        check.contentMode = .scaleAspectFit
        check.translatesAutoresizingMaskIntoConstraints = false
        check.widthAnchor.constraint(equalToConstant: 14).isActive = true
        check.heightAnchor.constraint(equalToConstant: 14).isActive = true

        let chip = UIStackView(arrangedSubviews: [appIcon, check])
        chip.axis = .horizontal
        chip.alignment = .center
        chip.spacing = 6
        chip.translatesAutoresizingMaskIntoConstraints = false
        return chip
    }

    /// Step 2 illustrative chip: a SMALL primary "Start Sharing" pill —
    /// mirrors the button the user will tap, but small and inside the step so
    /// it never competes with the real CTA below.
    private func makeStartPill() -> UIView {
        let pill = UIView()
        pill.translatesAutoresizingMaskIntoConstraints = false
        pill.backgroundColor = primary
        pill.layer.cornerRadius = 11
        pill.layer.masksToBounds = true

        let label = UILabel()
        label.text = Copy.mockStartButton
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = onPrimary
        label.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: pill.topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -5),
            label.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -10)
        ])
        return pill
    }

    @objc private func ctaTapped() {
        dismiss(animated: true) { [weak self] in
            self?.delegate?.documentSharePromptDidConfirm()
        }
    }

    @objc private func notNowTapped() {
        dismiss(animated: true) { [weak self] in
            self?.delegate?.documentSharePromptDidCancel()
        }
    }
}
