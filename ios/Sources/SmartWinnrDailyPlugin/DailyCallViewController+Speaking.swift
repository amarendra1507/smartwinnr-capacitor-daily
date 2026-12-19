//
//  DailyCallViewController+Speaking.swift
//  SmartwinnrCapacitorDaily
//
//  Extracted from DailyCallViewController.swift
//

import UIKit
import Daily

// MARK: - Data Models

struct DailyParticipant {
    let id: String
    let name: String
    var isSpeaking: Bool
    var isThinking: Bool
    var isActiveSpeaker: Bool
    var lastSpokenAt: TimeInterval
    var turnNumber: Int

    init(id: String, name: String) {
        self.id = id
        self.name = name
        self.isSpeaking = false
        self.isThinking = false
        self.isActiveSpeaker = false
        self.lastSpokenAt = 0
        self.turnNumber = 0
    }
}

struct TurnRecord {
    let turn: Int
    let speaker: String
    let speakerName: String
    let action: String
    let timestamp: TimeInterval
    let duration: TimeInterval?
}

// MARK: - Speaking State Management

extension DailyCallViewController {

    func updateParticipantSpeakingState(participantId: ParticipantID, isSpeaking: Bool, isLocal: Bool) {
        print("[AudioDebug] updateParticipantSpeakingState called - participantId: \(participantId), isSpeaking: \(isSpeaking), isLocal: \(isLocal), isAudioModeOnly: \(isAudioModeOnly)")
        print("[AudioDebug]   participantStates keys: \(participantStates.keys.map { $0.description })")

        // If participant not yet registered, create one so animation can proceed
        if participantStates[participantId] == nil {
            let name = isLocal ? userName : coachName
            print("[AudioDebug]   participant NOT found in states, auto-registering as '\(name)'")
            participantStates[participantId] = DailyParticipant(id: participantId.description, name: name)
        }

        guard var participant = participantStates[participantId] else { return }

        let wasSpeaking = participant.isSpeaking
        participant.isSpeaking = isSpeaking
        participant.isActiveSpeaker = isSpeaking
        participantStates[participantId] = participant

        if isSpeaking {
            participant.isThinking = false
            participantStates[participantId] = participant
            stopThinkingAnimation(for: participantId)
        }

        print("[AudioDebug]   wasSpeaking: \(wasSpeaking), now isSpeaking: \(isSpeaking), calling updateSpeakingIndicator")
        updateSpeakingIndicator(for: participantId, isSpeaking: isSpeaking)

        // Mirror the state into the PiP window so the viewer sees live
        // thinking / listening / speaking labels there too.
        refreshPipAiStateFromParticipants()
        refreshPipUserSpeakingFromParticipants()

        if isSpeaking && !wasSpeaking {
            if isLocal {
                if isAnyAiSpeaking() {
                    forceStopBotSpeakingAnimations()
                }
                handleUserStartedSpeaking(participantId: participantId)
            } else {
                handleAiStartedSpeaking(participantId: participantId)
            }
        } else if !isSpeaking && wasSpeaking {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if let currentParticipant = self.participantStates[participantId], !currentParticipant.isSpeaking {
                    if isLocal {
                        self.handleUserStoppedSpeaking(participantId: participantId)
                    } else {
                        self.handleAiStoppedSpeaking(participantId: participantId)
                    }
                }
            }
        }
    }

    func setAiThinkingState(isThinking: Bool) {
        print("[AudioDebug] setAiThinkingState called - isThinking: \(isThinking), isAudioModeOnly: \(isAudioModeOnly)")
        print("[AudioDebug]   isAnyUserSpeaking: \(isAnyUserSpeaking()), isAnyAiSpeaking: \(isAnyAiSpeaking())")

        if isThinking && (isAnyUserSpeaking() || isAnyAiSpeaking()) {
            print("[AudioDebug]   ⏭ Skipping thinking — someone is speaking")
            return
        }

        for (participantId, var participant) in participantStates {
            let isLocalParticipant = participantId == callClient.participants.local.id
            let isAiParticipant = !participant.id.contains("local") && !isLocalParticipant

            print("[AudioDebug]   checking participant '\(participant.id)' isLocal: \(isLocalParticipant), isAi: \(isAiParticipant), isSpeaking: \(participant.isSpeaking)")

            if isAiParticipant {
                if !participant.isSpeaking {
                    participant.isThinking = isThinking
                    participantStates[participantId] = participant

                    if isThinking {
                        print("[AudioDebug]   ▶ Starting thinking animation for \(participantId)")
                        startThinkingAnimation(for: participantId)
                    } else {
                        print("[AudioDebug]   ⏹ Stopping thinking animation for \(participantId)")
                        stopThinkingAnimation(for: participantId)
                    }
                    refreshPipAiStateFromParticipants()
                } else {
                    print("[AudioDebug]   ⏭ AI participant is speaking, skip thinking change")
                }
            }
        }
    }

    func isAnyAiSpeaking() -> Bool {
        return participantStates.values.contains { participant in
            !participant.id.contains("local") && participant.isSpeaking
        }
    }

    func isAnyUserSpeaking() -> Bool {
        return participantStates.values.contains { participant in
            participant.id.contains("local") && participant.isSpeaking
        }
    }

    func forceStopBotSpeakingAnimations() {
        for (participantId, var participant) in participantStates {
            let isLocalParticipant = participantId == callClient.participants.local.id
            let isAiParticipant = !participant.id.contains("local") && !isLocalParticipant

            if isAiParticipant && participant.isSpeaking {
                participant.isSpeaking = false
                participant.isActiveSpeaker = false
                participantStates[participantId] = participant
                updateSpeakingIndicator(for: participantId, isSpeaking: false)
                stopThinkingAnimation(for: participantId)
            }
        }
    }

    // MARK: - Visual Indicators

    func updateSpeakingIndicator(for participantId: ParticipantID, isSpeaking: Bool) {
        let isLocalParticipant = participantId == callClient.participants.local.id
        let indicatorRow = isLocalParticipant ? localIndicatorRow : remoteIndicatorRow

        print("[AudioDebug] updateSpeakingIndicator - isLocal: \(isLocalParticipant), isSpeaking: \(isSpeaking), isAudioMode: \(isAudioModeOnly)")

        if isSpeaking {
            setTileRing(isLocal: isLocalParticipant, state: .speaking)
            addSpeakingPill(to: indicatorRow, participantId: participantId)
        } else {
            // The AI may still be thinking after it stops speaking; the thinking
            // pill's presence decides which ring stays.
            let stillThinking = !isLocalParticipant && remoteIndicatorRow.subviews.contains {
                $0.accessibilityIdentifier == "thinking_\(participantId)"
            }
            setTileRing(isLocal: isLocalParticipant, state: stillThinking ? .thinking : .none)
            removeSpeakingPill(from: indicatorRow, participantId: participantId)
        }
    }

    enum TileRingState { case none, speaking, thinking }

    /// Web two-way tile: a 3pt state-colour ring with a thin white line inside it,
    /// drawn above the picture, plus a pulsing outer glow (speaking only pulses).
    func setTileRing(isLocal: Bool, state: TileRingState) {
        let ringView = isLocal ? localTileRingView : remoteTileRingView
        let wrapper = isLocal ? localTileWrapper : remoteTileWrapper

        ringView.layer.removeAnimation(forKey: "ring_glow")
        wrapper.layer.removeAnimation(forKey: "tile_glow")
        ringView.layer.sublayers?.filter { $0.name == "ring_inner" }.forEach { $0.removeFromSuperlayer() }

        guard state != .none else {
            UIView.animate(withDuration: 0.2) { ringView.alpha = 0 }
            wrapper.layer.shadowColor = UIColor.black.cgColor
            wrapper.layer.shadowOffset = CGSize(width: 0, height: 16)
            wrapper.layer.shadowRadius = 22
            wrapper.layer.shadowOpacity = 0.45
            return
        }

        let color = state == .speaking ? CallTheme.speaking : CallTheme.thinking
        ringView.layer.borderColor = color.cgColor
        ringView.layer.borderWidth = 3

        // Thin white line just inside the coloured ring
        let inner = CAShapeLayer()
        inner.name = "ring_inner"
        let insetRect = ringView.bounds.insetBy(dx: 4, dy: 4)
        inner.path = UIBezierPath(roundedRect: insetRect, cornerRadius: max(0, ringView.layer.cornerRadius - 4)).cgPath
        inner.fillColor = UIColor.clear.cgColor
        inner.strokeColor = UIColor.white.withAlphaComponent(0.9).cgColor
        inner.lineWidth = 2
        ringView.layer.addSublayer(inner)

        UIView.animate(withDuration: 0.2) { ringView.alpha = 1 }

        wrapper.layer.shadowColor = color.cgColor
        wrapper.layer.shadowOffset = .zero
        wrapper.layer.shadowRadius = state == .speaking ? 22 : 16
        wrapper.layer.shadowOpacity = state == .speaking ? 0.45 : 0.35

        guard state == .speaking else { return }
        // tw-speak-glow: 1.6s breathing glow
        let radius = CABasicAnimation(keyPath: "shadowRadius")
        radius.fromValue = 16
        radius.toValue = 30
        let opacity = CABasicAnimation(keyPath: "shadowOpacity")
        opacity.fromValue = 0.35
        opacity.toValue = 0.6
        let glow = CAAnimationGroup()
        glow.animations = [radius, opacity]
        glow.duration = 0.8
        glow.autoreverses = true
        glow.repeatCount = .infinity
        glow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        wrapper.layer.add(glow, forKey: "tile_glow")
    }

    // Match web: .speaking-indicator pill with mic icon + eq bars
    private func addSpeakingPill(to indicatorRow: UIView, participantId: ParticipantID) {
        let tag = "speaking_pill_\(participantId)"
        // Don't add duplicate
        if indicatorRow.subviews.contains(where: { $0.accessibilityIdentifier == tag }) { return }

        let pill = UIView()
        pill.accessibilityIdentifier = tag
        // Web two-way: solid green pill with white mic and bars
        pill.backgroundColor = CallTheme.speaking
        pill.layer.cornerRadius = 14
        pill.layer.shadowColor = CallTheme.speaking.cgColor
        pill.layer.shadowOffset = CGSize(width: 0, height: 4)
        pill.layer.shadowRadius = 7
        pill.layer.shadowOpacity = 0.8
        pill.translatesAutoresizingMaskIntoConstraints = false

        // Mic icon
        let micIcon = UIImageView(image: UIImage(systemName: "mic.fill"))
        micIcon.tintColor = .white
        micIcon.contentMode = .scaleAspectFit
        micIcon.translatesAutoresizingMaskIntoConstraints = false

        // Eq bars — animate height constraints (CAAnimation + Auto Layout don't mix)
        let barsStack = UIStackView()
        barsStack.axis = .horizontal
        barsStack.spacing = 2
        barsStack.alignment = .bottom
        barsStack.translatesAutoresizingMaskIntoConstraints = false

        let maxH: [CGFloat] = [5, 10, 7, 12]
        let minH: [CGFloat] = [2, 3, 2, 4]
        var barHeightConstraints: [NSLayoutConstraint] = []

        for i in 0..<4 {
            let bar = UIView()
            bar.backgroundColor = .white
            bar.layer.cornerRadius = 1.5
            bar.translatesAutoresizingMaskIntoConstraints = false
            barsStack.addArrangedSubview(bar)
            let hc = bar.heightAnchor.constraint(equalToConstant: maxH[i])
            NSLayoutConstraint.activate([
                bar.widthAnchor.constraint(equalToConstant: 3),
                hc,
            ])
            barHeightConstraints.append(hc)
        }

        // Looping height animation
        func animateEqBars() {
            for (i, hc) in barHeightConstraints.enumerated() {
                UIView.animate(withDuration: 0.25, delay: Double(i) * 0.08, options: [.curveEaseInOut]) {
                    hc.constant = minH[i]
                    barsStack.layoutIfNeeded()
                } completion: { _ in
                    UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut]) {
                        hc.constant = maxH[i]
                        barsStack.layoutIfNeeded()
                    }
                }
            }
        }

        // Tag the timer so we can stop it when pill is removed
        let eqTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak barsStack] timer in
            guard barsStack?.window != nil else { timer.invalidate(); return }
            animateEqBars()
        }
        // Store timer reference on the pill for cleanup
        objc_setAssociatedObject(pill, UnsafeRawPointer(bitPattern: 1)!, eqTimer, .OBJC_ASSOCIATION_RETAIN)

        // Initial kick
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { animateEqBars() }

        pill.addSubview(micIcon)
        pill.addSubview(barsStack)

        indicatorRow.addSubview(pill)

        NSLayoutConstraint.activate([
            pill.leadingAnchor.constraint(equalTo: indicatorRow.leadingAnchor),
            pill.centerYAnchor.constraint(equalTo: indicatorRow.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: 28),
            micIcon.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 11),
            micIcon.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            micIcon.widthAnchor.constraint(equalToConstant: 14),
            micIcon.heightAnchor.constraint(equalToConstant: 14),
            barsStack.leadingAnchor.constraint(equalTo: micIcon.trailingAnchor, constant: 5),
            barsStack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            barsStack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -11),
        ])

        pill.alpha = 0
        pill.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        UIView.animate(withDuration: 0.3) {
            pill.alpha = 1
            pill.transform = .identity
        }
    }

    private func removeSpeakingPill(from indicatorRow: UIView, participantId: ParticipantID) {
        let tag = "speaking_pill_\(participantId)"
        for subview in indicatorRow.subviews where subview.accessibilityIdentifier == tag {
            // Stop the eq animation timer
            if let timer = objc_getAssociatedObject(subview, UnsafeRawPointer(bitPattern: 1)!) as? Timer {
                timer.invalidate()
            }
            UIView.animate(withDuration: 0.2, animations: {
                subview.alpha = 0
                subview.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
            }) { _ in
                subview.removeFromSuperview()
            }
        }
    }

    func getVideoViewForParticipant(_ participantId: ParticipantID) -> VideoView? {
        if participantId == callClient.participants.local.id {
            return newLocalVideoView
        }
        return newRemoteVideoView
    }

    // MARK: - Thinking Animations
    // Match web: .thinking-indicator with .thinking-orb (3 purple dots)

    func startThinkingAnimation(for participantId: ParticipantID) {
        let isLocal = participantId == callClient.participants.local.id
        print("[AudioDebug] startThinkingAnimation - participantId: \(participantId), isLocal: \(isLocal), isAudioModeOnly: \(isAudioModeOnly)")
        if isLocal {
            print("[AudioDebug]   ⏭ Skipping — local participant")
            return
        }

        let tag = "thinking_\(participantId)"
        // Don't add duplicate
        if remoteIndicatorRow.subviews.contains(where: { $0.accessibilityIdentifier == tag }) {
            print("[AudioDebug]   ⏭ Skipping — thinking pill already exists")
            return
        }
        print("[AudioDebug]   remoteIndicatorRow frame: \(remoteIndicatorRow.frame), isHidden: \(remoteIndicatorRow.isHidden), window: \(String(describing: remoteIndicatorRow.window))")

        // Web two-way: amber pill with dark brown dots
        let pill = UIView()
        pill.accessibilityIdentifier = tag
        pill.backgroundColor = CallTheme.thinking
        pill.layer.cornerRadius = 14
        pill.layer.shadowColor = CallTheme.thinking.cgColor
        pill.layer.shadowOffset = CGSize(width: 0, height: 4)
        pill.layer.shadowRadius = 7
        pill.layer.shadowOpacity = 0.8
        pill.translatesAutoresizingMaskIntoConstraints = false

        // 3 orb dots
        let dotsStack = UIStackView()
        dotsStack.axis = .horizontal
        dotsStack.spacing = 4
        dotsStack.alignment = .center
        dotsStack.translatesAutoresizingMaskIntoConstraints = false

        for i in 0..<3 {
            let dot = UIView()
            dot.backgroundColor = CallTheme.thinkingDots
            dot.layer.cornerRadius = 3
            dot.translatesAutoresizingMaskIntoConstraints = false
            dotsStack.addArrangedSubview(dot)
            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: 6),
                dot.heightAnchor.constraint(equalToConstant: 6),
            ])
            // Match web: orbPulse animation
            let anim = CAKeyframeAnimation(keyPath: "transform.scale")
            anim.values = [0.6, 1.15, 0.6]
            anim.keyTimes = [0, 0.5, 1.0]
            anim.duration = 1.4
            anim.repeatCount = .infinity
            anim.beginTime = CACurrentMediaTime() + Double(i) * 0.2
            dot.layer.add(anim, forKey: "orb_\(i)")

            let opacityAnim = CAKeyframeAnimation(keyPath: "opacity")
            opacityAnim.values = [0.35, 1.0, 0.35]
            opacityAnim.keyTimes = [0, 0.5, 1.0]
            opacityAnim.duration = 1.4
            opacityAnim.repeatCount = .infinity
            opacityAnim.beginTime = CACurrentMediaTime() + Double(i) * 0.2
            dot.layer.add(opacityAnim, forKey: "orb_opacity_\(i)")
        }

        pill.addSubview(dotsStack)
        remoteIndicatorRow.addSubview(pill)

        NSLayoutConstraint.activate([
            pill.leadingAnchor.constraint(equalTo: remoteIndicatorRow.leadingAnchor),
            pill.centerYAnchor.constraint(equalTo: remoteIndicatorRow.centerYAnchor),
            pill.heightAnchor.constraint(equalToConstant: 28),
            dotsStack.centerXAnchor.constraint(equalTo: pill.centerXAnchor),
            dotsStack.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            dotsStack.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 11),
            dotsStack.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -11),
        ])

        // Amber ring unless the AI is speaking (speaking wins)
        let aiSpeaking = remoteIndicatorRow.subviews.contains { $0.accessibilityIdentifier == "speaking_pill_\(participantId)" }
        if !aiSpeaking {
            setTileRing(isLocal: false, state: .thinking)
        }

        pill.alpha = 0
        pill.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        UIView.animate(withDuration: 0.3) {
            pill.alpha = 1
            pill.transform = .identity
        }
    }

    func stopThinkingAnimation(for participantId: ParticipantID) {
        let tag = "thinking_\(participantId)"
        let hadThinking = remoteIndicatorRow.subviews.contains { $0.accessibilityIdentifier == tag }
        let aiSpeaking = remoteIndicatorRow.subviews.contains { $0.accessibilityIdentifier == "speaking_pill_\(participantId)" }
        if hadThinking && !aiSpeaking {
            setTileRing(isLocal: false, state: .none)
        }
        for subview in remoteIndicatorRow.subviews where subview.accessibilityIdentifier == tag {
            subview.layer.removeAllAnimations()
            UIView.animate(withDuration: 0.2, animations: {
                subview.alpha = 0
                subview.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
            }) { _ in
                subview.removeFromSuperview()
            }
        }
    }

    // MARK: - Turn-based Conversation Management

    func handleUserStartedSpeaking(participantId: ParticipantID) {
        guard isUserTurn else { return }

        forceStopBotSpeakingAnimations()

        var participant = participantStates[participantId] ?? DailyParticipant(id: participantId.description, name: userName)
        participant.lastSpokenAt = Date().timeIntervalSince1970
        participant.turnNumber = currentTurn
        participantStates[participantId] = participant

        recordTurn(speaker: "user", action: "started", speakerName: userName)
    }

    func handleUserStoppedSpeaking(participantId: ParticipantID) {
        guard isUserTurn else { return }

        if let participant = participantStates[participantId] {
            let speakingDuration = Date().timeIntervalSince1970 - participant.lastSpokenAt
            recordTurn(speaker: "user", action: "stopped", speakerName: userName, duration: speakingDuration)
            switchToAiTurn()
        }
    }

    func handleAiStartedSpeaking(participantId: ParticipantID) {
        guard !isUserTurn else { return }

        var participant = participantStates[participantId] ?? DailyParticipant(id: participantId.description, name: coachName)
        participant.lastSpokenAt = Date().timeIntervalSince1970
        participant.turnNumber = currentTurn
        participantStates[participantId] = participant

        setAiThinkingState(isThinking: false)
        recordTurn(speaker: "ai", action: "started", speakerName: coachName)
    }

    func handleAiStoppedSpeaking(participantId: ParticipantID) {
        guard !isUserTurn else { return }

        if let participant = participantStates[participantId] {
            let speakingDuration = Date().timeIntervalSince1970 - participant.lastSpokenAt
            recordTurn(speaker: "ai", action: "stopped", speakerName: coachName, duration: speakingDuration)
            switchToUserTurn()
        }
    }

    func switchToAiTurn() {
        isUserTurn = false
        currentTurn += 1

        if !isAnyUserSpeaking() {
            setAiThinkingState(isThinking: true)
        }
    }

    func switchToUserTurn() {
        isUserTurn = true
        currentTurn += 1

        if isAnyAiSpeaking() {
            forceStopBotSpeakingAnimations()
        }
    }

    func recordTurn(speaker: String, action: String, speakerName: String, duration: TimeInterval? = nil) {
        let turnRecord = TurnRecord(
            turn: currentTurn,
            speaker: speaker,
            speakerName: speakerName,
            action: action,
            timestamp: Date().timeIntervalSince1970,
            duration: duration
        )
        conversationTurns.append(turnRecord)
    }

    func initializeTurnSystem() {
        currentTurn = 1
        isUserTurn = !aiFirst
        conversationTurns = []

        for (participantId, var participant) in participantStates {
            participant.turnNumber = 0
            participant.lastSpokenAt = 0
            participantStates[participantId] = participant
        }

        if aiFirst {
            switchToAiTurn()
        }
    }

    func cleanupTurnSystem() {
        setAiThinkingState(isThinking: false)

        currentTurn = 0
        isUserTurn = true
        conversationTurns = []

        if #available(iOS 15.0, *) {
            stopPictureInPicture()
        }
    }

    // MARK: - Animation Helper Methods

    func findParticipantId(from stringId: String) -> ParticipantID? {
        if let exactMatch = participantStates.keys.first(where: { $0.description == stringId }) {
            return exactMatch
        }

        if stringId.contains("local") {
            return callClient.participants.local.id
        }

        return participantStates.keys.first { !$0.description.contains("local") }
    }

    /// Returns the correct view to animate for a participant.
    /// In audio-only mode, returns the avatar view; in video mode, returns the video view.
    private func animationTargetView(for participantId: ParticipantID) -> UIView? {
        let isLocal = participantId == callClient.participants.local.id
        if isAudioModeOnly {
            return isLocal ? localAvatarView : remoteAvatarView
        }
        return getVideoViewForParticipant(participantId)
    }

    /// Returns the correct container view to animate for a participant.
    /// In audio-only mode, returns the avatar view; in video mode, returns the video container.
    private func animationContainerView(for participantId: ParticipantID) -> UIView {
        let isLocal = participantId == callClient.participants.local.id
        if isAudioModeOnly {
            return isLocal ? localAvatarView : remoteAvatarView
        }
        return isLocal ? newLocalVideoContainer : newRemoteVideoContainer
    }

    func triggerPulseAnimation(for participantId: ParticipantID, duration: TimeInterval, intensity: Float) {
        guard let targetView = animationTargetView(for: participantId) else { return }

        let pulseAnimation = CABasicAnimation(keyPath: "transform.scale")
        pulseAnimation.duration = duration
        pulseAnimation.fromValue = 1.0
        pulseAnimation.toValue = 1.0 + (intensity * 0.1)
        pulseAnimation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulseAnimation.autoreverses = true
        pulseAnimation.repeatCount = 1

        targetView.layer.add(pulseAnimation, forKey: "server_pulse_animation")
    }

    func triggerHighlightAnimation(for participantId: ParticipantID, duration: TimeInterval) {
        let targetView = animationContainerView(for: participantId)

        let originalBorderColor = targetView.layer.borderColor
        let originalBorderWidth = targetView.layer.borderWidth

        targetView.layer.borderColor = UIColor.systemYellow.cgColor
        targetView.layer.borderWidth = 6.0

        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak targetView] in
            targetView?.layer.borderColor = originalBorderColor
            targetView?.layer.borderWidth = originalBorderWidth
        }
    }

    func triggerFadeAnimation(for participantId: ParticipantID, fadeIn: Bool, duration: TimeInterval) {
        guard let targetView = animationTargetView(for: participantId) else { return }

        let fadeAnimation = CABasicAnimation(keyPath: "opacity")
        fadeAnimation.duration = duration
        fadeAnimation.fromValue = fadeIn ? 0.0 : 1.0
        fadeAnimation.toValue = fadeIn ? 1.0 : 0.3
        fadeAnimation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        targetView.layer.add(fadeAnimation, forKey: "server_fade_animation")
    }

    func handleCustomAnimation(for participantId: ParticipantID, metadata: [String: String]?) {
        guard let metadata = metadata else { return }

        if let animationType = metadata["type"] {
            switch animationType {
            case "bounce":
                triggerBounceAnimation(for: participantId)
            case "shake":
                triggerShakeAnimation(for: participantId)
            case "glow":
                triggerGlowAnimation(for: participantId)
            default:
                break
            }
        }
    }

    func triggerBounceAnimation(for participantId: ParticipantID) {
        guard let targetView = animationTargetView(for: participantId) else { return }

        let bounceAnimation = CAKeyframeAnimation(keyPath: "transform.scale")
        bounceAnimation.values = [1.0, 1.2, 0.9, 1.1, 1.0]
        bounceAnimation.keyTimes = [0.0, 0.3, 0.5, 0.8, 1.0]
        bounceAnimation.duration = 0.8
        bounceAnimation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        targetView.layer.add(bounceAnimation, forKey: "bounce_animation")
    }

    func triggerShakeAnimation(for participantId: ParticipantID) {
        guard let targetView = animationTargetView(for: participantId) else { return }

        let shakeAnimation = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shakeAnimation.values = [0, -10, 10, -5, 5, 0]
        shakeAnimation.keyTimes = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]
        shakeAnimation.duration = 0.5
        shakeAnimation.timingFunction = CAMediaTimingFunction(name: .linear)

        targetView.layer.add(shakeAnimation, forKey: "shake_animation")
    }

    func triggerGlowAnimation(for participantId: ParticipantID) {
        let targetView = animationContainerView(for: participantId)

        let glowAnimation = CABasicAnimation(keyPath: "shadowOpacity")
        glowAnimation.duration = 1.0
        glowAnimation.fromValue = 0.0
        glowAnimation.toValue = 1.0
        glowAnimation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        glowAnimation.autoreverses = true
        glowAnimation.repeatCount = 2

        targetView.layer.shadowColor = UIColor.cyan.cgColor
        targetView.layer.shadowRadius = 20
        targetView.layer.add(glowAnimation, forKey: "glow_animation")
    }

    // MARK: - Public Test Methods

    func testAnimationEvent(participantId: String, animationType: AnimationEvent.AnimationType, duration: TimeInterval? = nil, intensity: Float? = nil) {
        let animationEvent = AnimationEvent(
            participantId: participantId,
            animationType: animationType,
            duration: duration,
            intensity: intensity,
            metadata: nil
        )
        didReceiveAnimationEvent(animationEvent)
    }

    func testEnhancedThinkingAnimation() {
        for (participantId, participant) in participantStates {
            if !participant.id.contains("local") && participantId != callClient.participants.local.id {
                startThinkingAnimation(for: participantId)

                DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
                    self.stopThinkingAnimation(for: participantId)
                }
                break
            }
        }
    }

    func forceCleanupAnimations() {
        for (participantId, _) in participantStates {
            stopThinkingAnimation(for: participantId)
        }

        forceStopBotSpeakingAnimations()

        for (participantId, var participant) in participantStates {
            participant.isSpeaking = false
            participant.isThinking = false
            participant.isActiveSpeaker = false
            participantStates[participantId] = participant
        }
    }
}
