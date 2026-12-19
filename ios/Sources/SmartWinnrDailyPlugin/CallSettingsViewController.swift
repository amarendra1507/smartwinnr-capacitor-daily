//
//  CallSettingsViewController.swift
//  SmartwinnrCapacitorDaily
//

import UIKit
import Daily
import AVFoundation

class CallSettingsViewController: UIViewController {

    private let callClient: CallClient
    private var lastNetworkQuality: String
    private let isAudioModeOnly: Bool

    /// Colours for a status badge, matching the web precall chips: green when
    /// good, amber (with dark text) when poor, red when very poor.
    private enum StatusTone {
        case good, warning, bad, neutral

        var fill: UIColor {
            switch self {
            case .good: return CallTheme.speaking
            case .warning: return CallTheme.thinking
            case .bad: return CallTheme.danger
            case .neutral: return CallTheme.textMuted.withAlphaComponent(0.15)
            }
        }

        var text: UIColor {
            switch self {
            case .good, .bad: return .white
            case .warning: return CallTheme.textDark
            case .neutral: return CallTheme.textMuted
            }
        }
    }

    private var connectivityLabel: UILabel?
    private var connectivityBadge: UIView?
    private var qualityLabel: UILabel?
    private var qualityBadge: UIView?
    private var lastCheckedLabel: UILabel?
    private var refreshButton: UIButton?
    private var networkCheckTime: Date = Date()
    private var countdownTimer: Timer?

    init(callClient: CallClient, networkQuality: String, isAudioModeOnly: Bool) {
        self.callClient = callClient
        self.lastNetworkQuality = networkQuality
        self.isAudioModeOnly = isAudioModeOnly
        super.init(nibName: nil, bundle: nil)
        print("[NetworkDebug] CallSettingsVC init — networkQuality: '\(networkQuality)', callState: \(callClient.callState), hasNetworkStats: \(callClient.networkStatistics != nil)")
        modalPresentationStyle = .pageSheet
        if #available(iOS 15.0, *) {
            if let sheet = sheetPresentationController {
                sheet.detents = [.medium(), .large()]
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = CallTheme.pageBackground
        setupUI()
        refreshNetworkStats()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        countdownTimer?.invalidate()
        countdownTimer = nil
    }

    // MARK: - UI Setup

    private func setupUI() {
        let theme = CallStyle.theme

        // Header: the web precall modal's md toolbar, i.e. the primary colour with
        // contrast text and a close button on the right.
        let headerView = UIView()
        headerView.backgroundColor = theme.primary
        headerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(headerView)

        let titleLabel = UILabel()
        titleLabel.text = L10n("Call Settings")
        titleLabel.font = UIFont.systemFont(ofSize: 18, weight: .semibold)
        titleLabel.textColor = theme.primaryContrast
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(titleLabel)

        let closeButton = UIButton(type: .system)
        let closeConfig = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: closeConfig), for: .normal)
        closeButton.tintColor = theme.primaryContrast
        closeButton.backgroundColor = theme.primaryContrast.withAlphaComponent(0.15)
        closeButton.layer.cornerRadius = 16
        closeButton.accessibilityLabel = L10n("Close")
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        headerView.addSubview(closeButton)

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: 56),

            titleLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 20),
            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -12),

            closeButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -14),
            closeButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 32),
            closeButton.heightAnchor.constraint(equalToConstant: 32),
        ])

        // Scroll content
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        let contentView = UIView()
        contentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentView.topAnchor.constraint(equalTo: scrollView.topAnchor),
            contentView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            contentView.widthAnchor.constraint(equalTo: scrollView.widthAnchor),
        ])

        // NETWORK card, with the refresh button in its header strip
        let refresh = UIButton(type: .system)
        let refreshConfig = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        refresh.setImage(UIImage(systemName: "arrow.clockwise", withConfiguration: refreshConfig), for: .normal)
        refresh.tintColor = theme.primary
        refresh.accessibilityLabel = L10n("Refresh")
        refresh.translatesAutoresizingMaskIntoConstraints = false
        refresh.addTarget(self, action: #selector(refreshTapped), for: .touchUpInside)
        NSLayoutConstraint.activate([
            refresh.widthAnchor.constraint(equalToConstant: 28),
            refresh.heightAnchor.constraint(equalToConstant: 28),
        ])
        self.refreshButton = refresh

        let network = createSectionCard(icon: "globe", title: L10n("Network"), accessory: refresh)
        let networkCard = network.card
        let networkBody = network.body
        contentView.addSubview(networkCard)

        // Connectivity chip
        let connectivityChip = createStatChip(label: L10n("Connectivity"))
        self.connectivityLabel = connectivityChip.valueLabel
        self.connectivityBadge = connectivityChip.badge
        applyStatus(text: L10n("Connected"), tone: .good, label: connectivityLabel, badge: connectivityBadge)

        // Quality chip
        let qualityChip = createStatChip(label: L10n("Quality"))
        self.qualityLabel = qualityChip.valueLabel
        self.qualityBadge = qualityChip.badge
        applyStatus(text: qualityText(lastNetworkQuality), tone: qualityTone(lastNetworkQuality), label: qualityLabel, badge: qualityBadge)

        // Chip row
        let pillRow = UIStackView(arrangedSubviews: [connectivityChip.view, qualityChip.view])
        pillRow.axis = .horizontal
        pillRow.spacing = 10
        pillRow.distribution = .fillEqually
        pillRow.translatesAutoresizingMaskIntoConstraints = false
        networkBody.addSubview(pillRow)

        // Last checked label
        let checkedLabel = UILabel()
        checkedLabel.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        checkedLabel.textColor = CallTheme.textMuted
        checkedLabel.textAlignment = .right
        checkedLabel.adjustsFontSizeToFitWidth = true
        checkedLabel.minimumScaleFactor = 0.8
        checkedLabel.translatesAutoresizingMaskIntoConstraints = false
        networkBody.addSubview(checkedLabel)
        self.lastCheckedLabel = checkedLabel

        NSLayoutConstraint.activate([
            pillRow.topAnchor.constraint(equalTo: networkBody.topAnchor, constant: 12),
            pillRow.leadingAnchor.constraint(equalTo: networkBody.leadingAnchor, constant: 12),
            pillRow.trailingAnchor.constraint(equalTo: networkBody.trailingAnchor, constant: -12),

            checkedLabel.topAnchor.constraint(equalTo: pillRow.bottomAnchor, constant: 10),
            checkedLabel.leadingAnchor.constraint(greaterThanOrEqualTo: networkBody.leadingAnchor, constant: 12),
            checkedLabel.trailingAnchor.constraint(equalTo: networkBody.trailingAnchor, constant: -12),
            checkedLabel.bottomAnchor.constraint(equalTo: networkBody.bottomAnchor, constant: -12),
        ])

        // DEVICES card
        let devices = createSectionCard(icon: "desktopcomputer", title: L10n("Devices"))
        let devicesCard = devices.card
        let devicesBody = devices.body
        contentView.addSubview(devicesCard)

        // Microphone row
        let micRow = createDeviceRow(
            icon: "mic.fill",
            text: getMicrophoneName()
        )
        devicesBody.addSubview(micRow)

        // Camera row (only in video mode)
        let cameraRow = createDeviceRow(
            icon: "video.fill",
            text: isAudioModeOnly ? L10n("Disabled (Audio Only)") : getCameraName()
        )
        devicesBody.addSubview(cameraRow)

        // Separator
        let separator = UIView()
        separator.backgroundColor = theme.primary.withAlphaComponent(0.1)
        separator.translatesAutoresizingMaskIntoConstraints = false
        devicesBody.addSubview(separator)

        NSLayoutConstraint.activate([
            micRow.topAnchor.constraint(equalTo: devicesBody.topAnchor, constant: 12),
            micRow.leadingAnchor.constraint(equalTo: devicesBody.leadingAnchor, constant: 14),
            micRow.trailingAnchor.constraint(equalTo: devicesBody.trailingAnchor, constant: -14),

            separator.topAnchor.constraint(equalTo: micRow.bottomAnchor, constant: 10),
            separator.leadingAnchor.constraint(equalTo: devicesBody.leadingAnchor, constant: 14),
            separator.trailingAnchor.constraint(equalTo: devicesBody.trailingAnchor, constant: -14),
            separator.heightAnchor.constraint(equalToConstant: 1),

            cameraRow.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 10),
            cameraRow.leadingAnchor.constraint(equalTo: devicesBody.leadingAnchor, constant: 14),
            cameraRow.trailingAnchor.constraint(equalTo: devicesBody.trailingAnchor, constant: -14),
            cameraRow.bottomAnchor.constraint(equalTo: devicesBody.bottomAnchor, constant: -12),
        ])

        // Card layout
        NSLayoutConstraint.activate([
            networkCard.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 16),
            networkCard.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            networkCard.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),

            devicesCard.topAnchor.constraint(equalTo: networkCard.bottomAnchor, constant: 14),
            devicesCard.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            devicesCard.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            devicesCard.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -20),
        ])
    }

    // MARK: - Component Builders

    /// The web `.section-card`: a white card with a primary-tinted shadow and a
    /// primary@0.10 header strip holding an icon, a title and an optional accessory.
    /// Callers lay their content out inside `body`.
    private func createSectionCard(icon: String, title: String, accessory: UIView? = nil) -> (card: UIView, body: UIView) {
        let primary = CallStyle.theme.primary

        // Outer view carries the shadow; the inner one clips to the rounded corners.
        let card = UIView()
        card.backgroundColor = .clear
        card.layer.shadowColor = primary.cgColor
        card.layer.shadowOffset = CGSize(width: 0, height: 2)
        card.layer.shadowRadius = 4
        card.layer.shadowOpacity = 0.15
        card.translatesAutoresizingMaskIntoConstraints = false

        let clip = UIView()
        clip.backgroundColor = .white
        clip.layer.cornerRadius = 12
        clip.clipsToBounds = true
        clip.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(clip)

        let header = UIView()
        header.backgroundColor = primary.withAlphaComponent(0.1)
        header.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(header)

        let headerLine = UIView()
        headerLine.backgroundColor = primary.withAlphaComponent(0.1)
        headerLine.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerLine)

        let iconConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let iconView = UIImageView(image: UIImage(systemName: icon, withConfiguration: iconConfig))
        iconView.tintColor = primary
        iconView.contentMode = .scaleAspectFit
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        let label = UILabel()
        label.text = title
        label.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        label.textColor = primary

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [iconView, label, spacer])
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        if let accessory = accessory {
            row.addArrangedSubview(accessory)
        }
        header.addSubview(row)

        let body = UIView()
        body.backgroundColor = .white
        body.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(body)

        NSLayoutConstraint.activate([
            clip.topAnchor.constraint(equalTo: card.topAnchor),
            clip.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            clip.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            clip.trailingAnchor.constraint(equalTo: card.trailingAnchor),

            header.topAnchor.constraint(equalTo: clip.topAnchor),
            header.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            header.heightAnchor.constraint(greaterThanOrEqualToConstant: 40),

            row.topAnchor.constraint(equalTo: header.topAnchor, constant: 6),
            row.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -6),
            row.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10),

            headerLine.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headerLine.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            headerLine.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            headerLine.heightAnchor.constraint(equalToConstant: 1),

            body.topAnchor.constraint(equalTo: header.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: clip.bottomAnchor),
        ])

        return (card, body)
    }

    /// A light chip with a muted name and a coloured status badge, e.g.
    /// "Quality [Good]". The badge and its label are recoloured by `applyStatus`.
    private func createStatChip(label labelText: String) -> (view: UIView, valueLabel: UILabel, badge: UIView) {
        let chip = UIView()
        chip.backgroundColor = CallTheme.pageBackground
        chip.layer.cornerRadius = 10
        chip.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = UILabel()
        nameLabel.text = labelText
        nameLabel.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = CallTheme.textMuted
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.8

        let badge = UIView()
        badge.layer.cornerRadius = 10
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)

        let valueLabel = UILabel()
        valueLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(valueLabel)

        let row = UIStackView(arrangedSubviews: [nameLabel, badge])
        row.axis = .horizontal
        row.spacing = 6
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        chip.addSubview(row)

        NSLayoutConstraint.activate([
            valueLabel.topAnchor.constraint(equalTo: badge.topAnchor, constant: 3),
            valueLabel.bottomAnchor.constraint(equalTo: badge.bottomAnchor, constant: -3),
            valueLabel.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 8),
            valueLabel.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -8),
            badge.heightAnchor.constraint(equalToConstant: 20),

            row.topAnchor.constraint(equalTo: chip.topAnchor, constant: 9),
            row.bottomAnchor.constraint(equalTo: chip.bottomAnchor, constant: -9),
            row.centerXAnchor.constraint(equalTo: chip.centerXAnchor),
            row.leadingAnchor.constraint(greaterThanOrEqualTo: chip.leadingAnchor, constant: 8),
        ])

        return (chip, valueLabel, badge)
    }

    private func applyStatus(text: String, tone: StatusTone, label: UILabel?, badge: UIView?) {
        label?.text = text
        label?.textColor = tone.text
        badge?.backgroundColor = tone.fill
    }

    private func createDeviceRow(icon: String, text: String) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false

        let iconConfig = UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let iconView = UIImageView(image: UIImage(systemName: icon, withConfiguration: iconConfig))
        iconView.tintColor = CallStyle.theme.primary
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 20),
        ])

        let label = UILabel()
        label.text = text
        label.font = UIFont.systemFont(ofSize: 14, weight: .regular)
        label.textColor = CallTheme.textDark
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false

        row.addArrangedSubview(iconView)
        row.addArrangedSubview(label)
        return row
    }

    // MARK: - Network Stats (uses Daily SDK's callClient.networkStatistics)

    private func refreshNetworkStats() {
        networkCheckTime = Date()

        // Connectivity from call state
        let callState = callClient.callState
        let hasSDKStats = callClient.networkStatistics != nil
        print("[NetworkDebug] Settings refreshNetworkStats — callState: \(callState), hasSDKStats: \(hasSDKStats), cachedQuality: '\(lastNetworkQuality)'")
        if let stats = callClient.networkStatistics {
            print("[NetworkDebug]   SDK stats — threshold: \(stats.threshold), quality: \(stats.quality)")
        }
        let isConnected = callState == .joined
        let connTone: StatusTone
        let connText: String

        switch callState {
        case .joined:
            connTone = .good
            connText = L10n("Connected")
        case .joining:
            connTone = .warning
            connText = L10n("Connecting...")
        case .leaving:
            connTone = .warning
            connText = L10n("Leaving...")
        default:
            connTone = .bad
            connText = L10n("Disconnected")
        }

        applyStatus(text: connText, tone: connTone, label: connectivityLabel, badge: connectivityBadge)

        // Quality: try SDK stats first, fall back to cached quality, or show unknown if disconnected
        if !isConnected {
            // Not connected — quality is N/A
            applyStatus(text: L10n("N/A"), tone: .neutral, label: qualityLabel, badge: qualityBadge)
        } else if let stats = callClient.networkStatistics {
            // SDK has stats — use quality score (0-100) since threshold enum is unreliable
            let qualityScore = stats.quality
            let mapped = qualityFromScore(qualityScore)

            applyStatus(text: qualityText(mapped), tone: qualityTone(mapped), label: qualityLabel, badge: qualityBadge)
            lastNetworkQuality = mapped

            print("[NetworkDebug]   using qualityScore: \(qualityScore), mapped: '\(mapped)'")
        } else {
            // Connected but no SDK stats yet — use cached quality from delegate callbacks
            applyStatus(text: qualityText(lastNetworkQuality), tone: qualityTone(lastNetworkQuality), label: qualityLabel, badge: qualityBadge)
        }

        updateLastCheckedLabel()
        startCountdownTimer()

        // Spin the refresh button
        if let btn = refreshButton {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.toValue = Double.pi * 2
            spin.duration = 0.5
            spin.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            btn.layer.add(spin, forKey: "spin")
        }
    }

    private func startCountdownTimer() {
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self, self.view.window != nil else { timer.invalidate(); return }
            self.updateLastCheckedLabel()
        }
    }

    private func updateLastCheckedLabel() {
        let elapsed = Int(Date().timeIntervalSince(networkCheckTime))
        let nextIn = max(0, 30 - elapsed)
        // Same pieces (and translation keys) as the web precall modal's footer line.
        lastCheckedLabel?.text = "\(L10n("Last checked")) \(elapsed)s \(L10n("ago")) \u{00B7} \(L10n("Next in")) \(nextIn)s"

        if elapsed >= 30 {
            refreshNetworkStats()
        }
    }

    /// Called from DailyCallViewController when the SDK fires networkStatsUpdated
    func updateNetworkStats(_ stats: NetworkStats) {
        let qualityScore = stats.quality // 0-100
        let mapped = qualityFromScore(qualityScore)

        applyStatus(text: qualityText(mapped), tone: qualityTone(mapped), label: qualityLabel, badge: qualityBadge)
        lastNetworkQuality = mapped

        // Refresh connectivity state and timestamp
        networkCheckTime = Date()
        let isConnected = callClient.callState == .joined
        applyStatus(text: isConnected ? L10n("Connected") : L10n("Disconnected"),
                    tone: isConnected ? .good : .bad,
                    label: connectivityLabel, badge: connectivityBadge)
    }

    /// Fallback for legacy string-based quality updates
    func updateNetworkQuality(_ quality: String) {
        lastNetworkQuality = quality
        applyStatus(text: qualityText(quality), tone: qualityTone(quality), label: qualityLabel, badge: qualityBadge)
    }

    // MARK: - Helpers

    /// Convert Daily SDK Threshold enum to display text
    private func thresholdText(_ threshold: Threshold) -> String {
        switch threshold {
        case .good: return L10n("Good")
        case .low: return L10n("Poor")
        case .veryLow: return L10n("Very Poor")
        @unknown default: return L10n("Unknown")
        }
    }

    /// Convert Daily SDK Threshold enum to a status badge tone
    private func thresholdTone(_ threshold: Threshold) -> StatusTone {
        switch threshold {
        case .good: return .good
        case .low: return .warning
        case .veryLow: return .bad
        @unknown default: return .neutral
        }
    }

    /// Convert quality score (0-100) to state string
    private func qualityFromScore(_ score: Int) -> String {
        if score >= 70 { return "good" }
        if score >= 50 { return "low" }
        return "very-low"
    }

    /// Convert quality string to display text
    private func qualityText(_ quality: String) -> String {
        switch quality {
        case "very-low": return L10n("Very Poor")
        case "low": return L10n("Poor")
        default: return L10n("Good")
        }
    }

    /// Convert quality string to a status badge tone
    private func qualityTone(_ quality: String) -> StatusTone {
        switch quality {
        case "very-low": return .bad
        case "low": return .warning
        default: return .good
        }
    }

    private func getMicrophoneName() -> String {
        let session = AVAudioSession.sharedInstance()
        if let input = session.currentRoute.inputs.first {
            return input.portName
        }
        return L10n("Default Microphone")
    }

    private func getCameraName() -> String {
        let camEnabled = callClient.inputs.camera.isEnabled
        if !camEnabled { return L10n("Camera Off") }
        return L10n("Front Camera")
    }

    // MARK: - Actions

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    @objc private func refreshTapped() {
        refreshNetworkStats()
    }
}

