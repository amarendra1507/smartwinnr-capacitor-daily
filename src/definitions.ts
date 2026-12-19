import type { PluginListenerHandle } from '@capacitor/core';

export interface PdfPageTimeEntry {
  pageNumber: number;
  timeSpentMs: number;
  dwellMs: number;
  viewed: boolean;
}

export interface PdfTrackingData {
  totalTimeSpentMs: number;
  totalPages: number;
  currentPage: number;
  pagesViewed: number;
  progressPercentage: number;
  pageTimeEntries: PdfPageTimeEntry[];
  isFinal?: boolean;
}

export interface PdfPageChangedEvent {
  pageNumber: number;
  totalPages: number;
}

export interface PdfLoadErrorEvent {
  error: string;
  url?: string;
}

export interface PagePresentationEntry {
  documentId: string;
  pageNumber: number;
  startTime: number;
  endTime: number;
  timeSpentMs: number;
}

export interface SharableResource {
  id: string;
  url: string;
  display_name?: string;
  /**
   * Resource kind. Defaults to 'pdf' when omitted (backwards compatible). A
   * 'video' resource is rendered natively (AVPlayer on `hls_resource_url`). An
   * 'html' resource is an uploaded HTML package whose `url` is the served
   * `index.html`; it is rendered in a native WKWebView (iOS).
   *
   * @since 3.3.0
   */
  resource_type?: 'pdf' | 'video' | 'html';
  /**
   * For a video resource: the HLS playlist url the native player streams.
   *
   * @since 3.3.0
   */
  hls_resource_url?: string;
  /**
   * For a video resource: a poster/thumbnail image url.
   *
   * @since 3.3.0
   */
  poster_url?: string;
  /**
   * For a video resource: the Bunny.net video id (metadata).
   *
   * @since 3.3.0
   */
  video_id?: string;
}

export interface VideoStateChangedEvent {
  /** Whether the video is currently playing. */
  isPlaying: boolean;
  /** Current playback position in milliseconds. */
  currentTimeMs: number;
  /** Total video duration in milliseconds (0 until known). */
  durationMs: number;
  /** True when the emit was triggered by playback reaching the end. */
  ended?: boolean;
}

export interface VideoLoadErrorEvent {
  error: string;
  url?: string;
}

export interface HtmlLoadErrorEvent {
  error: string;
}

/**
 * Org theme for the native call UI. Values are CSS colours as the app's
 * `--ion-color-*` variables hold them: hex (`#0000c9`) or `rgb(...)`.
 * Missing colours are derived from `primary`; a missing `primary` keeps the
 * classic SmartWinnr blue.
 *
 * @since 2.1.0
 */
export interface CallTheme {
  primary?: string;
  primaryShade?: string;
  primaryTint?: string;
  primaryContrast?: string;
  /** `--ion-color-gradient-top`; defaults to `primaryTint`. */
  gradientTop?: string;
  /** `--ion-color-gradient-bottom`; defaults to `primaryShade`. */
  gradientBottom?: string;
}

/**
 * Branding shown on the call screen, matching the web role-play stage.
 *
 * @since 2.1.0
 */
export interface CallBranding {
  /** Org logo (PNG, JPG or SVG), drawn as a faint white pattern on the stage. */
  orgLogoURL?: string;
  /** Role-play background image, recoloured to the theme behind the call. */
  backgroundImageURL?: string;
  /** One line about the AI persona (tags or profile sentence). */
  aiSubtitle?: string;
  /** Selected difficulty level name, shown after the persona line. */
  levelName?: string;
  /** Call language, shown as a chip in the call bar. */
  languageName?: string;
}

export interface CallStateChangedEvent {
  state: string;
}

export interface NetworkQualityChangedEvent {
  quality: string;
}

export interface RecordingStartedEvent {
  recordingId: string;
  startTime: number;
}

export interface RecordingStoppedEvent {
  recordingId: string;
  stopTime: number;
}

export interface CallEndedEvent {
  status: 'left' | 'terminated';
}

export interface SmartWinnrDailyPlugin {
  echo(options: { value: string }): Promise<{ value: string }>;
  joinCall(options: {
    url: string;
    token: string;
    userName: string;
    coachingTitle: string;
    /** Session length in seconds. */
    maximumTime: number;
    /** Name shown for the AI participant. */
    coachName: string;
    testMode: boolean;
    enableScreenShare?: boolean;
    audio_mode_only?: boolean;
    /**
     * When true, a native pre-call screen is shown before joining where the
     * user can preview their camera, pick the audio route (speaker/bluetooth/
     * wired/earpiece), flip the camera, and confirm the microphone is
     * capturing (live level meter) before the call connects. iOS only.
     *
     * @since 3.2.0
     */
    show_precall?: boolean;
    userProfileImageURL?: string;
    coachProfileImageURL?: string;
    /**
     * When true, a PDF document from `sharable_resources` will be rendered at
     * the center of the call screen with the user and AI tiles shown as
     * draggable floating PiP overlays. iOS only.
     *
     * @since 3.1.0
     */
    is_sharable_resources_available?: boolean;
    /**
     * List of sharable resources. The first entry is used as the active
     * document when `is_sharable_resources_available` is true.
     *
     * @since 3.1.0
     */
    sharable_resources?: SharableResource[];
    /**
     * Org theme colours for the call UI. iOS only.
     *
     * @since 2.1.0
     */
    theme?: CallTheme;
    /**
     * Logo, background image and persona details for the call UI. iOS only.
     *
     * @since 2.1.0
     */
    branding?: CallBranding;
    /**
     * Translated UI text, keyed by the English source string (for example
     * `{ 'End Role Play': 'Terminer' }`). `{{name}}` placeholders are kept and
     * filled by the plugin. Missing keys fall back to English. iOS only.
     *
     * @since 2.1.0
     */
    labels?: Record<string, string>;
    /**
     * Bundle id of the app's ReplayKit broadcast upload extension.
     * Defaults to `com.quizprompt.app.ScreenBroadcast`. iOS only.
     *
     * @since 2.1.0
     */
    broadcastExtensionId?: string;
  }): Promise<{ isCallJoined: boolean }>;
  endCall(): Promise<{ isCallEnded: boolean }>;

  /**
   * Fires once both participants are in and recording has started. iOS only.
   */
  addListener(
    eventName: 'onJoined',
    listenerFunc: () => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Fires after the call screen has been dismissed. iOS only.
   *
   * @since 3.0.2
   */
  addListener(
    eventName: 'onLeft',
    listenerFunc: () => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Daily call state changes (`joining`, `joined`, `leaving`, `left`, ...). iOS only.
   *
   * @since 2.1.0
   */
  addListener(
    eventName: 'callStateChanged',
    listenerFunc: (event: CallStateChangedEvent) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Network quality changes (`good`, `low`, `very-low`). iOS only.
   *
   * @since 2.1.0
   */
  addListener(
    eventName: 'networkQualityChanged',
    listenerFunc: (event: NetworkQualityChangedEvent) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * A remote participant joined. iOS only.
   *
   * @since 2.1.0
   */
  addListener(
    eventName: 'participantJoined',
    listenerFunc: (event: { participant: string }) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Cloud recording started. iOS only.
   *
   * @since 2.1.0
   */
  addListener(
    eventName: 'recordingStarted',
    listenerFunc: (event: RecordingStartedEvent) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Cloud recording stopped. iOS only.
   *
   * @since 2.1.0
   */
  addListener(
    eventName: 'recordingStopped',
    listenerFunc: (event: RecordingStoppedEvent) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Starting or stopping the recording failed. iOS only.
   *
   * @since 2.1.0
   */
  addListener(
    eventName: 'recordingError',
    listenerFunc: (event: { error: string }) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * The call screen was dismissed. `left` when the user ended the call,
   * `terminated` otherwise. iOS only.
   *
   * @since 2.1.0
   */
  addListener(
    eventName: 'callEnded',
    listenerFunc: (event: CallEndedEvent) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Sent when a participant leaves after recording started and fewer than two
   * remain. iOS only.
   *
   * @since 2.1.0
   */
  addListener(
    eventName: 'participantCountChanged',
    listenerFunc: (event: { participantCount: number }) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Fires when the active PDF page changes. Only emitted when the call was
   * joined with `is_sharable_resources_available: true`. iOS only.
   *
   * @since 3.1.0
   */
  addListener(
    eventName: 'pdfPageChanged',
    listenerFunc: (event: PdfPageChangedEvent) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Fires on a fixed interval (default every 2s) with a snapshot of PDF
   * tracking data, plus a final snapshot when the call ends. Only emitted
   * when the call was joined with `is_sharable_resources_available: true`. iOS only.
   *
   * @since 3.1.0
   */
  addListener(
    eventName: 'pdfTrackingUpdate',
    listenerFunc: (event: PdfTrackingData) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Fires if the PDF fails to load or render. iOS only.
   *
   * @since 3.1.0
   */
  addListener(
    eventName: 'pdfLoadError',
    listenerFunc: (event: PdfLoadErrorEvent) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Emitted each time the active PDF page closes (on page change, document
   * switch, or call end). The payload is the full cumulative list of page
   * presentation entries across the session. iOS only.
   *
   * @since 3.1.0
   */
  addListener(
    eventName: 'pagePresentationTracking',
    listenerFunc: (event: { entries: PagePresentationEntry[] }) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Fires when a video sharable resource's playback state changes (play/pause,
   * periodic progress, and on end). Only emitted for `resource_type: 'video'`
   * resources when the call was joined with `is_sharable_resources_available: true`.
   * iOS only.
   *
   * @since 3.3.0
   */
  addListener(
    eventName: 'videoStateChanged',
    listenerFunc: (event: VideoStateChangedEvent) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Fires if a video sharable resource fails to load or play. iOS only.
   *
   * @since 3.3.0
   */
  addListener(
    eventName: 'videoLoadError',
    listenerFunc: (event: VideoLoadErrorEvent) => void,
  ): Promise<PluginListenerHandle>;
  /**
   * Fires if an HTML sharable resource (`resource_type: 'html'`) fails to load.
   * iOS only.
   *
   * @since 3.4.0
   */
  addListener(
    eventName: 'htmlLoadError',
    listenerFunc: (event: HtmlLoadErrorEvent) => void,
  ): Promise<PluginListenerHandle>;
}
