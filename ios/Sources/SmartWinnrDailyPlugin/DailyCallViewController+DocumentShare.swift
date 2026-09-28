//
//  DailyCallViewController+DocumentShare.swift
//  SmartwinnrCapacitorDaily
//
//  Document-share mode: activated only when `joinCall` is called with
//  `isDocumentShareEnabled: true` (+ a `documentUrl`). In this mode the PDF
//  fills the content area and the user/AI video tiles become small
//  draggable floating PiP overlays. Device-screen recording is requested
//  via `RPSystemBroadcastPickerView` (one-tap Apple system prompt).
//
//  Nothing in this file runs unless the flag is true — the default call UI
//  path is untouched.
//

import UIKit
import PDFKit

/// Shared visual style for the document-share HUD controls. Light "floating
/// chip" look: a near-white capsule with dark text, a hairline border and a
/// soft shadow — reads cleanly over both the white PDF and a dark video (much
/// nicer than the old solid-black pills).
enum DocumentShareStyle {
    static let hudText = UIColor(white: 0.13, alpha: 1.0)
    static let hudFill = UIColor.white.withAlphaComponent(0.96)
    static let hudBorder = UIColor(white: 0, alpha: 0.10)

    private static func applyChrome(_ b: UIButton, cornerRadius: CGFloat) {
        b.layer.cornerRadius = cornerRadius
        b.layer.borderWidth = 0.5
        b.layer.borderColor = hudBorder.cgColor
        b.layer.masksToBounds = false
        b.layer.shadowColor = UIColor.black.cgColor
        b.layer.shadowOpacity = 0.18
        b.layer.shadowRadius = 5
        b.layer.shadowOffset = CGSize(width: 0, height: 2)
    }

    static func pillButton() -> UIButton {
        let b = UIButton(type: .system)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.backgroundColor = hudFill
        b.tintColor = hudText
        b.setTitleColor(hudText, for: .normal)
        b.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        b.contentEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
        applyChrome(b, cornerRadius: 16)
        return b
    }

    /// The resource selector: same floating-chip look plus a trailing chevron so
    /// it reads as a dropdown. Uses UIButton.Configuration on iOS 15+ and
    /// degrades to a classic styled button below that.
    static func selectorButton() -> UIButton {
        let b = UIButton(type: .system)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.tintColor = hudText

        if #available(iOS 15.0, *) {
            var config = UIButton.Configuration.plain()
            config.baseForegroundColor = hudText
            config.background.backgroundColor = hudFill
            config.background.cornerRadius = 17
            config.image = UIImage(systemName: "chevron.down")
            config.imagePlacement = .trailing
            config.imagePadding = 8
            config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 12)
            config.titleLineBreakMode = .byTruncatingTail
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
                return out
            }
            b.configuration = config
        } else {
            b.backgroundColor = hudFill
            b.setTitleColor(hudText, for: .normal)
            b.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
            b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 12)
        }

        applyChrome(b, cornerRadius: 17)
        // Cap the width so a long document name truncates instead of pushing the
        // toggle off-screen.
        b.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
        return b
    }
}

/// Vertical thumbnail sidebar for a PDFView — renders each page as a
/// thumbnail with a "Page N" label beneath, highlights the current page,
/// and jumps the PDFView when a thumbnail is tapped. Matches the iOS /
/// macOS Preview sidebar look.
final class DocumentShareThumbnailList: UIView {

    weak var pdfView: PDFView? {
        didSet {
            unregisterPageObserver(for: oldValue)
            registerPageObserver(for: pdfView)
            reload()
        }
    }

    private let listScrollView = UIScrollView()
    private let stack = UIStackView()
    private var cells: [UIView] = []
    private var selectedIndex: Int = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit { unregisterPageObserver(for: pdfView) }

    private func setup() {
        backgroundColor = .clear

        listScrollView.translatesAutoresizingMaskIntoConstraints = false
        listScrollView.alwaysBounceVertical = true
        listScrollView.showsVerticalScrollIndicator = false
        addSubview(listScrollView)

        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        listScrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            listScrollView.topAnchor.constraint(equalTo: topAnchor),
            listScrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            listScrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            listScrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            // Pin the stack to all four edges of the scroll view's content
            // guide, and lock its width to the scroll view's FRAME width so
            // it never exceeds the drawer (prevents horizontal overflow that
            // was clipping thumbnails on the left).
            stack.topAnchor.constraint(equalTo: listScrollView.contentLayoutGuide.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: listScrollView.contentLayoutGuide.bottomAnchor, constant: -14),
            stack.leadingAnchor.constraint(equalTo: listScrollView.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: listScrollView.contentLayoutGuide.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: listScrollView.frameLayoutGuide.widthAnchor),
        ])
    }

    func reload() {
        cells.forEach { $0.removeFromSuperview() }
        cells.removeAll()
        guard let doc = pdfView?.document else { return }

        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let cell = makeCell(pageIndex: i, page: page)
            stack.addArrangedSubview(cell)
            cells.append(cell)
        }
        syncSelectionFromPdf()
    }

    private func makeCell(pageIndex: Int, page: PDFPage) -> UIView {
        let thumbSize = CGSize(width: 92, height: 120)

        let cell = UIView()
        cell.translatesAutoresizingMaskIntoConstraints = false
        cell.tag = pageIndex
        cell.isUserInteractionEnabled = true

        let frame = UIView()
        frame.translatesAutoresizingMaskIntoConstraints = false
        frame.backgroundColor = .white
        frame.layer.borderColor = UIColor(white: 0.72, alpha: 1.0).cgColor
        frame.layer.borderWidth = 1
        frame.layer.cornerRadius = 3
        frame.clipsToBounds = true
        cell.addSubview(frame)

        let image = UIImageView()
        image.translatesAutoresizingMaskIntoConstraints = false
        image.contentMode = .scaleAspectFit
        image.image = page.thumbnail(of: CGSize(width: thumbSize.width * 2, height: thumbSize.height * 2), for: .cropBox)
        frame.addSubview(image)

        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = "Page \(pageIndex + 1)"
        label.textColor = UIColor(white: 0.35, alpha: 1.0)
        label.font = UIFont.systemFont(ofSize: 11, weight: .medium)
        label.textAlignment = .center
        cell.addSubview(label)

        NSLayoutConstraint.activate([
            // Explicit cell size so Auto Layout doesn't have to guess — it
            // was ambiguous before and caused the stack to overflow.
            cell.widthAnchor.constraint(equalToConstant: thumbSize.width),
            cell.heightAnchor.constraint(equalToConstant: thumbSize.height + 20),

            frame.topAnchor.constraint(equalTo: cell.topAnchor),
            frame.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            frame.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            frame.heightAnchor.constraint(equalToConstant: thumbSize.height),

            image.topAnchor.constraint(equalTo: frame.topAnchor),
            image.leadingAnchor.constraint(equalTo: frame.leadingAnchor),
            image.trailingAnchor.constraint(equalTo: frame.trailingAnchor),
            image.bottomAnchor.constraint(equalTo: frame.bottomAnchor),

            label.topAnchor.constraint(equalTo: frame.bottomAnchor, constant: 4),
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            label.bottomAnchor.constraint(equalTo: cell.bottomAnchor),
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleCellTap(_:)))
        cell.addGestureRecognizer(tap)

        return cell
    }

    @objc private func handleCellTap(_ gr: UITapGestureRecognizer) {
        guard let cell = gr.view, let pdfView = pdfView,
              let page = pdfView.document?.page(at: cell.tag) else { return }
        pdfView.go(to: page)
        setSelected(index: cell.tag)
    }

    private func registerPageObserver(for pdfView: PDFView?) {
        guard let pdfView = pdfView else { return }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pdfPageChanged),
            name: .PDFViewPageChanged,
            object: pdfView
        )
    }
    private func unregisterPageObserver(for pdfView: PDFView?) {
        guard let pdfView = pdfView else { return }
        NotificationCenter.default.removeObserver(
            self,
            name: .PDFViewPageChanged,
            object: pdfView
        )
    }

    @objc private func pdfPageChanged() { syncSelectionFromPdf() }

    private func syncSelectionFromPdf() {
        guard let pdfView = pdfView,
              let doc = pdfView.document,
              let current = pdfView.currentPage,
              let idx = (0..<doc.pageCount).first(where: { doc.page(at: $0) === current }) else { return }
        setSelected(index: idx)
    }

    private func setSelected(index: Int) {
        selectedIndex = index
        for (i, cell) in cells.enumerated() {
            guard let frame = cell.subviews.first else { continue }
            let isSelected = (i == index)
            frame.layer.borderColor = isSelected
                ? UIColor.systemBlue.cgColor
                : UIColor(white: 0.72, alpha: 1.0).cgColor
            frame.layer.borderWidth = isSelected ? 2 : 1
        }
        scrollToSelected(animated: true)
    }

    private func scrollToSelected(animated: Bool) {
        guard cells.indices.contains(selectedIndex) else { return }
        let cell = cells[selectedIndex]
        layoutIfNeeded()
        let target = cell.convert(cell.bounds, to: listScrollView)
        listScrollView.scrollRectToVisible(target.insetBy(dx: 0, dy: -20), animated: animated)
    }
}

/// Overlay view that only claims touches landing on an actual subview (the
/// floating PiP tiles). Empty areas pass through to the PDF view below so
/// the user can swipe/tap the document normally.
final class DocumentSharePassthroughOverlay: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        return hit === self ? nil : hit
    }
}

extension DailyCallViewController {

    // MARK: - Public entry point

    /// Called from the `participantJoined` delegate once the AI joins (and
    /// `allParticipantJoined` flips to true). Safe to call multiple times —
    /// a guard prevents double-activation.
    func enterDocumentShareMode() {
        guard isDocumentShareEnabled else { return }
        guard !documentShareActivated else { return }
        guard currentResourceIndex >= 0, currentResourceIndex < sharableResourceItems.count else {
            onPdfLoadError?("Invalid documentUrl")
            return
        }
        documentShareActivated = true

        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.view.window != nil else { return }
            self.installDocumentShareLayout()
            self.requestDeviceScreenRecording()
        }
    }

    /// Display name for a resource (falls back to "Document N" when none).
    /// Plain resource name (no type glyph) — used for the selector button and the
    /// icon-bearing dropdown menu.
    private func resourceName(for index: Int) -> String {
        guard index >= 0, index < sharableResourceItems.count else { return "Document" }
        let item = sharableResourceItems[index]
        if let name = item.displayName, !name.isEmpty { return name }
        if item.isVideo { return "Video \(index + 1)" }
        if item.isHtml { return "Content \(index + 1)" }
        return "Document \(index + 1)"
    }

    /// Name with a leading ▶ (video) / </> (html) glyph — used only by the pre-iOS-14
    /// action-sheet fallback, which can't show per-item icons.
    private func displayTitle(for index: Int) -> String {
        guard index >= 0, index < sharableResourceItems.count else { return "Document" }
        let item = sharableResourceItems[index]
        let prefix = item.isVideo ? "▶ " : (item.isHtml ? "</> " : "")
        return prefix + resourceName(for: index)
    }

    // MARK: - Layout installation

    private func installDocumentShareLayout() {
        // 1. The existing two-tile stack must stay *visible* (not isHidden)
        //    because the native PiP uses `newRemoteVideoView` inside this
        //    stack as its `activeVideoCallSourceView`. iOS will only render
        //    inline PiP when that source view is part of the visible window
        //    hierarchy — if it's hidden, PiP defers to the
        //    background-transition path only.
        //
        //    We therefore leave the stack in-place and rely on the opaque
        //    backdrop (added just below) to cover it visually. Interaction
        //    is disabled so taps fall through to the PDF.
        newMainStackView.isHidden = false
        newMainStackView.alpha = 1.0
        newMainStackView.isUserInteractionEnabled = false

        // 2. Build the PDF container.
        let pdfContainer = UIView()
        pdfContainer.translatesAutoresizingMaskIntoConstraints = false
        pdfContainer.backgroundColor = UIColor(white: 0.96, alpha: 1.0)
        pdfContainer.layer.cornerRadius = 12
        pdfContainer.clipsToBounds = true
        newContentContainerView.addSubview(pdfContainer)
        self.pdfContainerView = pdfContainer

        // 2b. Opaque backdrop that covers the entire content area. The
        //     native PiP flow keeps un-hiding `newMainStackView` (it needs
        //     the source view to remain visible for the PiP animation), so
        //     rather than fighting that we just visually cover whatever's
        //     behind the PDF.
        let docShareBackdrop = UIView()
        docShareBackdrop.translatesAutoresizingMaskIntoConstraints = false
        docShareBackdrop.backgroundColor = UIColor(white: 0.94, alpha: 1.0)
        docShareBackdrop.isUserInteractionEnabled = false
        newContentContainerView.insertSubview(docShareBackdrop, belowSubview: pdfContainer)
        self.docShareBackdropView = docShareBackdrop
        NSLayoutConstraint.activate([
            // Cover the whole video-tile zone: from just below the timer to
            // just above the controls row, full width. Matches exactly the
            // strip where `newMainStackView` renders its tiles.
            docShareBackdrop.topAnchor.constraint(equalTo: newTimerLabel.bottomAnchor, constant: 0),
            docShareBackdrop.leadingAnchor.constraint(equalTo: newContentContainerView.leadingAnchor),
            docShareBackdrop.trailingAnchor.constraint(equalTo: newContentContainerView.trailingAnchor),
            docShareBackdrop.bottomAnchor.constraint(equalTo: controlsRow.topAnchor, constant: 0),
        ])

        // 3. The active content view (PDF, video or html) is created in mountContent(),
        //    which the layout calls once the scaffolding below is in place.

        // 4. No custom floating video tile inside the doc-share UI — the
        //    draggable AI/user composite was causing the AI stream to blank
        //    during moves. Video/audio continues to stream via the original
        //    tile wrappers (hidden below the PDF). The only PiP surface is
        //    the native `AVPictureInPictureVideoCallViewController` that
        //    the existing PiP flow manages.
        self.combinedPipContainerView = nil
        self.floatingTilesOverlayView = nil

        // 5b. Top-left control bar (horizontal): thumbnail toggle + (optional)
        //     resource selector. Kept on the left so it doesn't collide with
        //     the top-right floating PiP tiles.
        let topBar = UIStackView()
        topBar.axis = .horizontal
        topBar.spacing = 8
        topBar.alignment = .center
        topBar.translatesAutoresizingMaskIntoConstraints = false
        pdfContainer.addSubview(topBar)
        self.documentTopBarView = topBar

        // Toggle (sidebar button) sits FIRST/left — same relationship the
        // native Preview app has between its sidebar icon and title.
        let toggle = DocumentShareStyle.pillButton()
        toggle.setTitle("☰ Pages", for: .normal)
        toggle.addTarget(self, action: #selector(handleThumbnailToggleTapped), for: .touchUpInside)
        topBar.addArrangedSubview(toggle)
        self.thumbnailToggleButton = toggle

        if sharableResourceItems.count > 1 {
            let selector = DocumentShareStyle.selectorButton()
            self.resourceSelectorButton = selector
            if #available(iOS 14.0, *) {
                // Modern inline dropdown: icons per type + a checkmark on the
                // active resource. No action-sheet round-trip.
                selector.showsMenuAsPrimaryAction = true
                selector.menu = makeResourceMenu()
            } else {
                selector.addTarget(self, action: #selector(handleResourceSelectorTapped), for: .touchUpInside)
            }
            updateResourceSelectorTitle()
            topBar.addArrangedSubview(selector)
        }

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: pdfContainer.topAnchor, constant: 8),
            topBar.leadingAnchor.constraint(equalTo: pdfContainer.leadingAnchor, constant: 8),
        ])

        // 5c. Thumbnail SIDEBAR (Preview-style) — a vertical sidebar on the
        //     LEFT with a light background matching the page. When the
        //     "☰ Pages" toggle is tapped, the sidebar slides in and the PDF
        //     content shifts right to make room (push-aside, no scrim).
        //     Taps on a thumbnail jump the PDFView to that page.
        let drawer = UIView()
        drawer.translatesAutoresizingMaskIntoConstraints = false
        drawer.backgroundColor = UIColor(white: 0.95, alpha: 1.0)
        drawer.clipsToBounds = true
        pdfContainer.addSubview(drawer)
        self.thumbnailStripView = drawer

        // A hairline on the inside (right) edge separates the sidebar from
        // the page area, matching Preview's look.
        let separator = UIView()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.backgroundColor = UIColor(white: 0.82, alpha: 1.0)
        drawer.addSubview(separator)

        let thumbView = DocumentShareThumbnailList()
        thumbView.translatesAutoresizingMaskIntoConstraints = false
        thumbView.backgroundColor = .clear
        drawer.addSubview(thumbView)
        // The PDFView binding happens in mountPdfContent() when a PDF resource is
        // actually mounted; a video resource leaves the sidebar hidden and unbound.
        self.thumbnailListView = thumbView

        let drawerLeading = drawer.leadingAnchor.constraint(
            equalTo: pdfContainer.leadingAnchor,
            constant: -thumbnailDrawerWidth
        )
        self.thumbnailDrawerLeadingConstraint = drawerLeading

        NSLayoutConstraint.activate([
            drawerLeading,
            drawer.topAnchor.constraint(equalTo: pdfContainer.topAnchor),
            drawer.bottomAnchor.constraint(equalTo: pdfContainer.bottomAnchor),
            drawer.widthAnchor.constraint(equalToConstant: thumbnailDrawerWidth),

            separator.topAnchor.constraint(equalTo: drawer.topAnchor),
            separator.bottomAnchor.constraint(equalTo: drawer.bottomAnchor),
            separator.trailingAnchor.constraint(equalTo: drawer.trailingAnchor),
            separator.widthAnchor.constraint(equalToConstant: 1),

            thumbView.topAnchor.constraint(equalTo: drawer.topAnchor, constant: 48),
            thumbView.leadingAnchor.constraint(equalTo: drawer.leadingAnchor, constant: 10),
            thumbView.trailingAnchor.constraint(equalTo: drawer.trailingAnchor, constant: -10),
            thumbView.bottomAnchor.constraint(equalTo: drawer.bottomAnchor, constant: -12),
        ])

        // Keep the top bar visible above the drawer so the toggle stays
        // reachable when the sidebar is open.
        pdfContainer.bringSubviewToFront(drawer)
        pdfContainer.bringSubviewToFront(topBar)

        // 6. Activate the container constraints. The content view (PDF, video or html)
        //    is pinned inside the container by mountContent().
        NSLayoutConstraint.activate([
            pdfContainer.topAnchor.constraint(equalTo: newTimerLabel.bottomAnchor, constant: 10),
            pdfContainer.leadingAnchor.constraint(equalTo: newContentContainerView.leadingAnchor, constant: 12),
            pdfContainer.trailingAnchor.constraint(equalTo: newContentContainerView.trailingAnchor, constant: -12),
            pdfContainer.bottomAnchor.constraint(equalTo: controlsRow.topAnchor, constant: -10),
        ])

        // 5d. Floating page-number pill (like Books / Preview) — fades in on
        //     page change and auto-hides after a moment.
        let indicator = UILabel()
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.backgroundColor = UIColor(white: 0, alpha: 0.72)
        indicator.textColor = .white
        indicator.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        indicator.textAlignment = .center
        indicator.clipsToBounds = true
        indicator.layer.cornerRadius = 11
        indicator.alpha = 0
        indicator.isUserInteractionEnabled = false
        pdfContainer.addSubview(indicator)
        self.pageIndicatorLabel = indicator

        NSLayoutConstraint.activate([
            indicator.centerXAnchor.constraint(equalTo: pdfContainer.centerXAnchor),
            indicator.bottomAnchor.constraint(equalTo: pdfContainer.bottomAnchor, constant: -14),
            indicator.heightAnchor.constraint(equalToConstant: 22),
            indicator.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
        ])

        // 7. Mount the active resource's content (PDF, video or html) and fade in.
        pdfContainer.alpha = 0
        mountContent(at: currentResourceIndex)
        UIView.animate(withDuration: 0.35) {
            pdfContainer.alpha = 1
        }
    }

    // MARK: - Content mounting (PDF, video or html)

    func activeResourceIsVideo() -> Bool {
        guard currentResourceIndex >= 0, currentResourceIndex < sharableResourceItems.count else { return false }
        return sharableResourceItems[currentResourceIndex].isVideo
    }

    /// Mounts (or swaps in) the content view for the resource at `index` inside
    /// the shared container, finalizing/removing any outgoing content first and
    /// toggling the PDF-only chrome (sidebar / page pill) for video/html resources.
    private func mountContent(at index: Int) {
        guard let container = pdfContainerView else { return }
        guard index >= 0, index < sharableResourceItems.count else {
            onPdfLoadError?("Invalid documentUrl")
            return
        }
        let item = sharableResourceItems[index]

        // Finalize + remove any outgoing content.
        pdfDocumentView?.finalizeTracking()
        videoDocumentView?.finalizePlayback()
        htmlDocumentView?.finalizeContent()
        closeActivePagePresentationEntry()
        documentContentView?.removeFromSuperview()
        documentContentView = nil
        pdfDocumentView = nil
        videoDocumentView = nil
        htmlDocumentView = nil
        pdfContentLeadingConstraint = nil

        currentResourceIndex = index
        documentUrlString = item.url
        documentTitle = item.displayName
        updateResourceSelectorTitle()

        if item.isHtml {
            mountHtmlContent(item: item, container: container)
        } else if item.isVideo {
            mountVideoContent(item: item, container: container)
        } else {
            mountPdfContent(item: item, container: container)
        }

        // Keep chrome above the freshly-mounted content. Note: the toggle and the
        // resource selector are stack children of documentTopBarView, so we raise
        // the top bar itself (raising the buttons on `container` would be a no-op
        // and leave the selector hidden behind the content).
        if let strip = thumbnailStripView { container.bringSubviewToFront(strip) }
        if let topBar = documentTopBarView { container.bringSubviewToFront(topBar) }
        if let indicator = pageIndicatorLabel { container.bringSubviewToFront(indicator) }
        if let pip = combinedPipContainerView { pip.superview?.bringSubviewToFront(pip) }
    }

    private func mountPdfContent(item: SharableResourceItem, container: UIView) {
        setPdfChromeHidden(false)
        guard let url = URL(string: item.url) else {
            onPdfLoadError?("Invalid documentUrl")
            return
        }
        let pdf = DocumentSharePdfView(url: url)
        pdf.translatesAutoresizingMaskIntoConstraints = false
        pdf.onPageChanged = { [weak self] page, total in
            self?.onPdfPageChanged?(page, total)
            self?.recordPagePresentation(pageNumber: page)
            self?.showPageIndicator(current: page, total: total)
        }
        pdf.onTrackingUpdate = { [weak self] snapshot in
            self?.onPdfTrackingUpdate?(snapshot)
        }
        pdf.onLoadError = { [weak self] message in
            self?.onPdfLoadError?(message)
        }
        container.addSubview(pdf)
        self.pdfDocumentView = pdf
        self.documentContentView = pdf

        // Shiftable leading so the sidebar can push the page right when it opens.
        let leading = pdf.leadingAnchor.constraint(
            equalTo: container.leadingAnchor,
            constant: isThumbnailStripVisible ? thumbnailDrawerWidth : 0
        )
        self.pdfContentLeadingConstraint = leading
        NSLayoutConstraint.activate([
            pdf.topAnchor.constraint(equalTo: container.topAnchor),
            leading,
            pdf.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            pdf.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        // Bind the sidebar to this PDF's PDFView.
        if let thumb = thumbnailListView {
            thumb.pdfView = pdf.pdfView
            pdf.onDocumentLoaded = { [weak thumb] _ in thumb?.reload() }
        }
        pdf.load()
    }

    private func mountVideoContent(item: SharableResourceItem, container: UIView) {
        setPdfChromeHidden(true)
        let embed = URL(string: item.url)
        let hls = item.hlsResourceUrl.flatMap { URL(string: $0) }
        let poster = item.posterUrl.flatMap { URL(string: $0) }
        let video = DocumentShareVideoView(embedURL: embed, hlsURL: hls, posterURL: poster)
        video.translatesAutoresizingMaskIntoConstraints = false
        video.onStateChanged = { [weak self] data in self?.onVideoStateChanged?(data) }
        video.onLoadError = { [weak self] message in self?.onVideoLoadError?(message) }
        container.addSubview(video)
        self.videoDocumentView = video
        self.documentContentView = video

        NSLayoutConstraint.activate([
            video.topAnchor.constraint(equalTo: container.topAnchor),
            video.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            video.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            video.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        video.load()
        // The native player is an AVPlayerViewController — add it as a child so
        // it participates in the VC hierarchy (appearance/rotation forwarding).
        video.attach(to: self)
    }

    private func mountHtmlContent(item: SharableResourceItem, container: UIView) {
        setPdfChromeHidden(true)
        guard let url = URL(string: item.url) else {
            onHtmlLoadError?("Invalid html url")
            return
        }
        let html = DocumentShareHtmlView(url: url)
        html.translatesAutoresizingMaskIntoConstraints = false
        html.onLoadError = { [weak self] message in self?.onHtmlLoadError?(message) }
        container.addSubview(html)
        self.htmlDocumentView = html
        self.documentContentView = html

        NSLayoutConstraint.activate([
            html.topAnchor.constraint(equalTo: container.topAnchor),
            html.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            html.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            html.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        html.load()
        // An HTML package is a single "page": track its dwell time as page 1 so
        // it appears in pagePresentationTracking alongside PDF pages.
        recordPagePresentation(pageNumber: 1)
    }

    /// Hides/shows the PDF-only chrome (sidebar toggle, sidebar, page pill) — a
    /// video or html resource has none of these. Also closes the sidebar if it was open.
    private func setPdfChromeHidden(_ hidden: Bool) {
        thumbnailToggleButton?.isHidden = hidden
        thumbnailStripView?.isHidden = hidden
        pageIndicatorLabel?.isHidden = hidden
        if hidden && isThumbnailStripVisible {
            isThumbnailStripVisible = false
            thumbnailDrawerLeadingConstraint?.constant = -thumbnailDrawerWidth
            pdfContentLeadingConstraint?.constant = 0
            thumbnailToggleButton?.setTitle("☰ Pages", for: .normal)
        }
    }

    private func relocateTileIntoCombinedContainer(_ tile: UIView, container: UIView) {
        tile.translatesAutoresizingMaskIntoConstraints = false
        // Detach from any stack view that was managing it.
        if let stack = tile.superview as? UIStackView {
            stack.removeArrangedSubview(tile)
        }
        tile.removeFromSuperview()
        // Strip any stale width/height constraints set by earlier call layouts.
        for c in tile.constraints where c.firstItem === tile &&
            (c.firstAttribute == .width || c.firstAttribute == .height) {
            tile.removeConstraint(c)
        }
        container.addSubview(tile)
    }

    // MARK: - PiP container sizing / positioning

    /// A single combined PiP tile (AI large + user small inset) anchored to
    /// the top-right of the PDF area. The user tile is positioned in the
    /// bottom-right inside the container — like an OS-level video-call PiP.
    /// The container moves as one draggable unit.
    private func applyPipTileConstraints() {
        NSLayoutConstraint.deactivate(documentShareTileConstraints)
        documentShareTileConstraints.removeAll()

        guard let pip = combinedPipContainerView else { return }

        let isLandscape = view.bounds.width > view.bounds.height
        let pipSize: CGSize = isLandscape
            ? CGSize(width: 200, height: 140)
            : CGSize(width: 150, height: 200)
        let insetSize: CGSize = isLandscape
            ? CGSize(width: 72, height: 54)
            : CGSize(width: 60, height: 80)
        let padding: CGFloat = 14
        let insetPad: CGFloat = 8

        // Anchored to the root view (self.view) with safe-area insets so the
        // PiP floats above the whole screen, like a native PiP window.
        let safe = view.safeAreaLayoutGuide
        let pipTop = pip.topAnchor.constraint(equalTo: safe.topAnchor, constant: padding)
        let pipTrailing = pip.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -padding)
        let pipW = pip.widthAnchor.constraint(equalToConstant: pipSize.width)
        let pipH = pip.heightAnchor.constraint(equalToConstant: pipSize.height)

        // Remote fills the container.
        let remoteTop = remoteTileWrapper.topAnchor.constraint(equalTo: pip.topAnchor)
        let remoteLeading = remoteTileWrapper.leadingAnchor.constraint(equalTo: pip.leadingAnchor)
        let remoteTrailing = remoteTileWrapper.trailingAnchor.constraint(equalTo: pip.trailingAnchor)
        let remoteBottom = remoteTileWrapper.bottomAnchor.constraint(equalTo: pip.bottomAnchor)

        // Local sits inset in the bottom-right corner above the remote.
        let localTrailing = localTileWrapper.trailingAnchor.constraint(equalTo: pip.trailingAnchor, constant: -insetPad)
        let localBottom = localTileWrapper.bottomAnchor.constraint(equalTo: pip.bottomAnchor, constant: -insetPad)
        let localW = localTileWrapper.widthAnchor.constraint(equalToConstant: insetSize.width)
        let localH = localTileWrapper.heightAnchor.constraint(equalToConstant: insetSize.height)

        // Container position is soft so pan gestures can override.
        [pipTop, pipTrailing].forEach { $0.priority = UILayoutPriority(750) }

        documentShareTileConstraints = [
            pipTop, pipTrailing, pipW, pipH,
            remoteTop, remoteLeading, remoteTrailing, remoteBottom,
            localTrailing, localBottom, localW, localH
        ]
        NSLayoutConstraint.activate(documentShareTileConstraints)

        // Ensure the user-inset tile renders above the full-bleed remote.
        pip.bringSubviewToFront(localTileWrapper)
    }

    // MARK: - Pan gesture (draggable tiles)

    private func installPanGesture(on tile: UIView) {
        // Remove any existing pan gestures we previously installed.
        tile.gestureRecognizers?.forEach { gr in
            if gr is UIPanGestureRecognizer { tile.removeGestureRecognizer(gr) }
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleTilePan(_:)))
        tile.isUserInteractionEnabled = true
        tile.addGestureRecognizer(pan)
    }

    @objc func handleTilePan(_ gesture: UIPanGestureRecognizer) {
        guard let tile = gesture.view else { return }
        // PiP is parented to the root view; drag/clamp happens relative to
        // the full screen bounds.
        let host = view!

        switch gesture.state {
        case .began:
            host.bringSubviewToFront(tile)
            tile.translatesAutoresizingMaskIntoConstraints = true
            deactivatePositionConstraintsForTile(tile)

        case .changed:
            let translation = gesture.translation(in: host)
            var newCenter = CGPoint(
                x: tile.center.x + translation.x,
                y: tile.center.y + translation.y
            )
            let halfW = tile.bounds.width / 2
            let halfH = tile.bounds.height / 2
            newCenter.x = max(halfW, min(host.bounds.width - halfW, newCenter.x))
            newCenter.y = max(halfH, min(host.bounds.height - halfH, newCenter.y))
            tile.center = newCenter
            gesture.setTranslation(.zero, in: host)

        case .ended, .cancelled:
            snapTileToNearestCorner(tile, in: host)

        default:
            break
        }
    }

    private func deactivatePositionConstraintsForTile(_ tile: UIView) {
        let toDrop = documentShareTileConstraints.filter { c in
            guard c.firstItem === tile || c.secondItem === tile else { return false }
            return c.firstAttribute == .top
                || c.firstAttribute == .leading
                || c.firstAttribute == .trailing
                || c.firstAttribute == .bottom
        }
        NSLayoutConstraint.deactivate(toDrop)
        documentShareTileConstraints.removeAll { toDrop.contains($0) }
    }

    private func snapTileToNearestCorner(_ tile: UIView, in host: UIView) {
        let padding: CGFloat = 14
        let w = tile.bounds.width
        let h = tile.bounds.height
        // Respect safe-area insets when the host is the root view (so the
        // PiP doesn't snap under the status bar or home indicator).
        let safe = (host === view) ? view.safeAreaInsets : .zero
        let minX = safe.left + padding + w / 2
        let maxX = host.bounds.width - safe.right - padding - w / 2
        let minY = safe.top + padding + h / 2
        let maxY = host.bounds.height - safe.bottom - padding - h / 2
        let corners: [CGPoint] = [
            CGPoint(x: minX, y: minY),
            CGPoint(x: maxX, y: minY),
            CGPoint(x: minX, y: maxY),
            CGPoint(x: maxX, y: maxY),
        ]
        let center = tile.center
        let nearest = corners.min { a, b in
            hypot(a.x - center.x, a.y - center.y) < hypot(b.x - center.x, b.y - center.y)
        } ?? center

        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.4, animations: {
            tile.center = nearest
        })
    }

    // MARK: - Orientation

    func handleDocumentShareOrientationChange() {
        guard documentShareActivated else { return }
        // Restore Auto Layout for the combined PiP container (it switches to
        // frame-based layout while being dragged).
        combinedPipContainerView?.translatesAutoresizingMaskIntoConstraints = false
        localTileWrapper.translatesAutoresizingMaskIntoConstraints = false
        remoteTileWrapper.translatesAutoresizingMaskIntoConstraints = false
        applyPipTileConstraints()
    }

    // MARK: - Device screen recording (ReplayKit)

    /// Programmatically surfaces Apple's `RPSystemBroadcastPickerView` so the
    /// user can start device-screen recording with a single tap. Reuses the
    /// existing `showBroadcastSystemPicker()` implementation.
    private func requestDeviceScreenRecording() {
        // Delay slightly so the new layout is committed and the PDF spinner
        // is visible before we surface the explanatory prompt.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self = self, self.view.window != nil else { return }
            if self.isScreenSharingActive { return }
            self.showDocumentSharePrompt(mode: .initial)
        }
    }

    private func showDocumentSharePrompt(mode: DocumentSharePromptViewController.Mode) {
        // Allow the recovery flow to re-present after a cancel: the guard only
        // blocks a duplicate present, not a fresh retry.
        guard presentedViewController == nil else { return }
        guard !isScreenSharingActive else { return }
        documentSharePromptShown = true

        let prompt = DocumentSharePromptViewController()
        prompt.delegate = self
        prompt.mode = mode
        // Present as a compact, centered popup over a dimmed backdrop (the VC
        // draws its own dim + centered light card) instead of a wide bottom
        // sheet. crossDissolve gives it a gentle fade-in like an alert.
        prompt.modalPresentationStyle = .overFullScreen
        prompt.modalTransitionStyle = .crossDissolve

        present(prompt, animated: true)
    }

    // MARK: - Resource selector

    private func updateResourceSelectorTitle() {
        guard let button = resourceSelectorButton else { return }
        let name = resourceName(for: currentResourceIndex)
        if #available(iOS 15.0, *) {
            // Keep the styled configuration (chevron is the config image); just
            // update the title text.
            button.configuration?.title = name
        } else {
            button.setTitle("\(name)  ▾", for: .normal)
        }
        // Refresh the menu so the checkmark tracks the active resource.
        if #available(iOS 14.0, *) {
            button.menu = makeResourceMenu()
        }
    }

    /// Builds the resource dropdown: one entry per resource, with a doc/play
    /// icon by type and a checkmark on the active one.
    @available(iOS 14.0, *)
    private func makeResourceMenu() -> UIMenu {
        let actions: [UIAction] = sharableResourceItems.enumerated().map { (idx, item) in
            let name = resourceName(for: idx)
            let symbol = item.isVideo ? "play.rectangle.fill"
                : (item.isHtml ? "chevron.left.forwardslash.chevron.right" : "doc.text.fill")
            let icon = UIImage(systemName: symbol)
            return UIAction(
                title: name,
                image: icon,
                state: idx == currentResourceIndex ? .on : .off
            ) { [weak self] _ in
                self?.switchToResource(at: idx)
            }
        }
        return UIMenu(title: "Select resource", children: actions)
    }

    @objc func handleResourceSelectorTapped() {
        guard sharableResourceItems.count > 1 else { return }

        let sheet = UIAlertController(title: "Select resource", message: nil, preferredStyle: .actionSheet)
        for (idx, _) in sharableResourceItems.enumerated() {
            let title = displayTitle(for: idx)
            let marker = (idx == currentResourceIndex) ? "✓ " : "   "
            let action = UIAlertAction(title: "\(marker)\(title)", style: .default) { [weak self] _ in
                self?.switchToResource(at: idx)
            }
            sheet.addAction(action)
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        // iPad needs a popover anchor.
        if let pop = sheet.popoverPresentationController, let anchor = resourceSelectorButton {
            pop.sourceView = anchor
            pop.sourceRect = anchor.bounds
        }
        present(sheet, animated: true)
    }

    /// Switches the presented resource. Delegates to `mountContent`, which
    /// finalizes/removes the outgoing content (PDF, video or html) and mounts the new
    /// one, toggling the PDF-only chrome as needed. Works across type changes
    /// (PDF <-> video <-> html).
    private func switchToResource(at index: Int) {
        guard index != currentResourceIndex else { return }
        guard index >= 0, index < sharableResourceItems.count else { return }
        guard pdfContainerView != nil else { return }
        mountContent(at: index)
    }

    // MARK: - Finalization

    /// Called on end-call / leave. Flushes final dwell and emits one last
    /// `pdfTrackingUpdate` with `isFinal: true`, plus a final
    /// `pagePresentationTracking` snapshot.
    func finalizeDocumentShareTracking() {
        pdfDocumentView?.finalizeTracking()
        videoDocumentView?.finalizePlayback()
        htmlDocumentView?.finalizeContent()
        closeActivePagePresentationEntry()
    }

    // MARK: - Page indicator

    func showPageIndicator(current: Int, total: Int) {
        guard let label = pageIndicatorLabel else { return }
        label.text = "  Page \(current) of \(total)  "
        pageIndicatorHideTimer?.invalidate()
        UIView.animate(withDuration: 0.2) { label.alpha = 1.0 }
        pageIndicatorHideTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { [weak self] _ in
            guard let self = self, let label = self.pageIndicatorLabel else { return }
            DispatchQueue.main.async {
                UIView.animate(withDuration: 0.35) { label.alpha = 0 }
            }
        }
    }

    // MARK: - Thumbnail strip

    @objc func handleThumbnailToggleTapped() {
        guard let drawer = thumbnailStripView,
              let leadingC = thumbnailDrawerLeadingConstraint else { return }
        isThumbnailStripVisible.toggle()
        leadingC.constant = isThumbnailStripVisible ? 0 : -thumbnailDrawerWidth
        // Push the PDF content to the right so the sidebar doesn't cover it.
        pdfContentLeadingConstraint?.constant = isThumbnailStripVisible ? thumbnailDrawerWidth : 0
        thumbnailToggleButton?.setTitle(isThumbnailStripVisible ? "✕ Pages" : "☰ Pages", for: .normal)
        UIView.animate(
            withDuration: 0.28,
            delay: 0,
            usingSpringWithDamping: 0.92,
            initialSpringVelocity: 0.4,
            options: [.curveEaseInOut],
            animations: {
                drawer.superview?.layoutIfNeeded()
            }
        )
    }

    // MARK: - Page presentation tracking

    /// Current resource's id — used as `documentId` in every emitted entry.
    private func currentDocumentId() -> String? {
        guard currentResourceIndex >= 0, currentResourceIndex < sharableResourceItems.count else { return nil }
        return sharableResourceItems[currentResourceIndex].id
    }

    /// Called when the active PDF page changes. Closes the previous entry,
    /// opens a new one for `pageNumber`, and emits the cumulative list.
    func recordPagePresentation(pageNumber: Int) {
        guard let documentId = currentDocumentId() else { return }
        closeActivePagePresentationEntry()
        let now = Date().timeIntervalSince1970 * 1000.0
        activePagePresentationEntry = [
            "documentId": documentId,
            "pageNumber": pageNumber,
            "startTime": now,
            "endTime": now,
            "timeSpentMs": 0
        ]
    }

    /// Finalize the currently-open entry (sets endTime / timeSpentMs), push
    /// it to the cumulative list, and emit the full list to JS.
    func closeActivePagePresentationEntry() {
        guard var entry = activePagePresentationEntry else { return }
        let now = Date().timeIntervalSince1970 * 1000.0
        let start = (entry["startTime"] as? Double) ?? now
        entry["endTime"] = now
        entry["timeSpentMs"] = Int(max(0, now - start))
        pagePresentationEntries.append(entry)
        activePagePresentationEntry = nil
        onPagePresentationTracking?(pagePresentationEntries)
    }
}

// MARK: - DocumentSharePromptDelegate

extension DailyCallViewController: DocumentSharePromptDelegate {
    func documentSharePromptDidConfirm() {
        guard !isScreenSharingActive else { return }
        showBroadcastSystemPicker()
        // If the broadcast doesn't actually start (user cancels Apple's picker),
        // recover instead of leaving them stuck with no recording.
        startBroadcastWatchdog()
    }

    func documentSharePromptDidCancel() {
        // The user dismissed the prompt without sharing. A shareable-document role
        // play needs the screen shared so what they present is captured with the
        // (already-running) session, so gently re-ask (retry copy) after a short
        // beat rather than silently leaving their presentation out of the session.
        cancelBroadcastWatchdog()
        presentScreenShareRetry(afterDelay: 0.4)
    }

    /// Wait a few seconds for `callClientDidDetectStartOfSystemBroadcast` to flip
    /// `isScreenSharingActive`. If it hasn't (the picker was cancelled or the
    /// broadcast failed to start), re-present the prompt in retry mode.
    func startBroadcastWatchdog() {
        cancelBroadcastWatchdog()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.view.window != nil else { return }
            if self.isScreenSharingActive { return }
            self.dismissBroadcastPicker()
            self.presentScreenShareRetry(afterDelay: 0)
        }
        screenShareWatchdog = work
        // ~10s: long enough that a slow-but-genuine user has tapped "Start
        // Broadcast" (which cancels this via the broadcast-start callback) before
        // it fires, so it effectively only triggers when they actually cancelled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0, execute: work)
    }

    func cancelBroadcastWatchdog() {
        screenShareWatchdog?.cancel()
        screenShareWatchdog = nil
    }

    /// Re-present the share prompt in retry mode, capped so a user who keeps
    /// declining isn't trapped in an endless loop.
    private func presentScreenShareRetry(afterDelay delay: TimeInterval) {
        guard screenSharePromptRetryCount < 3 else { return }
        screenSharePromptRetryCount += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self, self.view.window != nil else { return }
            if self.isScreenSharingActive { return }
            self.documentSharePromptShown = false
            self.showDocumentSharePrompt(mode: .retry)
        }
    }
}
