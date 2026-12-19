//
//  DailyCallViewController.swift
//  SmartwinnrCapacitorDaily
//
//  Created by SmartWinnr on 02/07/24.
//

import Foundation
import UIKit
import Daily
import ReplayKit
import AVFoundation
import AVKit

class DailyCallViewController: UIViewController {

    // MARK: - UI Components

    // Themed backdrop (org gradient / recoloured background photo + logo pattern)
    lazy var stageView = RoleplayStageView()
    lazy var newContentContainerView = UIView()

    // Call bar: AI avatar, name, persona line, language chip, timer, progress
    lazy var callBarView = UIView()
    lazy var callBarAvatarImageView = UIImageView()
    lazy var callBarNameLabel = UILabel()
    lazy var callBarSubtitleLabel = UILabel()
    lazy var callBarLanguageChip = UILabel()
    lazy var timerPillView = UIView()
    lazy var timerIconView = UIImageView()
    lazy var newTimerLabel = UILabel()
    lazy var timerProgressTrack = UIView()
    lazy var timerProgressFill = UIView()
    var timerProgressWidthConstraint: NSLayoutConstraint?

    // Bottom dock holding the controls row, over a fade into the theme
    lazy var dockView = UIView()
    lazy var dockFadeView = GradientView()
    lazy var newMainStackView = UIStackView()
    lazy var newLocalVideoContainer = UIView()
    lazy var newRemoteVideoContainer = UIView()
    lazy var newLocalVideoView = VideoView()
    lazy var newRemoteVideoView = VideoView()

    // Secondary VideoView instances rendered INSIDE the native
    // AVPictureInPictureVideoCallViewController's content view when the
    // doc-share flow is active. They share the same tracks as the primary
    // views so the PiP window shows live AI + user video.
    var pipRemoteVideoView: VideoView?
    var pipLocalVideoView: VideoView?
    // Status overlays rendered above the PiP video tiles so the viewer can
    // see the AI's thinking/listening/speaking state + the user's speaking
    // state + both names while in PiP.
    var pipAiNameLabel: UILabel?
    var pipAiStateContainer: UIView?
    var pipAiStateIcon: UIView?
    var pipAiStateLabel: UILabel?
    var pipUserNameLabel: UILabel?
    var pipUserSpeakingDot: UIView?

    enum PipAiState { case listening, thinking, speaking }
    var currentPipAiState: PipAiState = .listening
    lazy var newLocalParticipantLabel = UILabel()
    lazy var newRemoteParticipantLabel = UILabel()
    // Name pills over the bottom of each tile (the labels sit inside them)
    lazy var localNamePill = UIView()
    lazy var remoteNamePill = UIView()
    // Speaking / thinking ring drawn above each tile's picture
    lazy var localTileRingView = UIView()
    lazy var remoteTileRingView = UIView()
    lazy var newCameraButton = UIButton()
    lazy var newMicButton = UIButton()
    lazy var newEndRolePlayButton = UIButton()
    lazy var newScreenShareButton = UIButton()

    // Tile wrappers (video + indicator row as one unit, matching web <video-tile>)
    lazy var localTileWrapper = UIView()
    lazy var remoteTileWrapper = UIView()

    // Tile indicator rows (below each video, matching web .tile-indicator-row)
    lazy var localIndicatorRow = UIView()
    lazy var remoteIndicatorRow = UIView()

    // Controls row (End Role Play + Screen Share + Settings, matching web .controls)
    lazy var controlsRow = UIStackView()
    lazy var newSettingsButton = UIButton()

    // Tiles are always 16:9; the stack's width cap changes with orientation
    var tileStackMaxWidthConstraint: NSLayoutConstraint?

    // Audio-only mode avatar placeholders (shown instead of video)
    lazy var localAvatarView = UIView()
    lazy var remoteAvatarView = UIView()

    // MARK: - Device Detection

    var isIPad: Bool {
        return UIDevice.current.userInterfaceIdiom == .pad
    }

    // MARK: - Speaking and Animation State

    var participantStates: [ParticipantID: DailyParticipant] = [:]

    // MARK: - Turn-based Conversation Tracking

    var currentTurn: Int = 0
    var isUserTurn: Bool = true
    var conversationTurns: [TurnRecord] = []
    var aiFirst: Bool = false

    // MARK: - Server Event Properties

    weak var serverEventDelegate: ServerEventDelegate?
    var eventQueue: DispatchQueue = DispatchQueue(label: "ServerEventQueue", qos: .userInitiated)
    var isEventHandlingActive: Bool = true

    // MARK: - UI State

    var isUIInitialized = false

    // MARK: - Call Client and State

    let callClient: CallClient = .init()
    var allParticipantJoined: Bool = false
    var videoViews: [ParticipantID: VideoView] = [:]

    let token: MeetingToken
    private let roomURLString: String
    let userName: String
    let coachingTitle: String
    let coachName: String
    let isTestMode: Bool
    let enableScreenShare: Bool
    let isAudioModeOnly: Bool
    let maxTime: TimeInterval
    var currentTime: TimeInterval = 1
    var timer: Timer?
    var userProfileImageURL: String?
    var userProfileImage: UIImage?
    var coachProfileImageURL: String?
    var coachProfileImage: UIImage?

    // MARK: - Document Share (PDF) — opt-in via `isDocumentShareEnabled`

    var isDocumentShareEnabled: Bool = false
    var documentUrlString: String?
    var documentTitle: String?
    var documentShareActivated: Bool = false
    var documentSharePromptShown: Bool = false
    // Watchdog that re-prompts if the user opens Apple's broadcast picker but the
    // broadcast never actually starts (e.g. they cancel it). ReplayKit gives no
    // "cancelled" callback, so we detect it by timeout. Cancelled on real start.
    var screenShareWatchdog: DispatchWorkItem?
    // How many times we've re-asked after a decline/cancel, so we stop nudging
    // instead of trapping the user in an endless prompt loop.
    var screenSharePromptRetryCount: Int = 0

    // All sharable resources (from `sharable_resources`) and which one is
    // currently being rendered. Index 0 is used by default.
    struct SharableResourceItem {
        let id: String
        let url: String
        let displayName: String?
        // 'pdf' (default), 'video' or 'html'. A video resource is rendered natively
        // via DocumentShareVideoView (AVPlayer on hlsResourceUrl); an html resource
        // (uploaded HTML package's index.html) via DocumentShareHtmlView (WKWebView).
        let resourceType: String?
        let hlsResourceUrl: String?
        let posterUrl: String?
        let videoId: String?

        var isVideo: Bool { return resourceType == "video" }
        var isHtml: Bool { return resourceType == "html" }
    }
    var sharableResourceItems: [SharableResourceItem] = []
    var currentResourceIndex: Int = 0

    // Document share UI (lazily created only when the mode is activated)
    var pdfContainerView: UIView?
    var pdfDocumentView: DocumentSharePdfView?
    // The currently-mounted content view (a DocumentSharePdfView, a
    // DocumentShareVideoView or a DocumentShareHtmlView) filling pdfContainerView. Tracked generically so
    // mounting/unmounting on resource switch is uniform across types.
    var documentContentView: UIView?
    var videoDocumentView: DocumentShareVideoView?
    var htmlDocumentView: DocumentShareHtmlView?
    // Stored so a resource switch can rebind (PDF) or clear (video) the sidebar.
    var thumbnailListView: DocumentShareThumbnailList?
    // Stored so the layout can be torn down / recolored on type switch.
    var docShareBackdropView: UIView?
    var floatingTilesOverlayView: UIView?
    var combinedPipContainerView: UIView?
    var resourceSelectorButton: UIButton?
    // The top-left control bar (stack view) holding the thumbnail toggle and the
    // resource selector. Stored so a content mount can raise it above the freshly
    // added PDF/video view — its buttons are stack children, so bringing the
    // buttons themselves to front on the container is a no-op.
    var documentTopBarView: UIView?
    var thumbnailToggleButton: UIButton?
    var thumbnailStripView: UIView?
    var thumbnailDrawerLeadingConstraint: NSLayoutConstraint?
    var pdfContentLeadingConstraint: NSLayoutConstraint?
    var isThumbnailStripVisible: Bool = false
    let thumbnailDrawerWidth: CGFloat = 130
    var pageIndicatorLabel: UILabel?
    var pageIndicatorHideTimer: Timer?

    // Constraints that get swapped when entering document-share mode.
    // `standardTileConstraints` are the default two-tile layout captured at
    // build time; `documentShareTileConstraints` are the PiP-floating ones.
    var standardTileConstraints: [NSLayoutConstraint] = []
    var documentShareTileConstraints: [NSLayoutConstraint] = []

    // Document share event callbacks (bridged to `notifyListeners` by the plugin)
    var onPdfPageChanged: ((Int, Int) -> Void)?
    var onPdfTrackingUpdate: (([String: Any]) -> Void)?
    var onPdfLoadError: ((String) -> Void)?
    var onPagePresentationTracking: (([[String: Any]]) -> Void)?
    // Video sharable-resource callbacks (bridged to `notifyListeners`).
    var onVideoStateChanged: (([String: Any]) -> Void)?
    var onVideoLoadError: ((String) -> Void)?
    // HTML sharable-resource callback (bridged to `notifyListeners`).
    var onHtmlLoadError: ((String) -> Void)?

    // Page-presentation tracking (documentId / pageNumber / startTime /
    // endTime / timeSpentMs per entry). The app expects the full cumulative
    // list on every emit.
    var pagePresentationEntries: [[String: Any]] = []
    var activePagePresentationEntry: [String: Any]?

    // MARK: - Overlay

    var overlayView: UIView?
    /// Set once the call UI has been asked to appear; the reveal then waits for
    /// the AI's first video track (see `revealCallUIIfReady`). Never reset.
    var callUIRevealRequested = false
    /// Set once the reveal animation has started, so it runs exactly once.
    var callUIRevealStarted = false
    /// True once the AI participant's video track has been attached.
    var remoteVideoReady = false
    var overlayGradientLayer: CAGradientLayer?

    // MARK: - Network Toast

    var networkToastView: UIView?
    var networkToastDismissTimer: Timer?
    var lastNetworkQuality: String = "good"

    // MARK: - Audio / Video Device Selection

    // Audio route chosen on the pre-call screen (nil = let Daily/system pick the
    // default). Re-applied after PiP/rendering-monitor reconfigure the shared
    // AVAudioSession, so the SDK re-syncs its mic capture to the live session
    // instead of silently losing the input.
    var selectedAudioDevice: AudioDeviceType?
    // Camera the call should publish (front by default).
    var selectedCameraFacingMode: MediaTrackFacingMode = .user
    // When true, show the native pre-call screen (device selection + mic check)
    // before joining. Set by the plugin from the `show_precall` join option.
    var showPreCall: Bool = false

    // Pre-call UI references (created only when `showPreCall` is true).
    var preCallView: PreCallView?
    var preCallActive: Bool = false
    // Re-runs the pre-call permission checks when the user comes back from Settings.
    var preCallAppActiveObserver: NSObjectProtocol?
    // Drives the pre-call mic level meter. Daily's localAudioLevel observer only
    // emits once the call is connected, so before join() we tap the microphone
    // directly via AVAudioEngine. Torn down before join so the Daily SDK can
    // cleanly take over the audio unit.
    var preCallAudioEngine: AVAudioEngine?


    // MARK: - Callbacks

    var onCallStateChange: ((CallState) -> Void)?
    var onNetworkQualityChange: ((String) -> Void)?
    var onParticipantJoined: ((String) -> Void)?
    var onDismiss: (() -> Void)?
    var onJoined: (() -> Void)?
    var onLeft: (() -> Void)?
    var onRecordingStarted: ((String, TimeInterval) -> Void)?
    var onRecordingStopped: ((String, TimeInterval) -> Void)?
    var onRecordingError: ((String) -> Void)?
    var onParticipantCountChanged: ((Int) -> Void)?

    // MARK: - Recording State

    var recordingStartTime: TimeInterval?
    var currentRecordingId: String?
    var recordingStarted: Bool = false
    var disconnectionAlert: UIAlertController?

    /// Set once the user (or JS) has requested to end the session. Guards the
    /// teardown so it runs exactly once and tells the PiP delegate to stop
    /// auto-re-arming the floating window during dismissal.
    var isEnding: Bool = false
    /// Ensures `leave()` only performs the dismiss/`left()` side-effects once,
    /// even though several callbacks (recording stop, call leave, watchdog) can
    /// all reach it.
    var hasLeft: Bool = false

    // MARK: - Screen Share

    var systemBroadcastPickerView: UIView?
    var isScreenSharingActive: Bool = false
    /// Bundle id of the app's ReplayKit broadcast upload extension.
    var broadcastExtensionId: String = "com.quizprompt.app.ScreenBroadcast"

    // MARK: - Picture-in-Picture Properties

    var pipControllerStorage: Any?
    var pipVideoCallViewControllerStorage: Any?
    var pipPossibleObservation: NSKeyValueObservation?
    var videoRenderingMonitorTimer: Timer?
    var pipStartRetryCount: Int = 0
    let pipMaxRetries: Int = 10

    // MARK: - Appearance

    let appTextColor = UIColor(red: 9.0/255.0, green: 30.0/255.0, blue: 66.0/255.0, alpha: 1.0)

    // MARK: - Initialization

    init(urlString: String, token: String, userName: String, coachingTitle: String, maxTime: Int, coachName: String, testMode: Bool, enableScreenShare: Bool, audioModeOnly: Bool = false, userProfileImageURL: String? = nil, coachProfileImageURL: String? = nil) {
        self.roomURLString = urlString
        self.token = MeetingToken(stringValue: token)
        self.userName = userName
        self.coachingTitle = coachingTitle
        self.maxTime = TimeInterval(maxTime)
        self.coachName = coachName
        self.isTestMode = testMode
        self.enableScreenShare = enableScreenShare
        self.isAudioModeOnly = audioModeOnly
        self.userProfileImageURL = userProfileImageURL
        self.coachProfileImageURL = coachProfileImageURL
        super.init(nibName: nil, bundle: nil)
        // Presented over full screen, so claim the status bar style explicitly
        // (light over the stage, dark over the light pre-call page).
        self.modalPresentationCapturesStatusBarAppearance = true

        print("=== DailyCallViewController Init ===")
        print("  roomURL: \(urlString)")
        print("  token: \(token.prefix(20))...")
        print("  userName: \(userName)")
        print("  coachName: \(coachName)")
        print("  coachingTitle: \(coachingTitle)")
        print("  maxTime: \(maxTime)s")
        print("  testMode: \(testMode)")
        print("  enableScreenShare: \(enableScreenShare)")
        print("  audioModeOnly: \(audioModeOnly)")
        print("  userProfileImageURL: \(userProfileImageURL ?? "nil")")
        print("  coachProfileImageURL: \(coachProfileImageURL ?? "nil")")
        print("====================================")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)

        DispatchQueue.main.async { [weak timer] in
            timer?.invalidate()
        }

        networkToastDismissTimer?.invalidate()
        networkToastDismissTimer = nil

        videoRenderingMonitorTimer?.invalidate()
        videoRenderingMonitorTimer = nil

        pipPossibleObservation?.invalidate()
        pipPossibleObservation = nil

        if #available(iOS 15.0, *) {
            if let controller = pipControllerStorage as? AVPictureInPictureController,
               controller.isPictureInPictureActive {
                controller.stopPictureInPicture()
            }
        }

        pipControllerStorage = nil
        pipVideoCallViewControllerStorage = nil

        participantStates.removeAll()
        videoViews.removeAll()
    }

    // MARK: - View Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = CallStyle.theme.primaryShade
        self.modalPresentationStyle = .fullScreen
        self.isModalInPresentation = true
        self.callClient.delegate = self

        initializeUI()

        // Hide the call UI until both participants join
        newContentContainerView.alpha = 0
        dockFadeView.alpha = 0

        // When the pre-call screen is enabled, show it first (device selection +
        // mic check). It calls `proceedToJoin()` once the user taps "Join".
        // Otherwise join immediately (legacy behavior).
        if showPreCall {
            presentPreCallOverlay()
            return
        }

        proceedToJoin()
    }

    /// Performs the actual join: schedules PiP, shows the waiting overlay, and
    /// connects the call client. Extracted from `viewDidLoad` so the pre-call
    /// screen can defer it until the user has picked devices and confirmed.
    func proceedToJoin() {
        if #available(iOS 15.0, *) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.setupPictureInPicture()
            }
        }

        setupWaitingOverlay()

        guard let roomURL = URL(string: roomURLString) else { return }

        // In audio-only mode, disable camera BEFORE joining so no video is ever published
        if isAudioModeOnly {
            self.callClient.updateInputs(
                .set(camera: .set(isEnabled: .set(false))),
                completion: nil
            )
        }

        self.callClient.join(url: roomURL, token: token, settings: ClientSettingsUpdate()) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(_):
                self.callClient.set(username: self.userName) { [weak self] result in
                    guard let self = self else { return }
                    switch result {
                    case .success(_):
                        if self.isAudioModeOnly {
                            // Ensure camera stays disabled after join
                            self.callClient.updateInputs(
                                .set(camera: .set(isEnabled: .set(false))),
                                completion: nil
                            )
                        } else {
                            self.callClient.updateInputs(.set(
                                camera: .set(settings: .set(facingMode: .set(self.selectedCameraFacingMode)))
                            ), completion: nil)
                        }

                        // Deterministically enable the microphone input and apply
                        // the chosen audio route. Do NOT rely on the SDK default —
                        // this is the core fix for "mic audio not reaching Daily".
                        self.enableMicrophoneInput(reason: "join")

                        if self.isTestMode {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                                guard let self = self else { return }
                                self.allParticipantJoined = true
                                self.callClient.startRecording() { [weak self] result in
                                    guard let self = self else { return }
                                    switch result {
                                    case .success(_):
                                        DispatchQueue.main.async { [weak self] in
                                            self?.removeOverlayView()
                                        }
                                    case .failure(let error):
                                        print("Failed startRecording: \(error.localizedDescription)")
                                        // Still remove overlay so session can proceed
                                        DispatchQueue.main.async { [weak self] in
                                            self?.removeOverlayView()
                                        }
                                    }
                                }
                            }
                        }
                    case .failure(let error):
                        print("Failed to set username: \(error.localizedDescription)")
                    }
                }
            case .failure(let error):
                print("Failed to join call: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Waiting Overlay

    func setupWaitingOverlay() {
        // Connecting screen, as the web roleplay-connecting sheet: the AI's photo
        // and calling rings, name, persona line, an "AI Role Play" tag, a sweeping
        // progress bar and rotating status text.
        //
        // The overlay is fully opaque (it draws its own themed stage). Several
        // things make the call UI underneath visible before the AI is ready —
        // PiP setup has to keep its source view on screen — so the overlay alone
        // decides what the user sees until `revealCallUIIfReady` removes it.
        guard overlayView == nil, !callUIRevealStarted else { return }

        let overlay = UIView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.backgroundColor = CallStyle.theme.primaryShade
        overlay.accessibilityIdentifier = "waiting_overlay"
        self.view.addSubview(overlay)
        overlayView = overlay
        overlayGradientLayer = nil

        let overlayStage = RoleplayStageView()
        overlayStage.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(overlayStage)
        NSLayoutConstraint.activate([
            overlayStage.topAnchor.constraint(equalTo: overlay.topAnchor),
            overlayStage.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            overlayStage.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            overlayStage.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
        ])

        // Soft centre glow (web .rc-bg__glow) and a slightly deeper wash
        let wash = GradientView()
        wash.setColors([UIColor.black.withAlphaComponent(0.06), UIColor.black.withAlphaComponent(0.22)])
        wash.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(wash)

        let glow = CAGradientLayer()
        glow.type = .radial
        glow.colors = [UIColor.white.withAlphaComponent(0.16).cgColor, UIColor.white.withAlphaComponent(0).cgColor]
        glow.locations = [0, 0.6]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        let glowSize = min(view.bounds.width, view.bounds.height) * 1.2
        glow.frame = CGRect(x: view.bounds.midX - glowSize / 2, y: view.bounds.midY - glowSize * 0.58,
                            width: glowSize, height: glowSize)
        overlay.layer.addSublayer(glow)
        overlayGradientLayer = nil

        let contentStack = UIStackView()
        contentStack.axis = .vertical
        contentStack.spacing = 0
        contentStack.alignment = .center
        contentStack.accessibilityIdentifier = "waiting_overlay_content"
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(contentStack)

        // The AI persona being called: photo in a white frame with two expanding rings
        let compact = !isIPad
        let callerSize: CGFloat = compact ? 112 : 132
        let caller = UIView()
        caller.translatesAutoresizingMaskIntoConstraints = false

        var rings: [UIView] = []
        for _ in 0..<2 {
            let ring = UIView()
            ring.layer.cornerRadius = callerSize / 2
            ring.layer.borderWidth = 2
            ring.layer.borderColor = CallTheme.whiteAlpha(0.55).cgColor
            ring.translatesAutoresizingMaskIntoConstraints = false
            caller.addSubview(ring)
            rings.append(ring)
            NSLayoutConstraint.activate([
                ring.topAnchor.constraint(equalTo: caller.topAnchor),
                ring.leadingAnchor.constraint(equalTo: caller.leadingAnchor),
                ring.trailingAnchor.constraint(equalTo: caller.trailingAnchor),
                ring.bottomAnchor.constraint(equalTo: caller.bottomAnchor),
            ])
        }

        let photoFrame = UIView()
        photoFrame.backgroundColor = CallTheme.whiteAlpha(0.9)
        photoFrame.layer.cornerRadius = callerSize / 2
        photoFrame.layer.shadowColor = UIColor.black.cgColor
        photoFrame.layer.shadowOffset = CGSize(width: 0, height: 16)
        photoFrame.layer.shadowRadius = 22
        photoFrame.layer.shadowOpacity = 0.45
        photoFrame.translatesAutoresizingMaskIntoConstraints = false
        caller.addSubview(photoFrame)

        let photo = UIImageView(image: callInitialsImage(for: coachName.isEmpty ? "AI" : coachName, size: callerSize))
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.layer.cornerRadius = (callerSize - 8) / 2
        photo.translatesAutoresizingMaskIntoConstraints = false
        photoFrame.addSubview(photo)
        CallImageLoader.shared.load(coachProfileImageURL) { [weak photo] image in
            if let image = image { photo?.image = image }
        }

        NSLayoutConstraint.activate([
            caller.widthAnchor.constraint(equalToConstant: callerSize),
            caller.heightAnchor.constraint(equalToConstant: callerSize),
            photoFrame.topAnchor.constraint(equalTo: caller.topAnchor),
            photoFrame.leadingAnchor.constraint(equalTo: caller.leadingAnchor),
            photoFrame.trailingAnchor.constraint(equalTo: caller.trailingAnchor),
            photoFrame.bottomAnchor.constraint(equalTo: caller.bottomAnchor),
            photo.topAnchor.constraint(equalTo: photoFrame.topAnchor, constant: 4),
            photo.leadingAnchor.constraint(equalTo: photoFrame.leadingAnchor, constant: 4),
            photo.trailingAnchor.constraint(equalTo: photoFrame.trailingAnchor, constant: -4),
            photo.bottomAnchor.constraint(equalTo: photoFrame.bottomAnchor, constant: -4),
        ])
        contentStack.addArrangedSubview(caller)
        contentStack.setCustomSpacing(compact ? 22 : 26, after: caller)

        let nameLabel = UILabel()
        nameLabel.text = coachName
        nameLabel.font = UIFont.systemFont(ofSize: compact ? 22 : 26, weight: .heavy)
        nameLabel.textColor = .white
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 2
        nameLabel.isHidden = coachName.isEmpty
        contentStack.addArrangedSubview(nameLabel)
        contentStack.setCustomSpacing(6, after: nameLabel)

        let aboutLabel = UILabel()
        aboutLabel.text = CallStyle.branding.aiSubtitle
        aboutLabel.font = UIFont.systemFont(ofSize: 14, weight: .regular)
        aboutLabel.textColor = CallTheme.whiteAlpha(0.85)
        aboutLabel.textAlignment = .center
        aboutLabel.numberOfLines = 3
        aboutLabel.isHidden = CallStyle.branding.aiSubtitle == nil
        contentStack.addArrangedSubview(aboutLabel)
        contentStack.setCustomSpacing(10, after: aboutLabel)

        let tagLabel = UILabel()
        tagLabel.text = "   \(L10n("AI Role Play"))   "
        tagLabel.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        tagLabel.textColor = .white
        tagLabel.backgroundColor = CallTheme.whiteAlpha(0.14)
        tagLabel.layer.cornerRadius = 12
        tagLabel.layer.borderWidth = 1
        tagLabel.layer.borderColor = CallTheme.whiteAlpha(0.24).cgColor
        tagLabel.clipsToBounds = true
        tagLabel.translatesAutoresizingMaskIntoConstraints = false
        tagLabel.heightAnchor.constraint(equalToConstant: 24).isActive = true
        contentStack.addArrangedSubview(tagLabel)
        contentStack.setCustomSpacing(8, after: tagLabel)

        let titleLabel = UILabel()
        titleLabel.text = coachingTitle
        titleLabel.font = UIFont.systemFont(ofSize: 14, weight: .regular)
        titleLabel.textColor = CallTheme.whiteAlpha(0.82)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        contentStack.addArrangedSubview(titleLabel)
        contentStack.setCustomSpacing(30, after: titleLabel)

        // Indeterminate progress: a light segment sweeping across a thin track
        let progressWidth: CGFloat = min(260, view.bounds.width * 0.7)
        let progressTrack = UIView()
        progressTrack.backgroundColor = CallTheme.whiteAlpha(0.18)
        progressTrack.layer.cornerRadius = 2
        progressTrack.clipsToBounds = true
        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        let sweep = CALayer()
        sweep.backgroundColor = UIColor.white.cgColor
        sweep.cornerRadius = 2
        sweep.frame = CGRect(x: -progressWidth * 0.38, y: 0, width: progressWidth * 0.38, height: 4)
        progressTrack.layer.addSublayer(sweep)
        NSLayoutConstraint.activate([
            progressTrack.widthAnchor.constraint(equalToConstant: progressWidth),
            progressTrack.heightAnchor.constraint(equalToConstant: 4),
        ])
        contentStack.addArrangedSubview(progressTrack)
        contentStack.setCustomSpacing(14, after: progressTrack)

        // Rotating status line, as the web sheet
        let statusLabel = UILabel()
        statusLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        statusLabel.textColor = CallTheme.whiteAlpha(0.9)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2
        contentStack.addArrangedSubview(statusLabel)

        let statusKeys = [
            "Starting AI...",
            "Preparing Scenario...",
            "Configuring AI Model...",
            "Configuring AI Avatar...",
            "Loading simulation data...",
            "Processing data...",
            "Finalizing presentation layer...",
            "Almost there...",
        ]
        var statusIndex = 0
        statusLabel.text = L10n(statusKeys[0])
        Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak statusLabel, weak self] timer in
            guard let statusLabel = statusLabel, self?.overlayView != nil else { timer.invalidate(); return }
            // Stays on the last message once reached
            guard statusIndex < statusKeys.count - 1 else { return }
            statusIndex += 1
            UIView.transition(with: statusLabel, duration: 0.4, options: .transitionCrossDissolve) {
                statusLabel.text = L10n(statusKeys[statusIndex])
            }
        }

        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            wash.topAnchor.constraint(equalTo: overlay.topAnchor),
            wash.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            wash.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            wash.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),

            contentStack.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            contentStack.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: overlay.leadingAnchor, constant: 24),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -24),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
        ])

        if isTestMode {
            let tapGesture = UITapGestureRecognizer(target: self, action: #selector(copyTextToClipboard))
            overlay.addGestureRecognizer(tapGesture)
        }

        // Entrance animation; CA animations are added in the completion so they
        // aren't stripped while contentStack.alpha == 0
        contentStack.alpha = 0
        contentStack.transform = CGAffineTransform(translationX: 0, y: 30)
        UIView.animate(withDuration: 0.6, delay: 0.1, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.3, animations: {
            contentStack.alpha = 1
            contentStack.transform = .identity
        }) { _ in
            // rc-ring: scale 1 → 1.75 while fading out, the second ring 1.2s later
            for (index, ring) in rings.enumerated() {
                let scale = CABasicAnimation(keyPath: "transform.scale")
                scale.fromValue = 1
                scale.toValue = 1.75
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0.9
                fade.toValue = 0
                let group = CAAnimationGroup()
                group.animations = [scale, fade]
                group.duration = 2.4
                group.repeatCount = .infinity
                group.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.6, 0.35, 1)
                group.beginTime = CACurrentMediaTime() + Double(index) * 1.2
                group.fillMode = .backwards
                ring.layer.add(group, forKey: "calling_ring")
            }

            // rc-sweep: the segment slides from off-left to off-right
            let slide = CABasicAnimation(keyPath: "position.x")
            slide.fromValue = -progressWidth * 0.19
            slide.toValue = progressWidth + progressWidth * 0.19
            slide.duration = 1.6
            slide.repeatCount = .infinity
            slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            sweep.add(slide, forKey: "sweep")
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        overlayGradientLayer?.frame = view.bounds

        // Keep the speaking/thinking ring's inner white line on the tile's edge
        for ring in [localTileRingView, remoteTileRingView] {
            if let inner = ring.layer.sublayers?.first(where: { $0.name == "ring_inner" }) as? CAShapeLayer {
                inner.path = UIBezierPath(roundedRect: ring.bounds.insetBy(dx: 4, dy: 4),
                                          cornerRadius: max(0, ring.layer.cornerRadius - 4)).cgPath
            }
        }

        // Keep avatar images circular after Auto Layout resizes them (tag 9001)
        if isAudioModeOnly {
            for avatarView in [localAvatarView, remoteAvatarView] {
                if let imageView = avatarView.viewWithTag(9001) {
                    imageView.layer.cornerRadius = imageView.bounds.height / 2
                }
            }
        }
    }

    /// Asks for the call UI to appear (participant joined / recording started /
    /// test mode). Safe to call any number of times from any callback: the
    /// reveal happens once, when the AI's video is ready (immediately in
    /// audio-only mode), or after a 6s fallback so the call can never stay
    /// hidden behind the connecting screen.
    func removeOverlayView() {
        guard !callUIRevealRequested else {
            revealCallUIIfReady()
            return
        }
        callUIRevealRequested = true
        revealCallUIIfReady()

        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { [weak self] in
            self?.revealCallUI()
        }
    }

    /// Reveals the call once it has been requested and there is something to
    /// show. Called again when the AI's video track arrives.
    func revealCallUIIfReady() {
        guard callUIRevealRequested else { return }
        if isAudioModeOnly || remoteVideoReady {
            // One frame's grace so the first video frame is drawn before the fade.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.revealCallUI()
            }
        }
    }

    /// The one place the connecting screen leaves and the call UI appears.
    private func revealCallUI() {
        guard !callUIRevealStarted else { return }
        callUIRevealStarted = true

        // Lay the call UI out and keep it hidden under the (opaque) overlay
        // until the cross-fade, whatever else touched its alpha meanwhile.
        newContentContainerView.alpha = 0
        dockFadeView.alpha = 0
        currentTime = 0
        updateNewTimer(currentTime: currentTime, maxTime: maxTime)
        view.layoutIfNeeded()

        guard let overlay = overlayView else {
            newContentContainerView.alpha = 1
            dockFadeView.alpha = 1
            startTimerIfNeeded()
            return
        }
        view.bringSubviewToFront(overlay)
        let content = overlay.subviews.first { $0.accessibilityIdentifier == "waiting_overlay_content" }

        // Step 1: the connecting content fades away (the stage stays put, and the
        // call's stage underneath looks the same, so the background never jumps)
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseIn], animations: {
            content?.alpha = 0
            content?.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        }) { [weak self] _ in
            guard let self = self else { return }

            // Step 2: cross-fade to the call UI
            self.newContentContainerView.alpha = 1
            self.dockFadeView.alpha = 1
            self.newContentContainerView.transform = CGAffineTransform(scaleX: 0.97, y: 0.97)
            UIView.animate(withDuration: 0.45, delay: 0, options: [.curveEaseOut], animations: {
                overlay.alpha = 0
                self.newContentContainerView.transform = .identity
            }) { _ in
                overlay.removeFromSuperview()
                if self.overlayView === overlay {
                    self.overlayView = nil
                }
                self.overlayGradientLayer = nil
                self.startTimerIfNeeded()
            }
        }
    }

    private func startTimerIfNeeded() {
        guard timer == nil, !isEnding else { return }
        currentTime = 0
        updateNewTimer(currentTime: currentTime, maxTime: maxTime)
        startTimer()
    }

    // MARK: - Call Lifecycle

    func leave() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            // Idempotent — several callbacks (recording stop, call leave, the
            // end watchdog, deinit) can all reach here, but the dismiss and the
            // `left()` notification must happen exactly once.
            guard !self.hasLeft else { return }
            self.hasLeft = true

            // If we're not actually presented (already dismissed, or never shown
            // in a window), there is nothing to dismiss — just notify.
            guard self.presentingViewController != nil, self.view.window != nil else {
                self.onDismiss?()
                self.left()
                return
            }

            self.dismiss(animated: true) { [weak self] in
                guard let self = self else { return }
                self.onDismiss?()
                self.left()
            }
        }
    }

    func joined() {
        DispatchQueue.main.async {
            self.onJoined?()
        }
    }

    func left() {
        DispatchQueue.main.async {
            self.onLeft?()
        }
    }

    var previousCallState: CallState = .initialized

    func handleCallStateChange(_ state: CallState) {
        print("[NetworkDebug] handleCallStateChange — state: \(state), previous: \(previousCallState)")
        onCallStateChange?(state)

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let prev = self.previousCallState
            self.previousCallState = state

            // Show toast when connection is lost
            if prev == .joined && state != .joined {
                self.showNetworkToast(
                    icon: "wifi.exclamationmark",
                    title: L10n("Connection Lost"),
                    message: L10n("Your network connection has been interrupted."),
                    color: UIColor.systemRed,
                    persistent: true
                )
                self.lastNetworkQuality = "very-low"
                self.settingsVC?.updateNetworkQuality("very-low")
            }

            // Show toast when connection is restored
            if prev != .joined && state == .joined {
                self.dismissNetworkToast(animated: true)
                self.showNetworkToast(
                    icon: "wifi",
                    title: L10n("Connection Restored"),
                    message: L10n("Your network connection has been restored."),
                    color: UIColor.systemGreen,
                    persistent: false
                )
                self.lastNetworkQuality = "good"
                self.settingsVC?.updateNetworkQuality("good")
            }
        }
    }

    func handleNetworkQualityChange(_ quality: String) {
        print("[NetworkDebug] handleNetworkQualityChange — quality: '\(quality)', prev: '\(lastNetworkQuality)'")
        onNetworkQualityChange?(quality)

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let prev = self.lastNetworkQuality
            self.lastNetworkQuality = quality

            // Update settings modal
            self.settingsVC?.updateNetworkQuality(quality)

            // Show toast on state transitions
            guard quality != prev else {
                print("[NetworkDebug]   same as prev, skipping toast")
                return
            }
            print("[NetworkDebug]   state transition: '\(prev)' → '\(quality)', showing toast")

            switch quality {
            case "very-low":
                self.showNetworkToast(
                    icon: "wifi.exclamationmark",
                    title: L10n("Very Poor Connection"),
                    message: L10n("Your network is unstable. Audio and video may be affected."),
                    color: UIColor.systemRed,
                    persistent: true
                )
            case "low":
                self.showNetworkToast(
                    icon: "wifi.slash",
                    title: L10n("Poor Connection"),
                    message: L10n("Network quality is low. You may experience delays."),
                    color: UIColor.systemOrange,
                    persistent: false
                )
            default:
                if prev == "low" || prev == "very-low" {
                    self.showNetworkToast(
                        icon: "wifi",
                        title: L10n("Connection Restored"),
                        message: L10n("Your network has improved."),
                        color: UIColor.systemGreen,
                        persistent: false
                    )
                }
            }
        }
    }

    /// Called when Daily SDK fires networkStatsUpdated — uses quality integer (0-100)
    /// since the SDK's Threshold enum stays at .good even when quality drops to 37/100
    func handleNetworkStatsUpdate(_ stats: NetworkStats) {
        settingsVC?.updateNetworkStats(stats)

        let qualityScore = stats.quality // 0-100 integer

        // Determine state from quality score (SDK threshold is unreliable)
        let quality: String
        if qualityScore >= 70 {
            quality = "good"
        } else if qualityScore >= 50 {
            quality = "low"
        } else {
            quality = "very-low"
        }

        print("[NetworkDebug] handleNetworkStatsUpdate — qualityScore: \(qualityScore), mapped: '\(quality)', lastNetworkQuality: '\(lastNetworkQuality)'")

        // Only act on state transitions
        if quality != lastNetworkQuality {
            let prev = lastNetworkQuality
            lastNetworkQuality = quality
            print("[NetworkDebug]   state transition: '\(prev)' → '\(quality)'")

            switch quality {
            case "very-low":
                showNetworkToast(
                    icon: "wifi.exclamationmark",
                    title: L10n("Very Poor Connection"),
                    message: L10n("Your network is unstable. Audio may be affected."),
                    color: UIColor.systemRed,
                    persistent: true
                )
            case "low":
                showNetworkToast(
                    icon: "wifi.slash",
                    title: L10n("Poor Connection"),
                    message: L10n("Network quality is low. You may experience delays."),
                    color: UIColor.systemOrange,
                    persistent: false
                )
            default:
                if prev == "low" || prev == "very-low" {
                    showNetworkToast(
                        icon: "wifi",
                        title: L10n("Connection Restored"),
                        message: L10n("Your network has improved."),
                        color: UIColor.systemGreen,
                        persistent: false
                    )
                }
            }
        }
    }

    // MARK: - Network Toast

    private func showNetworkToast(icon: String, title: String, message: String, color: UIColor, persistent: Bool) {
        // Remove existing toast
        dismissNetworkToast(animated: false)

        let toast = UIView()
        toast.backgroundColor = UIColor(red: 0.08, green: 0.11, blue: 0.19, alpha: 0.95)
        toast.layer.cornerRadius = 14
        toast.layer.borderWidth = 1
        toast.layer.borderColor = color.withAlphaComponent(0.3).cgColor
        toast.layer.shadowColor = UIColor.black.cgColor
        toast.layer.shadowOffset = CGSize(width: 0, height: 4)
        toast.layer.shadowRadius = 12
        toast.layer.shadowOpacity = 0.3
        toast.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toast)
        networkToastView = toast

        // Icon container
        let iconBg = UIView()
        iconBg.backgroundColor = color.withAlphaComponent(0.15)
        iconBg.layer.cornerRadius = 16
        iconBg.translatesAutoresizingMaskIntoConstraints = false
        toast.addSubview(iconBg)

        let iconView = UIImageView(image: UIImage(systemName: icon))
        iconView.tintColor = color
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconBg.addSubview(iconView)

        // Text stack
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = UIFont.systemFont(ofSize: 14, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let msgLabel = UILabel()
        msgLabel.text = message
        msgLabel.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        msgLabel.textColor = UIColor.white.withAlphaComponent(0.65)
        msgLabel.numberOfLines = 2
        msgLabel.translatesAutoresizingMaskIntoConstraints = false

        let textStack = UIStackView(arrangedSubviews: [titleLabel, msgLabel])
        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        toast.addSubview(textStack)

        // Close button
        let closeBtn = UIButton(type: .system)
        closeBtn.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)), for: .normal)
        closeBtn.tintColor = UIColor.white.withAlphaComponent(0.5)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        closeBtn.addTarget(self, action: #selector(networkToastCloseTapped), for: .touchUpInside)
        toast.addSubview(closeBtn)

        // Color accent bar on left
        let accentBar = UIView()
        accentBar.backgroundColor = color
        accentBar.layer.cornerRadius = 1.5
        accentBar.translatesAutoresizingMaskIntoConstraints = false
        toast.addSubview(accentBar)

        NSLayoutConstraint.activate([
            // Toast position: top of safe area, centered
            toast.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            toast.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
            toast.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),
            toast.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toast.widthAnchor.constraint(lessThanOrEqualToConstant: 380),

            // Accent bar
            accentBar.leadingAnchor.constraint(equalTo: toast.leadingAnchor, constant: 12),
            accentBar.topAnchor.constraint(equalTo: toast.topAnchor, constant: 10),
            accentBar.bottomAnchor.constraint(equalTo: toast.bottomAnchor, constant: -10),
            accentBar.widthAnchor.constraint(equalToConstant: 3),

            // Icon
            iconBg.leadingAnchor.constraint(equalTo: accentBar.trailingAnchor, constant: 10),
            iconBg.centerYAnchor.constraint(equalTo: toast.centerYAnchor),
            iconBg.widthAnchor.constraint(equalToConstant: 32),
            iconBg.heightAnchor.constraint(equalToConstant: 32),
            iconView.centerXAnchor.constraint(equalTo: iconBg.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconBg.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            // Text
            textStack.leadingAnchor.constraint(equalTo: iconBg.trailingAnchor, constant: 10),
            textStack.centerYAnchor.constraint(equalTo: toast.centerYAnchor),
            textStack.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -8),

            // Close button
            closeBtn.trailingAnchor.constraint(equalTo: toast.trailingAnchor, constant: -10),
            closeBtn.centerYAnchor.constraint(equalTo: toast.centerYAnchor),
            closeBtn.widthAnchor.constraint(equalToConstant: 24),
            closeBtn.heightAnchor.constraint(equalToConstant: 24),

            // Toast height
            toast.heightAnchor.constraint(greaterThanOrEqualToConstant: 56),
        ])

        // Slide in from top
        toast.alpha = 0
        toast.transform = CGAffineTransform(translationX: 0, y: -60)
        UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.5) {
            toast.alpha = 1
            toast.transform = .identity
        }

        // Auto-dismiss (unless persistent for very-low)
        networkToastDismissTimer?.invalidate()
        if !persistent {
            networkToastDismissTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: false) { [weak self] _ in
                self?.dismissNetworkToast(animated: true)
            }
        }
    }

    private func dismissNetworkToast(animated: Bool) {
        networkToastDismissTimer?.invalidate()
        networkToastDismissTimer = nil

        guard let toast = networkToastView else { return }

        if animated {
            UIView.animate(withDuration: 0.3, animations: {
                toast.alpha = 0
                toast.transform = CGAffineTransform(translationX: 0, y: -40)
            }) { _ in
                toast.removeFromSuperview()
            }
        } else {
            toast.removeFromSuperview()
        }
        networkToastView = nil
    }

    @objc private func networkToastCloseTapped() {
        dismissNetworkToast(animated: true)
    }

    func getCallStatus() -> CallState {
        return self.callClient.callState
    }

    // MARK: - Timer

    func startTimer() {
        timer = Timer.scheduledTimer(timeInterval: 1.0, target: self, selector: #selector(updateTime), userInfo: nil, repeats: true)
    }

    @objc func updateTime() {
        currentTime += 1

        let remainingTime = maxTime - currentTime

        if remainingTime == 60 {
            DispatchQueue.main.async {
                self.showTimeWarningAlert()
            }
        }

        if currentTime > maxTime {
            timer?.invalidate()
            timer = nil
        } else {
            updateNewTimer(currentTime: currentTime, maxTime: maxTime)
        }
    }

    // MARK: - Audio Routing

    /// Enables the microphone input and applies the selected audio route.
    /// Called once on join — this is the deterministic "publish the mic" step
    /// that replaces relying on the Daily SDK default.
    func enableMicrophoneInput(reason: String) {
        callClient.setInputsEnabled([.microphone: true]) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success:
                print("[AudioDebug] enableMicrophoneInput(\(reason)): mic input enabled = \(self.callClient.inputs.microphone.isEnabled), activeRoute = \(self.callClient.audioDevice.rawValue)")
                self.applyPreferredAudioRoute(reason: reason)
            case .failure(let error):
                print("[AudioDebug] enableMicrophoneInput(\(reason)) FAILED: \(error.localizedDescription)")
            }
        }
    }

    /// Re-applies the preferred audio route so the SDK re-syncs its mic capture
    /// to the current AVAudioSession. Safe to call repeatedly — it does NOT
    /// change the mic mute state (so it won't unmute a user who muted), it only
    /// (re)asserts routing. Used after PiP/rendering-monitor touch the session.
    func applyPreferredAudioRoute(reason: String) {
        // Prefer the user's pre-call choice; otherwise re-assert the route the
        // SDK currently reports, which forces a re-sync after the session moved.
        let route = selectedAudioDevice ?? callClient.audioDevice
        callClient.set(preferredAudioDevice: route) { result in
            switch result {
            case .success:
                print("[AudioDebug] applyPreferredAudioRoute(\(reason)): route -> \(route.rawValue)")
            case .failure(let error):
                print("[AudioDebug] applyPreferredAudioRoute(\(reason)) FAILED: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Microphone & Camera

    @objc func didTapToggleMicrophone() {
        let microphoneIsEnabled = self.callClient.inputs.microphone.isEnabled
        self.callClient.setInputsEnabled([.microphone: !microphoneIsEnabled]) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(_):
                    self?.updateControls()
                case .failure(let error):
                    print("didTapToggleMicrophone: \(error.localizedDescription)")
                }
            }
        }
    }

    @objc func didTapToggleCamera() {
        guard !isAudioModeOnly else { return } // camera disabled in audio-only mode
        let cameraIsEnabled = self.callClient.inputs.camera.isEnabled
        self.callClient.setInputsEnabled([.camera: !cameraIsEnabled]) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(_):
                    self?.updateControls()
                case .failure(let error):
                    print("didTapToggleCamera: \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: - Settings

    var settingsVC: CallSettingsViewController?

    @objc func settingsTapped() {
        let vc = CallSettingsViewController(
            callClient: callClient,
            networkQuality: lastNetworkQuality,
            isAudioModeOnly: isAudioModeOnly
        )
        settingsVC = vc
        present(vc, animated: true)
    }

    // MARK: - End Role Play

    @objc func endRolePlayTapped() {
        UIView.animate(withDuration: 0.1, animations: { [weak self] in
            self?.newEndRolePlayButton.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
        }) { [weak self] _ in
            UIView.animate(withDuration: 0.1) {
                self?.newEndRolePlayButton.transform = .identity
            }
        }

        self.performEndAndLeave(reason: "endRolePlayButton")
    }

    /// Single, idempotent teardown for ending the session. Both the End Role
    /// Play button and the JS `endCall()` route through here.
    ///
    /// Order matters:
    ///  1. Mark `isEnding` and tear down screen-share/PiP FIRST. Setting
    ///     `isScreenSharingActive = false` and clearing the controller stops the
    ///     PiP delegate from auto-re-arming the floating window during dismissal
    ///     (otherwise the screen-share PiP keeps coming back).
    ///  2. Fire `stopRecording` for its side-effects, but DO NOT gate the leave
    ///     on its completion — a degraded network can stall that server round
    ///     trip indefinitely, which previously left the button disabled and the
    ///     user stuck in the call.
    ///  3. A watchdog guarantees we leave even if no SDK callback ever arrives.
    func performEndAndLeave(reason: String) {
        // Re-entrancy guard — also covers double taps of the End button.
        guard !isEnding else {
            print("[EndCall] performEndAndLeave(\(reason)) ignored — already ending")
            return
        }
        isEnding = true
        print("[EndCall] performEndAndLeave(\(reason)) — starting teardown")

        // Keep the button visibly disabled; we are committed to leaving now.
        DispatchQueue.main.async { [weak self] in
            self?.newEndRolePlayButton.isEnabled = false
        }

        // 1. Kill screen-share / PiP re-arm BEFORE anything else so the floating
        //    window actually closes instead of bouncing back.
        isScreenSharingActive = false
        callClient.updateInputs(
            .set(screenVideo: .set(isEnabled: .set(false))),
            completion: nil
        )
        dismissBroadcastPicker()
        if #available(iOS 15.0, *) {
            stopPictureInPicture()
        }

        // 2. Stop the session timer and finalize tracking up front so these run
        //    regardless of how the recording/leave callbacks resolve.
        timer?.invalidate()
        timer = nil
        cleanupTurnSystem()
        finalizeDocumentShareTracking()

        let localParticipantId = callClient.participants.local.id
        removeParticipantView(participantId: localParticipantId)

        // 3. Stop recording for its side-effects only — the leave does NOT wait
        //    on it.
        callClient.stopRecording { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success:
                if let recordingId = self.currentRecordingId {
                    let stopTime = Date().timeIntervalSince1970
                    self.onRecordingStopped?(recordingId, stopTime)
                }
            case .failure(let error):
                print("Failed to stop recording: \(error.localizedDescription)")
                self.onRecordingError?(error.localizedDescription)
            }
        }

        // 4. Ask the SDK to leave, then dismiss. `leave()` is idempotent, so the
        //    watchdog below is a safe fallback if this callback never fires.
        callClient.leave { [weak self] _ in
            DispatchQueue.main.async {
                self?.leave()
            }
        }

        // Watchdog: guarantee we dismiss even if neither the recording-stop nor
        // the leave callback ever comes back (e.g. network lost).
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.leave()
        }
    }

    // MARK: - Participant Views

    func updateParticipantView(participantId: ParticipantID, videoTrack: VideoTrack) {
        if let videoView = videoViews[participantId] {
            videoView.track = videoTrack
        } else {
            let videoView = VideoView()
            videoView.translatesAutoresizingMaskIntoConstraints = false
            videoView.track = videoTrack
            videoView.layer.cornerRadius = 12
            videoView.clipsToBounds = true
            videoViews[participantId] = videoView
        }
        attachVideoTrack(videoTrack, for: participantId, isLocal: false)
    }

    func removeParticipantView(participantId: ParticipantID) {
        if let videoView = videoViews[participantId] {
            videoView.removeFromSuperview()
            videoViews.removeValue(forKey: participantId)
        }
    }

    // MARK: - Clipboard

    @objc func copyTextToClipboard() {
        let message = "\(self.roomURLString)?t=\(self.token)"
        UIPasteboard.general.string = message

        let alert = UIAlertController(title: L10n("Copied!"), message: L10n("Meeting link has been copied to clipboard."), preferredStyle: .alert)
        self.present(alert, animated: true, completion: nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            alert.dismiss(animated: true, completion: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                self.removeOverlayView()
            }
        }
    }

    // MARK: - Alerts

    func showAlert(message: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.view.window != nil else { return }

            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.view.tintColor = self.appTextColor
            alert.addAction(UIAlertAction(title: L10n("OK"), style: .default, handler: nil))

            if let alertView = alert.view {
                alertView.layer.cornerRadius = 16
                alertView.backgroundColor = UIColor.white
                alertView.layer.shadowColor = UIColor.black.cgColor
                alertView.layer.shadowOffset = CGSize(width: 0, height: 4)
                alertView.layer.shadowRadius = 8
                alertView.layer.shadowOpacity = 0.1
            }

            self.present(alert, animated: true, completion: nil)
        }
    }

    private func showTimeWarningAlert() {
        let alert = UIAlertController(
            title: L10n("Time Warning"),
            message: L10n("Your session will end in 1 minute."),
            preferredStyle: .alert
        )

        alert.view.tintColor = appTextColor
        if let alertView = alert.view {
            alertView.layer.cornerRadius = 16
            alertView.backgroundColor = .white
            alertView.layer.shadowColor = UIColor.black.cgColor
            alertView.layer.shadowOffset = CGSize(width: 0, height: 4)
            alertView.layer.shadowRadius = 8
            alertView.layer.shadowOpacity = 0.1
        }

        let okAction = UIAlertAction(title: L10n("OK"), style: .default)
        alert.addAction(okAction)

        self.present(alert, animated: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            alert.dismiss(animated: true)
        }
    }
}
