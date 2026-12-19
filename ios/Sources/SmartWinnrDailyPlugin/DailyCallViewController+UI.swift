//
//  DailyCallViewController+UI.swift
//  SmartwinnrCapacitorDaily
//
//  In-call layout, matching the web role-play screen (two-way-coaching):
//  themed stage, a dark call bar (AI avatar, name, persona line, timer), 16:9
//  tiles with the AI first and the user second, and a frosted control dock.
//

import UIKit
import Daily

extension DailyCallViewController {

    func initializeUI() {
        guard !isUIInitialized else { return }
        isUIInitialized = true
        setupUI()
        setupCallClient()
    }

    private func setupUI() {
        view.backgroundColor = CallStyle.theme.primaryShade
        setupStage()
        setupContentContainer()
        setupCallBar()
        setupVideoTiles()
        setupControlsRow()
        setupConstraints()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        // Dark over the light pre-call page, white over the themed stage
        return preCallActive ? .darkContent : .lightContent
    }

    // MARK: - Stage

    private func setupStage() {
        stageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stageView)
        NSLayoutConstraint.activate([
            stageView.topAnchor.constraint(equalTo: view.topAnchor),
            stageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        stageView.onPhotoStateChanged = { [weak self] _ in
            self?.updateDockFade()
        }
    }

    // MARK: - Content Container

    private func setupContentContainer() {
        newContentContainerView.backgroundColor = .clear
        newContentContainerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(newContentContainerView)
    }

    // MARK: - Call Bar

    private func setupCallBar() {
        let theme = CallStyle.theme
        let branding = CallStyle.branding

        callBarView.backgroundColor = CallTheme.glass(0.3)
        callBarView.layer.cornerRadius = 16
        callBarView.layer.borderWidth = 1
        callBarView.layer.borderColor = CallTheme.whiteAlpha(0.16).cgColor
        callBarView.clipsToBounds = true
        callBarView.translatesAutoresizingMaskIntoConstraints = false
        newContentContainerView.addSubview(callBarView)

        // Avatar with a blinking live dot
        let avatarHolder = UIView()
        avatarHolder.translatesAutoresizingMaskIntoConstraints = false

        callBarAvatarImageView.contentMode = .scaleAspectFill
        callBarAvatarImageView.clipsToBounds = true
        callBarAvatarImageView.backgroundColor = CallTheme.whiteAlpha(0.2)
        callBarAvatarImageView.layer.borderWidth = 2
        callBarAvatarImageView.layer.borderColor = CallTheme.whiteAlpha(0.85).cgColor
        callBarAvatarImageView.translatesAutoresizingMaskIntoConstraints = false
        callBarAvatarImageView.image = callInitialsImage(for: coachName)
        avatarHolder.addSubview(callBarAvatarImageView)
        CallImageLoader.shared.load(coachProfileImageURL) { [weak self] image in
            if let image = image { self?.callBarAvatarImageView.image = image }
        }

        let liveDot = UIView()
        liveDot.backgroundColor = CallTheme.speaking
        liveDot.layer.cornerRadius = 6
        liveDot.layer.borderWidth = 2
        liveDot.layer.borderColor = UIColor.white.cgColor
        liveDot.translatesAutoresizingMaskIntoConstraints = false
        avatarHolder.addSubview(liveDot)
        let blink = CABasicAnimation(keyPath: "opacity")
        blink.fromValue = 1
        blink.toValue = 0.35
        blink.duration = 0.8
        blink.autoreverses = true
        blink.repeatCount = .infinity
        blink.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        liveDot.layer.add(blink, forKey: "live_blink")

        let compact = !isIPad
        let avatarSize: CGFloat = compact ? 36 : 42
        callBarAvatarImageView.layer.cornerRadius = avatarSize / 2

        callBarNameLabel.text = coachName.isEmpty ? L10n("AI Role Play") : coachName
        callBarNameLabel.font = UIFont.systemFont(ofSize: compact ? 14 : 15, weight: .bold)
        callBarNameLabel.textColor = .white
        callBarNameLabel.lineBreakMode = .byTruncatingTail

        callBarSubtitleLabel.text = branding.callBarSubtitle ?? L10n("AI Role Play")
        callBarSubtitleLabel.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        callBarSubtitleLabel.textColor = CallTheme.whiteAlpha(0.75)
        callBarSubtitleLabel.lineBreakMode = .byTruncatingTail

        let textStack = UIStackView(arrangedSubviews: [callBarNameLabel, callBarSubtitleLabel])
        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        // Language chip (only when the app sends a language; hidden on phones like the web)
        callBarLanguageChip.text = branding.languageName.map { "  \($0)  " }
        callBarLanguageChip.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        callBarLanguageChip.textColor = .white
        callBarLanguageChip.backgroundColor = CallTheme.whiteAlpha(0.14)
        callBarLanguageChip.layer.cornerRadius = 12
        callBarLanguageChip.layer.borderWidth = 1
        callBarLanguageChip.layer.borderColor = CallTheme.whiteAlpha(0.2).cgColor
        callBarLanguageChip.clipsToBounds = true
        callBarLanguageChip.isHidden = branding.languageName == nil || compact
        callBarLanguageChip.translatesAutoresizingMaskIntoConstraints = false

        // Timer pill: white with theme-coloured text, red near the end
        timerPillView.backgroundColor = .white
        timerPillView.layer.cornerRadius = 15
        timerPillView.translatesAutoresizingMaskIntoConstraints = false

        let clockConfig = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        timerIconView.image = UIImage(systemName: "clock", withConfiguration: clockConfig)
        timerIconView.tintColor = theme.primary
        timerIconView.contentMode = .scaleAspectFit
        timerIconView.translatesAutoresizingMaskIntoConstraints = false

        newTimerLabel.textAlignment = .left
        newTimerLabel.font = UIFont.monospacedDigitSystemFont(ofSize: compact ? 13 : 14, weight: .bold)
        newTimerLabel.textColor = theme.primary
        newTimerLabel.translatesAutoresizingMaskIntoConstraints = false
        newTimerLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        timerPillView.addSubview(timerIconView)
        timerPillView.addSubview(newTimerLabel)

        let metaStack = UIStackView(arrangedSubviews: [callBarLanguageChip, timerPillView])
        metaStack.axis = .horizontal
        metaStack.spacing = 8
        metaStack.alignment = .center
        metaStack.translatesAutoresizingMaskIntoConstraints = false
        metaStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        metaStack.setContentHuggingPriority(.required, for: .horizontal)

        // Thin progress line along the bottom edge
        timerProgressTrack.backgroundColor = CallTheme.whiteAlpha(0.12)
        timerProgressTrack.translatesAutoresizingMaskIntoConstraints = false
        timerProgressFill.backgroundColor = .white
        timerProgressFill.translatesAutoresizingMaskIntoConstraints = false
        timerProgressTrack.addSubview(timerProgressFill)

        callBarView.addSubview(avatarHolder)
        callBarView.addSubview(textStack)
        callBarView.addSubview(metaStack)
        callBarView.addSubview(timerProgressTrack)

        let progressWidth = timerProgressFill.widthAnchor.constraint(equalTo: timerProgressTrack.widthAnchor, multiplier: 0.001)
        timerProgressWidthConstraint = progressWidth

        NSLayoutConstraint.activate([
            avatarHolder.leadingAnchor.constraint(equalTo: callBarView.leadingAnchor, constant: compact ? 10 : 14),
            avatarHolder.topAnchor.constraint(equalTo: callBarView.topAnchor, constant: compact ? 8 : 10),
            avatarHolder.bottomAnchor.constraint(equalTo: callBarView.bottomAnchor, constant: compact ? -10 : -12),
            avatarHolder.widthAnchor.constraint(equalToConstant: avatarSize),
            avatarHolder.heightAnchor.constraint(equalToConstant: avatarSize),

            callBarAvatarImageView.topAnchor.constraint(equalTo: avatarHolder.topAnchor),
            callBarAvatarImageView.leadingAnchor.constraint(equalTo: avatarHolder.leadingAnchor),
            callBarAvatarImageView.trailingAnchor.constraint(equalTo: avatarHolder.trailingAnchor),
            callBarAvatarImageView.bottomAnchor.constraint(equalTo: avatarHolder.bottomAnchor),

            liveDot.widthAnchor.constraint(equalToConstant: 12),
            liveDot.heightAnchor.constraint(equalToConstant: 12),
            liveDot.trailingAnchor.constraint(equalTo: avatarHolder.trailingAnchor, constant: 2),
            liveDot.bottomAnchor.constraint(equalTo: avatarHolder.bottomAnchor, constant: 2),

            textStack.leadingAnchor.constraint(equalTo: avatarHolder.trailingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: avatarHolder.centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: metaStack.leadingAnchor, constant: -12),

            metaStack.trailingAnchor.constraint(equalTo: callBarView.trailingAnchor, constant: compact ? -10 : -14),
            metaStack.centerYAnchor.constraint(equalTo: avatarHolder.centerYAnchor),

            callBarLanguageChip.heightAnchor.constraint(equalToConstant: 24),

            timerPillView.heightAnchor.constraint(equalToConstant: 30),
            timerIconView.leadingAnchor.constraint(equalTo: timerPillView.leadingAnchor, constant: 10),
            timerIconView.centerYAnchor.constraint(equalTo: timerPillView.centerYAnchor),
            timerIconView.widthAnchor.constraint(equalToConstant: 15),
            timerIconView.heightAnchor.constraint(equalToConstant: 15),
            newTimerLabel.leadingAnchor.constraint(equalTo: timerIconView.trailingAnchor, constant: 6),
            newTimerLabel.trailingAnchor.constraint(equalTo: timerPillView.trailingAnchor, constant: -12),
            newTimerLabel.centerYAnchor.constraint(equalTo: timerPillView.centerYAnchor),

            timerProgressTrack.leadingAnchor.constraint(equalTo: callBarView.leadingAnchor),
            timerProgressTrack.trailingAnchor.constraint(equalTo: callBarView.trailingAnchor),
            timerProgressTrack.bottomAnchor.constraint(equalTo: callBarView.bottomAnchor),
            timerProgressTrack.heightAnchor.constraint(equalToConstant: 3),

            timerProgressFill.leadingAnchor.constraint(equalTo: timerProgressTrack.leadingAnchor),
            timerProgressFill.topAnchor.constraint(equalTo: timerProgressTrack.topAnchor),
            timerProgressFill.bottomAnchor.constraint(equalTo: timerProgressTrack.bottomAnchor),
            progressWidth,
        ])
    }

    // MARK: - Video Tiles

    private func setupVideoTiles() {
        for container in [newLocalVideoContainer, newRemoteVideoContainer] {
            container.backgroundColor = CallTheme.slate900
            container.layer.cornerRadius = 18
            container.layer.masksToBounds = true
            container.layer.borderWidth = 1
            container.layer.borderColor = CallTheme.whiteAlpha(0.14).cgColor
            container.translatesAutoresizingMaskIntoConstraints = false
        }

        for videoView in [newLocalVideoView, newRemoteVideoView] {
            videoView.backgroundColor = CallTheme.slate900
            videoView.videoScaleMode = .fill
            videoView.contentMode = .scaleAspectFill
            videoView.translatesAutoresizingMaskIntoConstraints = false
        }

        newLocalVideoContainer.addSubview(newLocalVideoView)
        newRemoteVideoContainer.addSubview(newRemoteVideoView)

        // Audio-only mode: avatar placeholders cover the (hidden) video views
        if isAudioModeOnly {
            setupAvatarPlaceholder(localAvatarView, in: newLocalVideoContainer,
                                   name: userName, imageURL: userProfileImageURL)
            setupAvatarPlaceholder(remoteAvatarView, in: newRemoteVideoContainer,
                                   name: coachName, imageURL: coachProfileImageURL)
            newLocalVideoView.isHidden = true
            newRemoteVideoView.isHidden = true
        }

        setupTile(wrapper: remoteTileWrapper, container: newRemoteVideoContainer, videoView: newRemoteVideoView,
                  indicatorRow: remoteIndicatorRow, namePill: remoteNamePill, nameLabel: newRemoteParticipantLabel,
                  name: coachName, ringView: remoteTileRingView, mediaControls: nil)

        setupMediaControlButton(newMicButton, iconName: "mic.fill")
        setupMediaControlButton(newCameraButton, iconName: "video.fill")
        newCameraButton.isHidden = isAudioModeOnly
        let mediaControls = UIStackView(arrangedSubviews: [newMicButton, newCameraButton])
        mediaControls.axis = .horizontal
        mediaControls.spacing = 6
        mediaControls.alignment = .center

        setupTile(wrapper: localTileWrapper, container: newLocalVideoContainer, videoView: newLocalVideoView,
                  indicatorRow: localIndicatorRow, namePill: localNamePill, nameLabel: newLocalParticipantLabel,
                  name: userName, ringView: localTileRingView, mediaControls: mediaControls)

        newMainStackView.distribution = .fillEqually
        newMainStackView.alignment = .fill
        newMainStackView.translatesAutoresizingMaskIntoConstraints = false
        updateStackViewForCurrentOrientation()

        // The AI leads; the user's own camera comes second (web: .is-local { order: 2 })
        newMainStackView.addArrangedSubview(remoteTileWrapper)
        newMainStackView.addArrangedSubview(localTileWrapper)
        newContentContainerView.addSubview(newMainStackView)
    }

    /// One tile: a dark rounded card with the picture, a bottom fade, and an
    /// overlay row with the speaking/thinking pill (left) and controls + name (right).
    private func setupTile(wrapper: UIView, container: UIView, videoView: VideoView,
                           indicatorRow: UIView, namePill: UIView, nameLabel: UILabel,
                           name: String, ringView: UIView, mediaControls: UIStackView?) {
        wrapper.backgroundColor = .clear
        wrapper.layer.shadowColor = UIColor.black.cgColor
        wrapper.layer.shadowOffset = CGSize(width: 0, height: 16)
        wrapper.layer.shadowRadius = 22
        wrapper.layer.shadowOpacity = 0.45
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(container)

        let fade = GradientView()
        fade.setColors([UIColor.black.withAlphaComponent(0), UIColor.black.withAlphaComponent(0.65)])
        fade.isUserInteractionEnabled = false
        fade.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(fade)

        indicatorRow.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(indicatorRow)

        nameLabel.text = name
        nameLabel.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = .white
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        namePill.backgroundColor = CallTheme.glass(0.62)
        namePill.layer.cornerRadius = 13
        namePill.translatesAutoresizingMaskIntoConstraints = false
        namePill.addSubview(nameLabel)

        var rightItems: [UIView] = []
        if let mediaControls = mediaControls { rightItems.append(mediaControls) }
        rightItems.append(namePill)
        let rightStack = UIStackView(arrangedSubviews: rightItems)
        rightStack.axis = .horizontal
        rightStack.spacing = 8
        rightStack.alignment = .center
        rightStack.translatesAutoresizingMaskIntoConstraints = false
        indicatorRow.addSubview(rightStack)

        // Ring above the picture for speaking / thinking (see +Speaking)
        ringView.isUserInteractionEnabled = false
        ringView.backgroundColor = .clear
        ringView.layer.cornerRadius = 18
        ringView.alpha = 0
        ringView.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(ringView)

        // Tiles are 16:9 like the web (.video-container { aspect-ratio: 16/9 })
        let aspect = container.heightAnchor.constraint(equalTo: container.widthAnchor, multiplier: 9.0 / 16.0)
        aspect.priority = UILayoutPriority(999)

        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: wrapper.topAnchor),
            container.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            aspect,

            videoView.topAnchor.constraint(equalTo: container.topAnchor),
            videoView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            videoView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            fade.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            fade.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            fade.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            fade.heightAnchor.constraint(equalToConstant: 68),

            indicatorRow.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 12),
            indicatorRow.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -12),
            indicatorRow.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -10),
            indicatorRow.heightAnchor.constraint(equalToConstant: 30),

            rightStack.trailingAnchor.constraint(equalTo: indicatorRow.trailingAnchor),
            rightStack.centerYAnchor.constraint(equalTo: indicatorRow.centerYAnchor),
            rightStack.leadingAnchor.constraint(greaterThanOrEqualTo: indicatorRow.leadingAnchor, constant: 72),

            namePill.heightAnchor.constraint(equalToConstant: 26),
            nameLabel.leadingAnchor.constraint(equalTo: namePill.leadingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(equalTo: namePill.trailingAnchor, constant: -12),
            nameLabel.centerYAnchor.constraint(equalTo: namePill.centerYAnchor),
            namePill.widthAnchor.constraint(lessThanOrEqualToConstant: 220),

            ringView.topAnchor.constraint(equalTo: wrapper.topAnchor),
            ringView.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            ringView.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            ringView.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
        ])
    }

    // MARK: - Avatar Placeholder (audio-only mode)

    private func setupAvatarPlaceholder(_ avatarView: UIView, in container: UIView,
                                         name: String, imageURL: String?) {
        avatarView.backgroundColor = .clear
        avatarView.clipsToBounds = false
        avatarView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(avatarView)

        // Web .video-placeholder: linear-gradient(160deg, #1e293b, #0f172a)
        let bgFill = GradientView()
        bgFill.setColors([CallTheme.slate800, CallTheme.slate900])
        bgFill.gradientLayer.startPoint = CGPoint(x: 0.33, y: 0)
        bgFill.gradientLayer.endPoint = CGPoint(x: 0.67, y: 1)
        bgFill.translatesAutoresizingMaskIntoConstraints = false
        avatarView.addSubview(bgFill)

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.borderWidth = 2
        imageView.layer.borderColor = CallTheme.whiteAlpha(0.3).cgColor
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.tag = 9001 // corner radius kept circular in viewDidLayoutSubviews
        imageView.image = callInitialsImage(for: name)
        bgFill.addSubview(imageView)
        CallImageLoader.shared.load(imageURL) { [weak imageView] image in
            if let image = image { imageView?.image = image }
        }

        // Green mic badge marking an audio-only participant
        let micBadge = UIView()
        micBadge.backgroundColor = CallTheme.speaking.withAlphaComponent(0.2)
        micBadge.layer.cornerRadius = 16
        micBadge.layer.borderWidth = 1
        micBadge.layer.borderColor = CallTheme.speaking.withAlphaComponent(0.3).cgColor
        micBadge.translatesAutoresizingMaskIntoConstraints = false
        bgFill.addSubview(micBadge)

        let micIcon = UIImageView(image: UIImage(systemName: "mic.fill"))
        micIcon.tintColor = CallTheme.speaking
        micIcon.contentMode = .scaleAspectFit
        micIcon.translatesAutoresizingMaskIntoConstraints = false
        micBadge.addSubview(micIcon)

        // Avatar = 42% of the tile height, 56–140pt
        let avatarHeight = imageView.heightAnchor.constraint(equalTo: bgFill.heightAnchor, multiplier: 0.42)
        avatarHeight.priority = UILayoutPriority(900)

        NSLayoutConstraint.activate([
            avatarView.topAnchor.constraint(equalTo: container.topAnchor),
            avatarView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            avatarView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            avatarView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            bgFill.topAnchor.constraint(equalTo: avatarView.topAnchor),
            bgFill.leadingAnchor.constraint(equalTo: avatarView.leadingAnchor),
            bgFill.trailingAnchor.constraint(equalTo: avatarView.trailingAnchor),
            bgFill.bottomAnchor.constraint(equalTo: avatarView.bottomAnchor),

            avatarHeight,
            imageView.widthAnchor.constraint(equalTo: imageView.heightAnchor),
            imageView.heightAnchor.constraint(greaterThanOrEqualToConstant: 56),
            imageView.heightAnchor.constraint(lessThanOrEqualToConstant: 140),
            imageView.centerXAnchor.constraint(equalTo: bgFill.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: bgFill.centerYAnchor, constant: -18),

            micBadge.centerXAnchor.constraint(equalTo: bgFill.centerXAnchor),
            micBadge.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 8),
            micBadge.widthAnchor.constraint(equalToConstant: 32),
            micBadge.heightAnchor.constraint(equalToConstant: 32),

            micIcon.centerXAnchor.constraint(equalTo: micBadge.centerXAnchor),
            micIcon.centerYAnchor.constraint(equalTo: micBadge.centerYAnchor),
            micIcon.widthAnchor.constraint(equalToConstant: 18),
            micIcon.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    // MARK: - Media Control Button (mute / camera pills on the user's tile)

    private func setupMediaControlButton(_ button: UIButton, iconName: String) {
        let config = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        button.setImage(UIImage(systemName: iconName, withConfiguration: config), for: .normal)
        button.tintColor = .white
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 10, weight: .semibold)
        button.backgroundColor = CallTheme.glass(0.62)
        button.layer.cornerRadius = 14
        button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        button.imageEdgeInsets = UIEdgeInsets(top: 0, left: -2, bottom: 0, right: 2)
        button.titleEdgeInsets = UIEdgeInsets(top: 0, left: 3, bottom: 0, right: -3)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: button == newMicButton ? #selector(didTapToggleMicrophone) : #selector(didTapToggleCamera), for: .touchUpInside)
        NSLayoutConstraint.activate([
            button.heightAnchor.constraint(equalToConstant: 28),
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        updateMediaControlButton(button, isOn: true)
    }

    private func updateMediaControlButton(_ button: UIButton, isOn: Bool) {
        let isMic = button == newMicButton
        let config = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        let icon: String
        let title: String
        if isMic {
            icon = isOn ? "mic.fill" : "mic.slash.fill"
            title = isOn ? L10n("Mute") : L10n("Unmute")
        } else {
            icon = isOn ? "video.fill" : "video.slash.fill"
            title = isOn ? L10n("On") : L10n("Off")
        }
        button.setImage(UIImage(systemName: icon, withConfiguration: config), for: .normal)
        button.setTitle(title.uppercased(), for: .normal)
        button.backgroundColor = isOn ? CallTheme.glass(0.62) : CallTheme.danger.withAlphaComponent(0.85)
        button.accessibilityLabel = title
    }

    // MARK: - Controls Dock

    private func setupControlsRow() {
        // Fade from transparent into the theme shade behind the dock
        dockFadeView.isUserInteractionEnabled = false
        dockFadeView.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(dockFadeView, aboveSubview: stageView)
        updateDockFade()

        dockView.backgroundColor = CallTheme.glass(0.38)
        dockView.layer.cornerRadius = 28
        dockView.layer.borderWidth = 1
        dockView.layer.borderColor = CallTheme.whiteAlpha(0.16).cgColor
        dockView.layer.shadowColor = UIColor.black.cgColor
        dockView.layer.shadowOffset = CGSize(width: 0, height: 12)
        dockView.layer.shadowRadius = 18
        dockView.layer.shadowOpacity = 0.35
        dockView.translatesAutoresizingMaskIntoConstraints = false
        newContentContainerView.addSubview(dockView)

        newEndRolePlayButton.setTitle(L10n("End Role Play"), for: .normal)
        newEndRolePlayButton.setTitleColor(.white, for: .normal)
        newEndRolePlayButton.setTitleColor(CallTheme.whiteAlpha(0.6), for: .disabled)
        newEndRolePlayButton.backgroundColor = CallTheme.danger
        newEndRolePlayButton.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        newEndRolePlayButton.layer.cornerRadius = 22
        newEndRolePlayButton.layer.masksToBounds = true
        newEndRolePlayButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 22, bottom: 0, right: 22)
        newEndRolePlayButton.translatesAutoresizingMaskIntoConstraints = false
        newEndRolePlayButton.addTarget(self, action: #selector(endRolePlayTapped), for: .touchUpInside)
        newEndRolePlayButton.addTarget(self, action: #selector(buttonTouchDown), for: .touchDown)
        newEndRolePlayButton.addTarget(self, action: #selector(buttonTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])

        let gearConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        newSettingsButton.setImage(UIImage(systemName: "gearshape", withConfiguration: gearConfig), for: .normal)
        newSettingsButton.tintColor = .white
        newSettingsButton.backgroundColor = CallTheme.whiteAlpha(0.16)
        newSettingsButton.layer.cornerRadius = 22
        newSettingsButton.layer.masksToBounds = true
        newSettingsButton.accessibilityLabel = L10n("Settings")
        newSettingsButton.translatesAutoresizingMaskIntoConstraints = false
        newSettingsButton.addTarget(self, action: #selector(settingsTapped), for: .touchUpInside)
        newSettingsButton.addTarget(self, action: #selector(buttonTouchDown), for: .touchDown)
        newSettingsButton.addTarget(self, action: #selector(buttonTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])

        newScreenShareButton.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        newScreenShareButton.layer.cornerRadius = 22
        newScreenShareButton.layer.masksToBounds = true
        newScreenShareButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 18, bottom: 0, right: 18)
        newScreenShareButton.semanticContentAttribute = .forceRightToLeft
        newScreenShareButton.imageEdgeInsets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: -6)
        newScreenShareButton.titleEdgeInsets = UIEdgeInsets(top: 0, left: -6, bottom: 0, right: 6)
        newScreenShareButton.translatesAutoresizingMaskIntoConstraints = false
        newScreenShareButton.addTarget(self, action: #selector(screenShareTapped), for: .touchUpInside)
        newScreenShareButton.addTarget(self, action: #selector(buttonTouchDown), for: .touchDown)
        newScreenShareButton.addTarget(self, action: #selector(buttonTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        // Document-share mode auto-triggers the broadcast picker and manages
        // recording on behalf of the user, so the manual screen-share toggle
        // (including its "Stop Share" state) is hidden in that flow.
        newScreenShareButton.isHidden = !enableScreenShare || isAudioModeOnly || isDocumentShareEnabled

        controlsRow.axis = .horizontal
        controlsRow.spacing = 6
        controlsRow.alignment = .center
        controlsRow.distribution = .fill
        controlsRow.translatesAutoresizingMaskIntoConstraints = false
        // Web order: End Role Play, settings, screen share
        controlsRow.addArrangedSubview(newEndRolePlayButton)
        controlsRow.addArrangedSubview(newSettingsButton)
        controlsRow.addArrangedSubview(newScreenShareButton)
        dockView.addSubview(controlsRow)
        updateScreenShareButton()

        NSLayoutConstraint.activate([
            controlsRow.topAnchor.constraint(equalTo: dockView.topAnchor, constant: 6),
            controlsRow.bottomAnchor.constraint(equalTo: dockView.bottomAnchor, constant: -6),
            controlsRow.leadingAnchor.constraint(equalTo: dockView.leadingAnchor, constant: 6),
            controlsRow.trailingAnchor.constraint(equalTo: dockView.trailingAnchor, constant: -6),
            newSettingsButton.widthAnchor.constraint(equalToConstant: 44),
            newSettingsButton.heightAnchor.constraint(equalToConstant: 44),
            newEndRolePlayButton.heightAnchor.constraint(equalToConstant: 44),
            newScreenShareButton.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    /// Theme shade fade behind the dock; deeper and warmer over a background photo.
    func updateDockFade() {
        let shade = CallStyle.theme.primaryShade
        if stageView.hasPhoto {
            let photoBottom = UIColor(red: 40 / 255, green: 8 / 255, blue: 16 / 255, alpha: 0.55)
            dockFadeView.setColors([shade.withAlphaComponent(0), photoBottom, photoBottom], locations: [0, 0.6, 1])
        } else {
            dockFadeView.setColors([shade.withAlphaComponent(0), shade.withAlphaComponent(0.92), shade.withAlphaComponent(0.92)],
                                   locations: [0, 0.55, 1])
        }
    }

    // MARK: - Constraints

    private func setupConstraints() {
        let safe = view.safeAreaLayoutGuide

        NSLayoutConstraint.activate([
            newContentContainerView.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            newContentContainerView.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -6),
            newContentContainerView.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            newContentContainerView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
        ])

        // Dock pinned to the bottom, centred, sized to its buttons
        NSLayoutConstraint.activate([
            dockView.centerXAnchor.constraint(equalTo: newContentContainerView.centerXAnchor),
            dockView.bottomAnchor.constraint(equalTo: newContentContainerView.bottomAnchor, constant: -4),
            dockView.leadingAnchor.constraint(greaterThanOrEqualTo: newContentContainerView.leadingAnchor),
            dockView.trailingAnchor.constraint(lessThanOrEqualTo: newContentContainerView.trailingAnchor),

            dockFadeView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dockFadeView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dockFadeView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            dockFadeView.topAnchor.constraint(equalTo: dockView.topAnchor, constant: -36),
        ])

        // Tiles: as wide as fits, centred, never taller than the room between
        // the call bar and the dock (the 16:9 aspect then limits the width).
        let fullWidth = newMainStackView.widthAnchor.constraint(equalTo: newContentContainerView.widthAnchor)
        fullWidth.priority = UILayoutPriority(750)
        NSLayoutConstraint.activate([
            newMainStackView.centerXAnchor.constraint(equalTo: newContentContainerView.centerXAnchor),
            newMainStackView.leadingAnchor.constraint(greaterThanOrEqualTo: newContentContainerView.leadingAnchor),
            newMainStackView.trailingAnchor.constraint(lessThanOrEqualTo: newContentContainerView.trailingAnchor),
            fullWidth,
            newMainStackView.bottomAnchor.constraint(lessThanOrEqualTo: dockView.topAnchor, constant: -14),
        ])
        applyTileStackWidthCap()

        // Call bar spans the tiles' width, sitting just above them
        NSLayoutConstraint.activate([
            callBarView.leadingAnchor.constraint(equalTo: newMainStackView.leadingAnchor),
            callBarView.trailingAnchor.constraint(equalTo: newMainStackView.trailingAnchor),
            callBarView.topAnchor.constraint(greaterThanOrEqualTo: newContentContainerView.topAnchor),
            newMainStackView.topAnchor.constraint(equalTo: callBarView.bottomAnchor, constant: 14),
        ])

        // Centre the call bar + tiles group in the room above the dock
        let room = UILayoutGuide()
        newContentContainerView.addLayoutGuide(room)
        NSLayoutConstraint.activate([
            room.topAnchor.constraint(equalTo: newContentContainerView.topAnchor),
            room.bottomAnchor.constraint(equalTo: dockView.topAnchor),
        ])
        let group = UILayoutGuide()
        newContentContainerView.addLayoutGuide(group)
        NSLayoutConstraint.activate([
            group.topAnchor.constraint(equalTo: callBarView.topAnchor),
            group.bottomAnchor.constraint(equalTo: newMainStackView.bottomAnchor),
        ])
        let centred = group.centerYAnchor.constraint(equalTo: room.centerYAnchor)
        centred.priority = UILayoutPriority(700)
        centred.isActive = true
    }

    /// Largest tile row/column, as on the web: side by side up to 720pt a tile,
    /// stacked up to 860pt (560pt on phones).
    private func applyTileStackWidthCap() {
        tileStackMaxWidthConstraint?.isActive = false
        let maxWidth: CGFloat
        if newMainStackView.axis == .horizontal {
            maxWidth = 2 * 720 + newMainStackView.spacing
        } else {
            maxWidth = isIPad ? 860 : 560
        }
        let cap = newMainStackView.widthAnchor.constraint(lessThanOrEqualToConstant: maxWidth)
        cap.isActive = true
        tileStackMaxWidthConstraint = cap
    }

    func setupCallClient() {
        updateNewTimer(currentTime: 0, maxTime: maxTime)
    }

    // MARK: - Participant Names

    func updateParticipantNames(localName: String?, remoteName: String?) {
        if let localName = localName { newLocalParticipantLabel.text = localName }
        if let remoteName = remoteName { newRemoteParticipantLabel.text = remoteName }
    }

    // MARK: - Profile Images

    func setUserProfileImage(_ image: UIImage) {
        self.userProfileImage = image
        if #available(iOS 15.0, *) { if pipVideoCallViewControllerStorage != nil { setupPictureInPicture() } }
    }
    func setUserProfileImageURL(_ urlString: String) {
        self.userProfileImageURL = urlString
        if #available(iOS 15.0, *) { if pipVideoCallViewControllerStorage != nil { setupPictureInPicture() } }
    }
    func setCoachProfileImage(_ image: UIImage) {
        self.coachProfileImage = image
        if #available(iOS 15.0, *) { if pipVideoCallViewControllerStorage != nil { setupPictureInPicture() } }
    }
    func setCoachProfileImageURL(_ urlString: String) {
        self.coachProfileImageURL = urlString
        if #available(iOS 15.0, *) { if pipVideoCallViewControllerStorage != nil { setupPictureInPicture() } }
    }

    // MARK: - Orientation

    /// Side by side when the screen is wide (landscape), stacked otherwise —
    /// the web stacks below 768px and on tall windows (aspect < 7:5).
    func updateStackViewForCurrentOrientation(for size: CGSize? = nil) {
        let bounds = size ?? view.bounds.size
        let isWide = bounds.width > 0 && bounds.height > 0 && bounds.width / bounds.height >= 7.0 / 5.0
        newMainStackView.axis = isWide ? .horizontal : .vertical
        newMainStackView.spacing = isWide ? 16 : 12
        if isUIInitialized, newMainStackView.superview != nil {
            applyTileStackWidthCap()
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in
            if self.isUIInitialized { self.updateStackViewForCurrentOrientation(for: size) }
            if self.documentShareActivated { self.handleDocumentShareOrientationChange() }
        }, completion: nil)
    }

    // MARK: - Video Track

    func attachVideoTrack(_ track: VideoTrack, for participantId: ParticipantID, isLocal: Bool) {
        guard isUIInitialized else { return }

        if isAudioModeOnly {
            // In audio-only mode, don't show video — avatar placeholders are visible
            // Still assign remote track for PiP source (even though main UI hides it)
            if !isLocal {
                newRemoteVideoView.track = track
                pipRemoteVideoView?.track = track
            }
            return
        }

        if isLocal {
            newLocalVideoView.track = track
            pipLocalVideoView?.track = track
        } else {
            newRemoteVideoView.track = track
            pipRemoteVideoView?.track = track
            // The connecting screen waits for the AI's video before it leaves
            DispatchQueue.main.async { [weak self] in
                guard let self = self, !self.remoteVideoReady else { return }
                self.remoteVideoReady = true
                self.revealCallUIIfReady()
            }
        }
    }

    // MARK: - Timer Display

    func updateNewTimer(currentTime: TimeInterval, maxTime: TimeInterval) {
        let remaining = maxTime - currentTime
        let isEnding = remaining <= 60 && remaining > 0
        let textColor: UIColor = isEnding ? .white : CallStyle.theme.primary

        let text = NSMutableAttributedString(string: formatTime(currentTime), attributes: [
            .foregroundColor: textColor,
        ])
        text.append(NSAttributedString(string: " / \(formatTime(maxTime))", attributes: [
            .foregroundColor: textColor.withAlphaComponent(0.7),
            .font: UIFont.monospacedDigitSystemFont(ofSize: newTimerLabel.font.pointSize, weight: .medium),
        ]))
        newTimerLabel.attributedText = text
        timerIconView.tintColor = textColor
        timerPillView.backgroundColor = isEnding ? CallTheme.danger : .white
        timerProgressFill.backgroundColor = isEnding ? CallTheme.overTimeProgress : .white

        // Progress line: share of the session used
        let used = maxTime > 0 ? max(0.001, min(1, CGFloat(currentTime / maxTime))) : 0.001
        if let current = timerProgressWidthConstraint, abs(current.multiplier - used) > 0.0001 {
            current.isActive = false
            let next = timerProgressFill.widthAnchor.constraint(equalTo: timerProgressTrack.widthAnchor, multiplier: used)
            next.isActive = true
            timerProgressWidthConstraint = next
            UIView.animate(withDuration: 0.9, delay: 0, options: [.curveLinear, .allowUserInteraction]) {
                self.timerProgressTrack.layoutIfNeeded()
            }
        }
    }

    private func formatTime(_ timeInterval: TimeInterval) -> String {
        let minutes = Int(timeInterval) / 60
        let seconds = Int(timeInterval) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    // MARK: - Controls

    func updateControls() {
        updateMediaControlButton(newMicButton, isOn: callClient.inputs.microphone.isEnabled)
        updateMediaControlButton(newCameraButton, isOn: callClient.inputs.camera.isEnabled)
    }

    // MARK: - Button Feedback

    @objc func buttonTouchDown(_ sender: UIButton) {
        UIView.animate(withDuration: 0.1) { sender.transform = CGAffineTransform(scaleX: 0.95, y: 0.95); sender.alpha = 0.9 }
    }
    @objc func buttonTouchUp(_ sender: UIButton) {
        UIView.animate(withDuration: 0.1) { sender.transform = .identity; sender.alpha = 1.0 }
    }
}
