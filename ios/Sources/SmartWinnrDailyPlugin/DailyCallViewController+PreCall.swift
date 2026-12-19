//
//  DailyCallViewController+PreCall.swift
//  SmartwinnrCapacitorDaily
//
//  Native pre-call screen: lets the user pick the audio route and camera,
//  see a live camera preview, and confirm the microphone is actually
//  capturing (live level meter) BEFORE joining the call. Reuses the single
//  `callClient` for preview, so there is no second-instance device contention.
//

import UIKit
import Daily
import AVFoundation

// MARK: - Audio route helpers

extension AudioDeviceType {
    /// User-facing label for the route picker.
    var displayName: String {
        switch self {
        case .bluetooth:    return L10n("Bluetooth")
        case .speakerphone: return L10n("Speaker")
        case .wired:        return L10n("Wired")
        case .earpiece:     return L10n("Phone")
        @unknown default:   return rawValue.capitalized
        }
    }
}

// MARK: - Pre-call overlay management

extension DailyCallViewController {

    /// Builds and shows the pre-call overlay, enables preview inputs, and starts
    /// the local audio-level observer so the mic meter is live.
    func presentPreCallOverlay() {
        preCallActive = true
        // The pre-call page is light, so the status bar switches to dark content
        // while it is up (see preferredStatusBarStyle in +UI).
        setNeedsStatusBarAppearanceUpdate()

        let preCall = PreCallView(
            isAudioModeOnly: isAudioModeOnly,
            userName: userName,
            coachName: coachName,
            coachingTitle: coachingTitle,
            coachImage: coachProfileImage,
            coachImageURL: coachProfileImageURL
        )
        preCall.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(preCall)
        NSLayoutConstraint.activate([
            preCall.topAnchor.constraint(equalTo: view.topAnchor),
            preCall.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            preCall.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            preCall.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        preCallView = preCall

        // Wire user actions back to the live preview client.
        preCall.onSelectRoute = { [weak self] route in
            guard let self = self else { return }
            // Store the choice; it's applied to the Daily SDK at join time
            // (applyPreferredAudioRoute). Pre-join the SDK isn't connected, so
            // we also re-point the AVAudioEngine session at the new route so the
            // meter reflects the selected input.
            self.selectedAudioDevice = route
            self.applyPreCallRouteOverride(route)
        }
        preCall.onFlipCamera = { [weak self] in
            self?.flipPreCallCamera()
        }
        preCall.onJoin = { [weak self] in
            self?.handlePreCallJoin()
        }
        preCall.onCancel = { [weak self] in
            self?.handlePreCallCancel()
        }
        preCall.onOpenSettings = {
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        }

        // Coming back from Settings: re-run the camera and microphone checks so a
        // permission the user just granted takes effect without leaving the screen.
        preCallAppActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self = self, self.preCallActive else { return }
            self.startPreCallCamera()
            self.startPreCallMicMonitor()
        }

        startPreCallCamera()

        // Drive the mic level meter directly from the microphone (works pre-join).
        startPreCallMicMonitor()

        // Populate the route picker from whatever the SDK already knows; the
        // `availableDevicesUpdated` delegate will refine it as devices settle.
        updatePreCallRoutes(from: callClient.availableDevices)
    }

    /// Enables ONLY the camera for preview WITHOUT joining — this produces the
    /// local camera track. The microphone is intentionally NOT enabled on the
    /// Daily client here: pre-join, Daily does not capture mic audio and its
    /// localAudioLevel observer never fires, so the meter would stay empty.
    /// We meter the mic ourselves via AVAudioEngine (see startPreCallMicMonitor),
    /// and Daily enables the mic at join time (enableMicrophoneInput).
    private func startPreCallCamera() {
        guard !isAudioModeOnly else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted:
            preCallView?.setCameraState(.blocked)
            return
        default:
            break
        }
        // Already previewing (e.g. back from Settings with nothing changed).
        if callClient.participants.local.media?.camera.track != nil {
            updatePreCallPreviewTrack()
            return
        }
        preCallView?.setCameraState(.starting)
        callClient.setInputsEnabled([.camera: true]) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success:
                self.callClient.updateInputs(.set(
                    camera: .set(settings: .set(facingMode: .set(self.selectedCameraFacingMode)))
                ), completion: nil)
                DispatchQueue.main.async { [weak self] in
                    self?.updatePreCallPreviewTrack()
                }
            case .failure(let error):
                print("[AudioDebug] precall setInputsEnabled FAILED: \(error.localizedDescription)")
                DispatchQueue.main.async { [weak self] in
                    let status = AVCaptureDevice.authorizationStatus(for: .video)
                    self?.preCallView?.setCameraState(status == .authorized ? .unavailable : .blocked)
                }
            }
        }
    }

    /// Tears down preview state shared by Join and Cancel.
    private func teardownPreCall() {
        preCallActive = false
        if let observer = preCallAppActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            preCallAppActiveObserver = nil
        }
        stopPreCallMicMonitor()
        preCallView?.removeFromSuperview()
        preCallView = nil
        // Back to the dark themed stage: light status bar content again.
        setNeedsStatusBarAppearanceUpdate()
    }

    /// User confirmed — capture selections (already applied live) and join.
    /// Runs once: the view also locks its Join button on the first tap.
    private func handlePreCallJoin() {
        guard preCallActive else { return }
        teardownPreCall()
        proceedToJoin()
    }

    /// User backed out of the call from the pre-call screen.
    private func handlePreCallCancel() {
        guard preCallActive else { return }
        teardownPreCall()
        leave()
    }

    /// Flip front/back camera in the live preview.
    private func flipPreCallCamera() {
        guard !isAudioModeOnly else { return }
        selectedCameraFacingMode = (selectedCameraFacingMode == .user) ? .environment : .user
        callClient.updateInputs(.set(
            camera: .set(settings: .set(facingMode: .set(selectedCameraFacingMode)))
        ), completion: nil)
    }

    /// Refresh the audio-route options from the SDK's available devices.
    func updatePreCallRoutes(from devices: Devices) {
        // The SDK lists concrete audio Devices; map them to the high-level
        // route types iOS actually selects between (bluetooth/speaker/wired/
        // earpiece), de-duplicated and in a stable order.
        var routes: [AudioDeviceType] = []
        for device in devices.audio {
            if let type = AudioDeviceType(deviceID: device.deviceID), !routes.contains(type) {
                routes.append(type)
            }
        }
        if routes.isEmpty {
            // Fall back to the route the SDK currently reports as active.
            routes = [callClient.audioDevice]
        }
        let active = selectedAudioDevice ?? callClient.audioDevice
        preCallView?.setRoutes(routes, selected: active)
    }

    /// Bind the local camera preview track into the pre-call view.
    func updatePreCallPreviewTrack() {
        guard preCallActive, !isAudioModeOnly else { return }
        let track = callClient.participants.local.media?.camera.track
        preCallView?.setPreviewTrack(track)
        if track != nil {
            preCallView?.setCameraState(.working)
        }
    }

    // MARK: - Pre-call microphone metering

    /// Starts a direct microphone tap (AVAudioEngine) to drive the pre-call level
    /// meter. Needed because Daily's localAudioLevel observer only emits once the
    /// call is connected — before join() it never fires. Gated on mic permission.
    func startPreCallMicMonitor() {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            preCallView?.setMicPermissionGranted()
            beginPreCallAudioEngine()
        case .undetermined:
            preCallView?.setMicWaitingForPermission()
            session.requestRecordPermission { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self = self, self.preCallActive else { return }
                    if granted {
                        self.preCallView?.setMicPermissionGranted()
                        self.beginPreCallAudioEngine()
                    } else {
                        self.preCallView?.showMicPermissionDenied()
                    }
                }
            }
        case .denied:
            preCallView?.showMicPermissionDenied()
        @unknown default:
            preCallView?.setMicPermissionGranted()
            beginPreCallAudioEngine()
        }
    }

    private func beginPreCallAudioEngine(attempt: Int = 0) {
        guard preCallActive, preCallAudioEngine == nil else { return }
        // Configure the session AND point its input/output at the selected route
        // so the level meter tests the same device the call will use.
        configurePreCallAudioSession()

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.inputFormat(forBus: 0)
        // Guard against a 0-channel/0-rate format (can happen if the input route
        // isn't ready yet) — installing a tap with that format would crash.
        guard format.channelCount > 0 else {
            // The input route can take a moment to come up (first permission
            // grant, Bluetooth connecting). Retry briefly instead of leaving the
            // meter dead for the whole pre-call screen.
            print("[AudioDebug] precall mic monitor: input format not ready (attempt \(attempt))")
            if attempt < 5 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.beginPreCallAudioEngine(attempt: attempt + 1)
                }
            }
            return
        }

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let channelData = buffer.floatChannelData?[0] else { return }
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0 else { return }
            var sumSquares: Float = 0
            for i in 0..<frameCount {
                let sample = channelData[i]
                sumSquares += sample * sample
            }
            let rms = sqrt(sumSquares / Float(frameCount))
            // Audio level is logarithmic — a linear RMS map keeps the meter pinned
            // near the bottom. Convert to dBFS and map a speech-relevant window
            // (-50 dB silence floor … -10 dB loud) across the full meter range.
            let db = 20 * log10(max(rms, 1e-7))
            let minDb: Float = -50
            let maxDb: Float = -10
            let level = max(0, min(1, (db - minDb) / (maxDb - minDb)))
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.preCallActive else { return }
                self.preCallView?.setMicLevel(level)
            }
        }

        engine.prepare()
        do {
            try engine.start()
            preCallAudioEngine = engine
            print("[AudioDebug] precall mic monitor started")
        } catch {
            print("[AudioDebug] precall mic monitor start FAILED: \(error.localizedDescription)")
            input.removeTap(onBus: 0)
            if attempt < 5 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.beginPreCallAudioEngine(attempt: attempt + 1)
                }
            }
        }
    }

    /// Stops the microphone tap and releases the audio session so the Daily SDK
    /// can take it over cleanly when the call joins.
    func stopPreCallMicMonitor() {
        if let engine = preCallAudioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            preCallAudioEngine = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            print("[AudioDebug] precall mic monitor stopped")
        }
    }

    /// Re-points the pre-call AVAudioSession at the chosen route and restarts the
    /// mic tap, so the level meter actually tests the SAME input device the call
    /// will use (the selection is `selectedAudioDevice`, already set by the caller).
    /// The Daily SDK's own routing is applied at join time via applyPreferredAudioRoute.
    func applyPreCallRouteOverride(_ route: AudioDeviceType) {
        guard preCallActive else { return }
        // Tear down the running tap (without deactivating the session) and rebuild
        // it against the new input — the input format can change between routes,
        // so reusing the old tap could read the wrong device or mismatch format.
        if let engine = preCallAudioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            preCallAudioEngine = nil
        }
        beginPreCallAudioEngine()
    }

    /// Sets the pre-call session category and points its input + output at the
    /// currently `selectedAudioDevice` so the meter tests the chosen device.
    private func configurePreCallAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement,
                                    options: [.allowBluetooth, .defaultToSpeaker])
            try session.setActive(true)

            // Output port: speaker for speakerphone, otherwise the natural route.
            try session.overrideOutputAudioPort(selectedAudioDevice == .speakerphone ? .speaker : .none)

            // Input device: match the selected route so the test is faithful.
            if let route = selectedAudioDevice,
               let input = preferredInputPort(for: route, in: session) {
                try session.setPreferredInput(input)
            } else {
                try session.setPreferredInput(nil) // let iOS pick the default
            }
        } catch {
            print("[AudioDebug] precall audio session config failed: \(error.localizedDescription)")
        }
    }

    /// Maps a Daily audio route to the matching available AVAudioSession input
    /// port, so the pre-call meter captures from the device the user selected.
    private func preferredInputPort(for route: AudioDeviceType,
                                    in session: AVAudioSession) -> AVAudioSessionPortDescription? {
        let inputs = session.availableInputs ?? []
        switch route {
        case .bluetooth:
            return inputs.first { [.bluetoothHFP, .bluetoothLE].contains($0.portType) }
        case .wired:
            return inputs.first { [.headsetMic, .usbAudio, .lineIn].contains($0.portType) }
        case .speakerphone, .earpiece:
            return inputs.first { $0.portType == .builtInMic }
        @unknown default:
            return nil
        }
    }
}


// MARK: - PreCallView

/// Self-contained pre-call ("green room") UI. Owns its controls and reports
/// user intent via closures; the controller supplies the camera track and the
/// permission / mic-level updates.
///
/// One centred panel, read top to bottom: "Ready to join?" and the scenario,
/// the live camera preview (mic level pill on it), one card with who you are
/// meeting and the device checks, then the Join button right under it.
/// Landscape iPad/phone puts the preview beside the card. On phones the Join
/// button is pinned to the bottom so it is always in reach.
///
/// Guard rails: Join stays disabled (with the reason under it) until the
/// microphone may be used, locks after the first tap, and a blocked camera or
/// microphone offers "Open Settings" right in its row.
final class PreCallView: UIView {

    enum CameraState { case starting, working, blocked, unavailable }

    var onJoin: (() -> Void)?
    var onCancel: (() -> Void)?
    var onFlipCamera: (() -> Void)?
    var onSelectRoute: ((AudioDeviceType) -> Void)?
    var onOpenSettings: (() -> Void)?

    private let isAudioModeOnly: Bool
    private var theme: CallTheme { CallStyle.theme }

    // Layout
    private let contentScrollView = UIScrollView()
    private let scrollContent = UIView()
    private let panel = UIStackView()          // header, body, inline join
    private let body = UIStackView()           // preview + details card
    private var previewWidthInRow: NSLayoutConstraint?
    private var panelMaxWidth: NSLayoutConstraint?
    private let pinnedFooter = UIView()
    private var pinnedFooterHeightZero: NSLayoutConstraint?
    private let joinBlock = UIStackView()      // join button + footnote
    private var joinBlockPinnedConstraints: [NSLayoutConstraint] = []
    private var joinIsPinned: Bool?

    // Preview
    private let previewContainer = UIView()
    private let previewVideoView = VideoView()
    private let placeholderStack = UIStackView()
    private let placeholderLabel = UILabel()
    private let flipButton = UIButton(type: .system)
    private var micBars: [UIView] = []
    private var micBarHeights: [NSLayoutConstraint] = []
    private let micBarMax: [CGFloat] = [10, 16, 20, 14, 9]
    private let micBarMin: CGFloat = 4

    // Details card
    private let coachPhotoView = UIImageView()
    private let cameraRow = PreCallCheckRow(icon: "video.fill", title: L10n("Camera"))
    private let micRow = PreCallCheckRow(icon: "mic.fill", title: L10n("Microphone"))
    private let routeControl = UISegmentedControl(items: [])
    private let routeLabel = UILabel()
    private lazy var audioRow = PreCallCheckRow(icon: "speaker.wave.2.fill", title: L10n("Audio output"),
                                                trailing: makeRouteAccessory())
    private var routes: [AudioDeviceType] = []

    // Join
    private let joinButton = UIButton(type: .system)
    private let joinSpinner = UIActivityIndicatorView(style: .medium)
    private let footnoteLabel = UILabel()

    // State
    private var micPermission: MicPermission = .unknown
    private var micHeard = false
    private var loudFrames = 0
    private var isJoining = false

    private enum MicPermission { case unknown, waiting, granted, denied }

    init(isAudioModeOnly: Bool,
         userName: String,
         coachName: String,
         coachingTitle: String,
         coachImage: UIImage?,
         coachImageURL: String?) {
        self.isAudioModeOnly = isAudioModeOnly
        super.init(frame: .zero)
        backgroundColor = CallTheme.pageBackground
        buildUI(userName: userName,
                coachName: coachName,
                coachingTitle: coachingTitle,
                coachImage: coachImage,
                coachImageURL: coachImageURL)
        refreshJoinState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Public updates

    func setPreviewTrack(_ track: VideoTrack?) {
        previewVideoView.track = track
        let hasVideo = track != nil
        previewVideoView.isHidden = !hasVideo
        placeholderStack.isHidden = hasVideo
        flipButton.isHidden = !hasVideo
    }

    func setCameraState(_ state: CameraState) {
        guard !isAudioModeOnly else { return }
        switch state {
        case .starting:
            cameraRow.setState(.pending, detail: L10n("Starting camera..."))
            placeholderLabel.text = L10n("Starting camera...")
        case .working:
            cameraRow.setState(.ok, detail: L10n("Working"))
        case .blocked:
            cameraRow.setState(.warning, detail: L10n("Camera access is off. You can still join with audio."),
                               actionTitle: L10n("Open Settings")) { [weak self] in self?.onOpenSettings?() }
            placeholderLabel.text = L10n("Camera is off")
            setPreviewTrack(nil)
        case .unavailable:
            cameraRow.setState(.warning, detail: L10n("Camera is not available. You can still join with audio."))
            placeholderLabel.text = L10n("Camera is off")
            setPreviewTrack(nil)
        }
    }

    func setMicWaitingForPermission() {
        micPermission = .waiting
        micRow.setState(.pending, detail: L10n("Waiting for microphone permission..."))
        refreshJoinState()
    }

    func setMicPermissionGranted() {
        guard micPermission != .granted else { return }
        micPermission = .granted
        if !micHeard {
            micRow.setState(.pending, detail: L10n("Say something to test it"), spinning: false)
        }
        refreshJoinState()
    }

    /// Shows a clear "mic blocked" state when record permission is denied.
    /// Join stays disabled: the role play cannot work without the microphone.
    func showMicPermissionDenied() {
        micPermission = .denied
        micRow.setState(.blocked, detail: L10n("Microphone access is off. Allow it to join the role play."),
                        actionTitle: L10n("Open Settings")) { [weak self] in self?.onOpenSettings?() }
        setMicLevel(0)
        refreshJoinState()
    }

    func setMicLevel(_ level: Float) {
        // `level` is 0...1: drive the five bars in the preview pill. Idle bars
        // stay visible (short, translucent white) so the pill never looks empty.
        let clamped = CGFloat(max(0, min(1, level)))
        let shape: [CGFloat] = [0.7, 0.95, 1.0, 0.85, 0.6]
        let active = clamped > 0.08
        for (index, height) in micBarHeights.enumerated() {
            let target = micBarMin + (micBarMax[index] - micBarMin) * min(1, clamped * 1.4 * shape[index])
            height.constant = target
            micBars[index].backgroundColor = active ? CallTheme.speaking : CallTheme.whiteAlpha(0.45)
        }

        // Enough speech-level readings in total = the user was heard (stays
        // true). Counted cumulatively, so pauses between words never reset it;
        // ~6 readings is a fraction of a second of speech.
        guard micPermission == .granted, !micHeard else { return }
        if clamped > 0.12 { loudFrames += 1 }
        if loudFrames >= 6 {
            micHeard = true
            micRow.setState(.ok, detail: L10n("We can hear you"))
        }
    }

    func setRoutes(_ routes: [AudioDeviceType], selected: AudioDeviceType) {
        self.routes = routes
        routeControl.removeAllSegments()
        for (index, route) in routes.enumerated() {
            routeControl.insertSegment(withTitle: route.displayName, at: index, animated: false)
        }
        let selectedIndex = routes.firstIndex(of: selected) ?? (routes.isEmpty ? -1 : 0)
        routeControl.selectedSegmentIndex = selectedIndex
        // One route: nothing to choose, just say where the sound goes.
        let choosable = routes.count >= 2
        routeControl.isHidden = !choosable
        routeLabel.isHidden = choosable
        routeLabel.text = selectedIndex >= 0 ? routes[selectedIndex].displayName : selected.displayName
        audioRow.setState(.ok, detail: L10n("Where you hear the AI"))
    }

    // MARK: Actions

    @objc private func joinTapped() {
        guard !isJoining, micPermission == .granted else { return }
        isJoining = true
        refreshJoinState()
        onJoin?()
    }

    @objc private func cancelTapped() {
        guard !isJoining else { return }
        onCancel?()
    }

    @objc private func flipTapped() { onFlipCamera?() }

    @objc private func routeChanged() {
        let index = routeControl.selectedSegmentIndex
        guard index >= 0, index < routes.count else { return }
        onSelectRoute?(routes[index])
    }

    private func refreshJoinState() {
        let canJoin = micPermission == .granted && !isJoining
        joinButton.isEnabled = canJoin
        joinButton.backgroundColor = (canJoin || isJoining) ? theme.primary : UIColor(hex: 0xD1D5DB)
        joinButton.layer.shadowOpacity = canJoin ? 0.28 : 0
        if isJoining {
            joinButton.setTitle(L10n("Joining..."), for: .normal)
            joinSpinner.startAnimating()
        } else {
            joinButton.setTitle(L10n("Join Role Play"), for: .normal)
            joinSpinner.stopAnimating()
        }

        switch micPermission {
        case .denied:
            footnoteLabel.text = L10n("Allow microphone access to join.")
            footnoteLabel.textColor = CallTheme.danger
        case .waiting, .unknown:
            footnoteLabel.text = L10n("Waiting for microphone permission...")
            footnoteLabel.textColor = CallTheme.textMuted
        case .granted:
            footnoteLabel.text = L10n("The session will be recorded for review")
            footnoteLabel.textColor = CallTheme.textMuted
        }
    }

    // MARK: Adaptive layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }

        // Preview beside the card only in landscape with room for both.
        let sideBySide = bounds.width > bounds.height && bounds.width >= 700
        let axis: NSLayoutConstraint.Axis = sideBySide ? .horizontal : .vertical
        if body.axis != axis {
            body.axis = axis
            body.alignment = sideBySide ? .center : .fill
            previewWidthInRow?.isActive = sideBySide
        }
        panelMaxWidth?.constant = sideBySide ? 980 : 560

        // Phones (compact width) pin Join to the bottom; wider screens keep it
        // right under the card, where the eye already is.
        placeJoinBlock(pinned: bounds.width < 600)
    }

    private func placeJoinBlock(pinned: Bool) {
        guard joinIsPinned != pinned else { return }
        joinIsPinned = pinned
        joinBlock.removeFromSuperview()
        NSLayoutConstraint.deactivate(joinBlockPinnedConstraints)
        joinBlockPinnedConstraints = []

        if pinned {
            pinnedFooter.isHidden = false
            pinnedFooterHeightZero?.isActive = false
            joinBlock.translatesAutoresizingMaskIntoConstraints = false
            pinnedFooter.addSubview(joinBlock)
            joinBlockPinnedConstraints = [
                joinBlock.topAnchor.constraint(equalTo: pinnedFooter.topAnchor, constant: 12),
                joinBlock.leadingAnchor.constraint(equalTo: pinnedFooter.leadingAnchor, constant: 16),
                joinBlock.trailingAnchor.constraint(equalTo: pinnedFooter.trailingAnchor, constant: -16),
                joinBlock.bottomAnchor.constraint(equalTo: pinnedFooter.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            ]
            NSLayoutConstraint.activate(joinBlockPinnedConstraints)
        } else {
            pinnedFooter.isHidden = true
            pinnedFooterHeightZero?.isActive = true
            panel.addArrangedSubview(joinBlock)
        }
    }

    // MARK: Building

    private func buildUI(userName: String,
                         coachName: String,
                         coachingTitle: String,
                         coachImage: UIImage?,
                         coachImageURL: String?) {
        // Close button, fixed top-right of the screen
        let closeButton = makeCloseButton()
        addSubview(closeButton)

        let header = makeHeader(coachingTitle: coachingTitle)
        let preview = makePreview(userName: userName)
        let details = makeDetailsCard(coachName: coachName, coachImage: coachImage, coachImageURL: coachImageURL)

        body.axis = .vertical
        body.alignment = .fill
        body.spacing = 16
        body.addArrangedSubview(preview)
        body.addArrangedSubview(details)
        previewWidthInRow = preview.widthAnchor.constraint(equalTo: body.widthAnchor, multiplier: 0.55)

        buildJoinBlock()

        panel.axis = .vertical
        panel.alignment = .fill
        panel.spacing = 20
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.addArrangedSubview(header)
        panel.addArrangedSubview(body)

        contentScrollView.showsVerticalScrollIndicator = false
        contentScrollView.alwaysBounceVertical = true
        contentScrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollContent.translatesAutoresizingMaskIntoConstraints = false
        contentScrollView.addSubview(scrollContent)
        scrollContent.addSubview(panel)
        insertSubview(contentScrollView, belowSubview: closeButton)

        pinnedFooter.backgroundColor = CallTheme.pageBackground
        pinnedFooter.layer.shadowColor = UIColor.black.cgColor
        pinnedFooter.layer.shadowOpacity = 0.06
        pinnedFooter.layer.shadowRadius = 10
        pinnedFooter.layer.shadowOffset = CGSize(width: 0, height: -2)
        pinnedFooter.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pinnedFooter)
        let footerHeightZero = pinnedFooter.heightAnchor.constraint(equalToConstant: 0)
        pinnedFooterHeightZero = footerHeightZero

        // The panel is centred in the visible area and scrolls once taller.
        let panelWidth = panel.widthAnchor.constraint(equalTo: scrollContent.widthAnchor, constant: -40)
        panelWidth.priority = UILayoutPriority(999)
        let maxWidth = panel.widthAnchor.constraint(lessThanOrEqualToConstant: 560)
        panelMaxWidth = maxWidth
        let contentHugs = scrollContent.heightAnchor.constraint(equalTo: panel.heightAnchor, constant: 48)
        contentHugs.priority = UILayoutPriority(250)
        let centred = panel.centerYAnchor.constraint(equalTo: scrollContent.centerYAnchor)
        centred.priority = UILayoutPriority(750)

        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 12),
            closeButton.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -16),

            contentScrollView.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            contentScrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentScrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentScrollView.bottomAnchor.constraint(equalTo: pinnedFooter.topAnchor),

            pinnedFooter.leadingAnchor.constraint(equalTo: leadingAnchor),
            pinnedFooter.trailingAnchor.constraint(equalTo: trailingAnchor),
            pinnedFooter.bottomAnchor.constraint(equalTo: bottomAnchor),

            scrollContent.topAnchor.constraint(equalTo: contentScrollView.contentLayoutGuide.topAnchor),
            scrollContent.bottomAnchor.constraint(equalTo: contentScrollView.contentLayoutGuide.bottomAnchor),
            scrollContent.leadingAnchor.constraint(equalTo: contentScrollView.contentLayoutGuide.leadingAnchor),
            scrollContent.trailingAnchor.constraint(equalTo: contentScrollView.contentLayoutGuide.trailingAnchor),
            scrollContent.widthAnchor.constraint(equalTo: contentScrollView.frameLayoutGuide.widthAnchor),
            scrollContent.heightAnchor.constraint(greaterThanOrEqualTo: contentScrollView.frameLayoutGuide.heightAnchor),
            contentHugs,

            panel.centerXAnchor.constraint(equalTo: scrollContent.centerXAnchor),
            panel.topAnchor.constraint(greaterThanOrEqualTo: scrollContent.topAnchor, constant: 56),
            panel.bottomAnchor.constraint(lessThanOrEqualTo: scrollContent.bottomAnchor, constant: -24),
            panelWidth,
            maxWidth,
            centred,
        ])

        // First guess before the first layout pass; layoutSubviews keeps it right.
        placeJoinBlock(pinned: UIScreen.main.bounds.width < 600)
    }

    private func makeCloseButton() -> UIButton {
        let closeButton = UIButton(type: .system)
        let closeConfig = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: closeConfig), for: .normal)
        closeButton.tintColor = CallTheme.textDark
        closeButton.backgroundColor = .white
        closeButton.layer.cornerRadius = 18
        closeButton.layer.shadowColor = UIColor.black.cgColor
        closeButton.layer.shadowOpacity = 0.08
        closeButton.layer.shadowRadius = 6
        closeButton.layer.shadowOffset = CGSize(width: 0, height: 2)
        closeButton.accessibilityLabel = L10n("Cancel")
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        NSLayoutConstraint.activate([
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 36),
        ])
        return closeButton
    }

    /// "Ready to join?" with the scenario under it, left-aligned to the panel.
    private func makeHeader(coachingTitle: String) -> UIView {
        let titleLabel = UILabel()
        titleLabel.text = L10n("Ready to join?")
        titleLabel.font = .systemFont(ofSize: 26, weight: .bold)
        titleLabel.textColor = CallTheme.textDark
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.8

        let subtitleLabel = UILabel()
        subtitleLabel.text = coachingTitle
        subtitleLabel.font = .systemFont(ofSize: 15, weight: .medium)
        subtitleLabel.textColor = CallTheme.textMuted
        subtitleLabel.numberOfLines = 2
        subtitleLabel.isHidden = coachingTitle.isEmpty

        let header = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        header.axis = .vertical
        header.spacing = 4
        return header
    }

    /// Camera preview (or the audio-only tile) with the flip button and a live
    /// mic-level pill laid over it.
    private func makePreview(userName: String) -> UIView {
        previewContainer.backgroundColor = CallTheme.slate900
        previewContainer.layer.cornerRadius = 20
        previewContainer.clipsToBounds = true
        previewContainer.translatesAutoresizingMaskIntoConstraints = false

        let placeholderBackground = GradientView()
        placeholderBackground.setColors([CallTheme.slate800, CallTheme.slate900])
        placeholderBackground.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(placeholderBackground)

        previewVideoView.videoScaleMode = .fill
        previewVideoView.isHidden = true
        previewVideoView.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(previewVideoView)

        // Placeholder: the user's initials (or a mic for audio-only) and a status line
        let avatarSize: CGFloat = 76
        let avatar = UIImageView()
        avatar.clipsToBounds = true
        avatar.layer.cornerRadius = avatarSize / 2
        avatar.layer.borderWidth = 2
        avatar.layer.borderColor = CallTheme.whiteAlpha(0.3).cgColor
        if isAudioModeOnly {
            let micConfig = UIImage.SymbolConfiguration(pointSize: 30, weight: .semibold)
            avatar.image = UIImage(systemName: "mic.fill", withConfiguration: micConfig)
            avatar.contentMode = .center
            avatar.tintColor = .white
            avatar.backgroundColor = theme.primary
        } else {
            avatar.contentMode = .scaleAspectFit
            avatar.image = callInitialsImage(for: userName.isEmpty ? "?" : userName, size: avatarSize)
        }

        placeholderLabel.text = isAudioModeOnly
            ? L10n("Audio-only role play. Your camera stays off.")
            : L10n("Starting camera...")
        placeholderLabel.font = .systemFont(ofSize: 13, weight: .medium)
        placeholderLabel.textColor = CallTheme.whiteAlpha(0.8)
        placeholderLabel.textAlignment = .center
        placeholderLabel.numberOfLines = 2

        placeholderStack.axis = .vertical
        placeholderStack.alignment = .center
        placeholderStack.spacing = 12
        placeholderStack.addArrangedSubview(avatar)
        placeholderStack.addArrangedSubview(placeholderLabel)
        placeholderStack.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(placeholderStack)

        flipButton.setImage(UIImage(systemName: "arrow.triangle.2.circlepath.camera",
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)), for: .normal)
        flipButton.tintColor = .white
        flipButton.backgroundColor = CallTheme.glass(0.55)
        flipButton.layer.cornerRadius = 20
        flipButton.layer.borderWidth = 1
        flipButton.layer.borderColor = CallTheme.whiteAlpha(0.18).cgColor
        flipButton.accessibilityLabel = L10n("Flip camera")
        flipButton.isHidden = true
        flipButton.translatesAutoresizingMaskIntoConstraints = false
        flipButton.addTarget(self, action: #selector(flipTapped), for: .touchUpInside)
        previewContainer.addSubview(flipButton)

        // Mic pill: mic icon + five live level bars
        let micPill = UIView()
        micPill.backgroundColor = CallTheme.glass(0.62)
        micPill.layer.cornerRadius = 18
        micPill.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(micPill)

        let micIcon = UIImageView(image: UIImage(systemName: "mic.fill",
                                                 withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        micIcon.tintColor = .white
        micIcon.translatesAutoresizingMaskIntoConstraints = false
        micPill.addSubview(micIcon)

        let bars = UIStackView()
        bars.axis = .horizontal
        bars.alignment = .center
        bars.spacing = 3
        bars.translatesAutoresizingMaskIntoConstraints = false
        micPill.addSubview(bars)
        for _ in micBarMax {
            let bar = UIView()
            bar.backgroundColor = CallTheme.whiteAlpha(0.45)
            bar.layer.cornerRadius = 2
            bar.translatesAutoresizingMaskIntoConstraints = false
            let height = bar.heightAnchor.constraint(equalToConstant: micBarMin)
            micBars.append(bar)
            micBarHeights.append(height)
            NSLayoutConstraint.activate([bar.widthAnchor.constraint(equalToConstant: 4), height])
            bars.addArrangedSubview(bar)
        }

        let youLabel = UILabel()
        youLabel.text = "  \(L10n("You"))  "
        youLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        youLabel.textColor = .white
        youLabel.backgroundColor = CallTheme.glass(0.62)
        youLabel.layer.cornerRadius = 13
        youLabel.clipsToBounds = true
        youLabel.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.addSubview(youLabel)

        NSLayoutConstraint.activate([
            previewContainer.heightAnchor.constraint(equalTo: previewContainer.widthAnchor, multiplier: 0.75),

            placeholderBackground.topAnchor.constraint(equalTo: previewContainer.topAnchor),
            placeholderBackground.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor),
            placeholderBackground.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor),
            placeholderBackground.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor),

            previewVideoView.topAnchor.constraint(equalTo: previewContainer.topAnchor),
            previewVideoView.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor),
            previewVideoView.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor),
            previewVideoView.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor),

            avatar.widthAnchor.constraint(equalToConstant: avatarSize),
            avatar.heightAnchor.constraint(equalToConstant: avatarSize),
            placeholderStack.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            placeholderStack.centerYAnchor.constraint(equalTo: previewContainer.centerYAnchor, constant: -8),
            placeholderStack.leadingAnchor.constraint(greaterThanOrEqualTo: previewContainer.leadingAnchor, constant: 24),
            placeholderStack.trailingAnchor.constraint(lessThanOrEqualTo: previewContainer.trailingAnchor, constant: -24),

            flipButton.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 12),
            flipButton.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -12),
            flipButton.widthAnchor.constraint(equalToConstant: 40),
            flipButton.heightAnchor.constraint(equalToConstant: 40),

            micPill.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor, constant: 12),
            micPill.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -12),
            micPill.heightAnchor.constraint(equalToConstant: 36),
            micIcon.leadingAnchor.constraint(equalTo: micPill.leadingAnchor, constant: 13),
            micIcon.centerYAnchor.constraint(equalTo: micPill.centerYAnchor),
            bars.leadingAnchor.constraint(equalTo: micIcon.trailingAnchor, constant: 9),
            bars.centerYAnchor.constraint(equalTo: micPill.centerYAnchor),
            bars.heightAnchor.constraint(equalToConstant: 20),
            bars.trailingAnchor.constraint(equalTo: micPill.trailingAnchor, constant: -14),

            youLabel.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -12),
            youLabel.centerYAnchor.constraint(equalTo: micPill.centerYAnchor),
            youLabel.heightAnchor.constraint(equalToConstant: 26),
        ])
        return previewContainer
    }

    /// One white card: who you are meeting, then the device checklist.
    private func makeDetailsCard(coachName: String, coachImage: UIImage?, coachImageURL: String?) -> UIView {
        // --- Who you are meeting ---
        let photoSize: CGFloat = 52
        let displayName = coachName.isEmpty ? "AI" : coachName
        coachPhotoView.image = coachImage ?? callInitialsImage(for: displayName, size: photoSize)
        coachPhotoView.contentMode = .scaleAspectFill
        coachPhotoView.layer.cornerRadius = photoSize / 2
        coachPhotoView.clipsToBounds = true
        coachPhotoView.translatesAutoresizingMaskIntoConstraints = false
        if coachImage == nil {
            CallImageLoader.shared.load(coachImageURL) { [weak self] image in
                guard let self = self, let image = image else { return }
                self.coachPhotoView.image = image
            }
        }

        let captionLabel = makeCaption(L10n("You're meeting"))

        let nameLabel = UILabel()
        nameLabel.text = displayName
        nameLabel.font = .systemFont(ofSize: 17, weight: .bold)
        nameLabel.textColor = CallTheme.textDark
        nameLabel.numberOfLines = 2

        let subtitleLabel = UILabel()
        subtitleLabel.text = CallStyle.branding.callBarSubtitle
        subtitleLabel.font = .systemFont(ofSize: 13, weight: .regular)
        subtitleLabel.textColor = CallTheme.textMuted
        subtitleLabel.numberOfLines = 2
        subtitleLabel.isHidden = CallStyle.branding.callBarSubtitle == nil

        let personaText = UIStackView(arrangedSubviews: [captionLabel, nameLabel, subtitleLabel])
        personaText.axis = .vertical
        personaText.spacing = 2
        personaText.setCustomSpacing(4, after: captionLabel)

        let personaRow = UIStackView(arrangedSubviews: [coachPhotoView, personaText])
        personaRow.axis = .horizontal
        personaRow.alignment = .center
        personaRow.spacing = 14
        NSLayoutConstraint.activate([
            coachPhotoView.widthAnchor.constraint(equalToConstant: photoSize),
            coachPhotoView.heightAnchor.constraint(equalToConstant: photoSize),
        ])

        // --- Device checks ---
        var rows: [UIView] = []
        if !isAudioModeOnly {
            cameraRow.setState(.pending, detail: L10n("Starting camera..."))
            rows.append(cameraRow)
        }
        micRow.setState(.pending, detail: L10n("Checking..."))
        rows.append(micRow)
        audioRow.setState(.ok, detail: L10n("Where you hear the AI"))
        rows.append(audioRow)

        let checks = UIStackView()
        checks.axis = .vertical
        checks.spacing = 0
        for (index, row) in rows.enumerated() {
            if index > 0 { checks.addArrangedSubview(makeDivider(inset: 48)) }
            checks.addArrangedSubview(row)
        }

        let content = UIStackView(arrangedSubviews: [personaRow, makeDivider(inset: 0), makeCaption(L10n("Device check")), checks])
        content.axis = .vertical
        content.spacing = 14
        content.setCustomSpacing(2, after: content.arrangedSubviews[2])
        content.translatesAutoresizingMaskIntoConstraints = false

        let card = UIView()
        card.backgroundColor = .white
        card.layer.cornerRadius = 20
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.06
        card.layer.shadowRadius = 14
        card.layer.shadowOffset = CGSize(width: 0, height: 4)
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
        ])
        return card
    }

    /// The audio route picker (or the single route's name) for the audio row.
    private func makeRouteAccessory() -> UIView {
        routeControl.addTarget(self, action: #selector(routeChanged), for: .valueChanged)
        routeControl.selectedSegmentTintColor = theme.primary
        routeControl.setTitleTextAttributes([
            .foregroundColor: theme.primaryContrast,
            .font: UIFont.systemFont(ofSize: 13, weight: .semibold),
        ], for: .selected)
        routeControl.setTitleTextAttributes([
            .foregroundColor: CallTheme.textDark,
            .font: UIFont.systemFont(ofSize: 13, weight: .regular),
        ], for: .normal)
        routeControl.isHidden = true

        routeLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        routeLabel.textColor = CallTheme.textDark
        routeLabel.text = L10n("Checking...")

        let stack = UIStackView(arrangedSubviews: [routeControl, routeLabel])
        stack.axis = .horizontal
        stack.alignment = .center
        NSLayoutConstraint.activate([
            routeControl.heightAnchor.constraint(equalToConstant: 32),
            routeControl.widthAnchor.constraint(lessThanOrEqualToConstant: 220),
        ])
        return stack
    }

    /// Join button (spinner while joining) and a footnote that explains why it
    /// is disabled when it is. Placed inline or pinned by `placeJoinBlock`.
    private func buildJoinBlock() {
        joinButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .bold)
        joinButton.setTitleColor(theme.primaryContrast, for: .normal)
        joinButton.setTitleColor(.white, for: .disabled)
        joinButton.layer.cornerRadius = 26
        joinButton.layer.shadowColor = theme.primary.cgColor
        joinButton.layer.shadowRadius = 12
        joinButton.layer.shadowOffset = CGSize(width: 0, height: 6)
        joinButton.translatesAutoresizingMaskIntoConstraints = false
        joinButton.addTarget(self, action: #selector(joinTapped), for: .touchUpInside)
        joinButton.heightAnchor.constraint(equalToConstant: 52).isActive = true

        joinSpinner.color = theme.primaryContrast
        joinSpinner.hidesWhenStopped = true
        joinSpinner.translatesAutoresizingMaskIntoConstraints = false
        joinButton.addSubview(joinSpinner)
        NSLayoutConstraint.activate([
            joinSpinner.centerYAnchor.constraint(equalTo: joinButton.centerYAnchor),
            joinSpinner.trailingAnchor.constraint(equalTo: joinButton.trailingAnchor, constant: -18),
        ])

        footnoteLabel.font = .systemFont(ofSize: 12, weight: .medium)
        footnoteLabel.textAlignment = .center
        footnoteLabel.numberOfLines = 2

        joinBlock.axis = .vertical
        joinBlock.alignment = .fill
        joinBlock.spacing = 10
        joinBlock.addArrangedSubview(joinButton)
        joinBlock.addArrangedSubview(footnoteLabel)
    }

    private func makeCaption(_ text: String) -> UILabel {
        let label = UILabel()
        label.attributedText = NSAttributedString(string: text.uppercased(), attributes: [
            .font: UIFont.systemFont(ofSize: 11, weight: .bold),
            .foregroundColor: theme.primary,
            .kern: 0.8,
        ])
        return label
    }

    private func makeDivider(inset: CGFloat) -> UIView {
        let holder = UIView()
        let line = UIView()
        line.backgroundColor = UIColor(hex: 0xEEF0F3)
        line.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(line)
        NSLayoutConstraint.activate([
            holder.heightAnchor.constraint(equalToConstant: 1),
            line.topAnchor.constraint(equalTo: holder.topAnchor),
            line.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: inset),
            line.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
        ])
        return holder
    }
}

// MARK: - PreCallCheckRow

/// One line of the device checklist: an icon, the device name, a status line,
/// and on the right either a status badge (spinner / check / warning / blocked)
/// or a control (the audio route picker). A blocked row can carry an action
/// button such as "Open Settings".
final class PreCallCheckRow: UIView {

    enum State { case pending, ok, warning, blocked }

    private let iconBackground = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let badgeView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let actionButton = UIButton(type: .system)
    private let textStack = UIStackView()
    private let hasTrailingControl: Bool
    private var action: (() -> Void)?

    init(icon: String, title: String, trailing: UIView? = nil) {
        hasTrailingControl = trailing != nil
        super.init(frame: .zero)
        let theme = CallStyle.theme

        iconBackground.backgroundColor = theme.primary.withAlphaComponent(0.1)
        iconBackground.layer.cornerRadius = 17
        iconBackground.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        iconView.tintColor = theme.primary
        iconView.contentMode = .center
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconBackground.addSubview(iconView)

        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = CallTheme.textDark

        detailLabel.font = .systemFont(ofSize: 13, weight: .regular)
        detailLabel.textColor = CallTheme.textMuted
        detailLabel.numberOfLines = 0

        actionButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        actionButton.setTitleColor(theme.primary, for: .normal)
        actionButton.contentHorizontalAlignment = .leading
        actionButton.isHidden = true
        actionButton.addTarget(self, action: #selector(actionTapped), for: .touchUpInside)

        textStack.axis = .vertical
        textStack.alignment = .fill
        textStack.spacing = 2
        textStack.addArrangedSubview(titleLabel)
        textStack.addArrangedSubview(detailLabel)
        textStack.addArrangedSubview(actionButton)
        textStack.translatesAutoresizingMaskIntoConstraints = false

        // Right side: a control, or the status badge / spinner
        let trailingView: UIView = trailing ?? badgeView
        trailingView.translatesAutoresizingMaskIntoConstraints = false
        badgeView.contentMode = .scaleAspectFit
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false

        addSubview(iconBackground)
        addSubview(textStack)
        addSubview(trailingView)
        if trailing == nil { addSubview(spinner) }

        var constraints: [NSLayoutConstraint] = [
            iconBackground.leadingAnchor.constraint(equalTo: leadingAnchor),
            iconBackground.centerYAnchor.constraint(equalTo: textStack.centerYAnchor),
            iconBackground.widthAnchor.constraint(equalToConstant: 34),
            iconBackground.heightAnchor.constraint(equalToConstant: 34),
            iconView.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),

            textStack.leadingAnchor.constraint(equalTo: iconBackground.trailingAnchor, constant: 14),
            textStack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            textStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingView.leadingAnchor, constant: -12),

            trailingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            trailingView.centerYAnchor.constraint(equalTo: textStack.centerYAnchor),
        ]
        if trailing == nil {
            constraints += [
                badgeView.widthAnchor.constraint(equalToConstant: 22),
                badgeView.heightAnchor.constraint(equalToConstant: 22),
                spinner.centerXAnchor.constraint(equalTo: badgeView.centerXAnchor),
                spinner.centerYAnchor.constraint(equalTo: badgeView.centerYAnchor),
            ]
        }
        NSLayoutConstraint.activate(constraints)
        textStack.setContentCompressionResistancePriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setState(_ state: State, detail: String, spinning: Bool = true,
                  actionTitle: String? = nil, action: (() -> Void)? = nil) {
        detailLabel.text = detail
        self.action = action
        actionButton.setTitle(actionTitle, for: .normal)
        actionButton.isHidden = actionTitle == nil
        guard !hasTrailingControl else { return }

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        spinner.stopAnimating()
        badgeView.isHidden = false
        switch state {
        case .pending:
            if spinning {
                badgeView.isHidden = true
                spinner.startAnimating()
            } else {
                badgeView.image = UIImage(systemName: "ellipsis.circle", withConfiguration: symbolConfig)
                badgeView.tintColor = CallTheme.textMuted.withAlphaComponent(0.6)
            }
            detailLabel.textColor = CallTheme.textMuted
        case .ok:
            badgeView.image = UIImage(systemName: "checkmark.circle.fill", withConfiguration: symbolConfig)
            badgeView.tintColor = CallTheme.speaking
            detailLabel.textColor = CallTheme.textMuted
        case .warning:
            badgeView.image = UIImage(systemName: "exclamationmark.triangle.fill", withConfiguration: symbolConfig)
            badgeView.tintColor = UIColor(hex: 0xD97706)
            detailLabel.textColor = UIColor(hex: 0xB45309)
        case .blocked:
            badgeView.image = UIImage(systemName: "xmark.octagon.fill", withConfiguration: symbolConfig)
            badgeView.tintColor = CallTheme.danger
            detailLabel.textColor = CallTheme.danger
        }
    }

    @objc private func actionTapped() { action?() }
}
