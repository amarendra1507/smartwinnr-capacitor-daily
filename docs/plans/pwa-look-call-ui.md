# Native call UI: match the PWA role-play look (iOS)

Decisions (2026-12-19): native pre-call stays native but is restyled; every native screen is restyled
(including PiP, document share, settings and the two modals); the recording-presentation page adopts
the new look on its own app branch.

Android has no call UI in this plugin and already uses the web Daily JS screen, so this is iOS only.

## Reference: the PWA screen

Source of truth: `sw-capacitor7-app/src/app/pages/coaching/two-way-coaching/two-way-coaching.page.{html,scss}`,
`roleplay-connecting/`, `logo-pattern/`, `video-tile/`, global `.section-card` styles in
`app.component_new_look.scss:214-285`.

## Phase 0: API (src/definitions.ts, SmartWinnrDailyPlugin.swift)

All new fields optional; when absent the plugin falls back to the current brand blue so older app builds
and the current recording-presentation call keep working.

```ts
theme?: {
  primary: string; primaryShade?: string; primaryTint?: string; primaryContrast?: string;
  gradientTop?: string; gradientBottom?: string; fontFamily?: string;
};
branding?: {
  orgLogoURL?: string; backgroundImageURL?: string;
  aiSubtitle?: string; levelName?: string; languageName?: string; scenarioTitle?: string;
};
labels?: Record<string, string>; // translated UI strings keyed by English source text
```

Same phase, API fixes found in the audit:
- Wire `onJoined` / `onLeft` closures to `notifyListeners`.
- Declare the events iOS already emits (`callStateChanged`, `networkQualityChanged`, `participantJoined`,
  `recordingStarted`, `recordingStopped`, `recordingError`, `callEnded`, `participantCountChanged`).
- Make the TS required/optional flags match what iOS enforces.
- Move the broadcast extension id (`com.quizprompt.app.ScreenBroadcast`) to an option with that default.

## Phase 1: theme foundation (new `CallTheme.swift`)

- One `CallTheme` struct built from `theme`/`branding`; hex parsing, shade/tint derivation when missing.
- Fixed indicator colours: speaking `#22c55e`, thinking `#fbbf24` (dots `#78350f`), danger `#dc2626`.
- Surfaces from the PWA: callbar `rgba(15,23,42,.3)`, dock `rgba(15,23,42,.38)`, tile `#0f172a`,
  pills `rgba(15,23,42,.62)`, borders white 0.14-0.16.
- `L10n.t("English text")` reading `labels`, falling back to English. Replace every hardcoded string.
- Font: use `fontFamily` only if the font is registered in the app bundle, else system font.
- Replace the 6+ private `#0000C9` / `systemBlue` definitions with the theme.

## Phase 2: stage background (new `RoleplayStageView.swift`)

- Base: 150deg gradient gradientTop → primary (45%) → gradientBottom, plus 180deg clear → black 0.3.
- No photo: two soft white/tint glows + 22px dot grain at 0.35 masked to the top 70%.
- Photo: aspect-fill image; theme tone via `compositingFilter = "colorBlendMode"` on the gradient layer
  (CSS `mix-blend-mode: color`); dark tint gradients on top. Load async, fall back silently.
- Logo pattern: org logo rendered as a white mark (template image or CIColorMatrix), 10x9 grid,
  132x34 (88x22 on phones), alternate rows offset, opacity 0.12, never rotated, masked to side margins
  and bottom band (top/bottom bands on phones). Draw once into an image, not 90 image views.

## Phase 3: in-call layout (+UI.swift)

- Remove the blue header bar and the duplicate title.
- Call bar: 42pt avatar with white ring + blinking green live dot, name 15/700, subtitle
  (aiSubtitle · levelName) 12pt white 0.75, language chip, timer pill (white, primary text, red when over),
  3pt progress line.
- Tiles: 16:9, radius 18, AI tile first; self tile second, side by side in landscape/iPad, stacked on
  phones portrait. Name pill bottom-left over a bottom fade. Mute/camera pills inside the self tile.
- Dock: capsule on dark glass with End Role Play (danger), settings, screen share (white, primary text),
  stop share (danger).
- Audio-only: tile placeholder `#1e293b → #0f172a` gradient with profile photo or initials.
- Leave confirmation kept on the back gesture; End Role Play stays one tap (same as web).

## Phase 4: speaking / thinking (+Speaking.swift)

Speaking: green glow ring + inner white line pulsing 1.6s, solid green pill with white mic + EQ bars.
Thinking: amber pill with brown dots. Keep the state machine untouched; restyle only.

## Phase 5: connecting screen (DailyCallViewController waiting overlay)

Match `roleplay-connecting`: themed stage behind, 132pt coach photo (112 on phones) with two white
pulsing rings, name 26/800, subtitle 14 white 0.85, "AI Role Play" pill, 4pt progress bar,
status line rotating every 3s (strings via labels).

## Phase 6: pre-call (+PreCall.swift), native but PWA-styled

Light page `#f5f5f5` with primary top band, white section cards (radius 12, primary-tinted header,
shadow `rgba(primary,.15)`), camera preview card, mic meter card, audio output card, pinned round
primary "Join" button 46pt, Cancel. Show coach photo/name like the "You are meeting" card.

## Phase 7: secondary surfaces

- PiP (+PiP.swift): stage gradient instead of `#141C30`, green/amber states, white name pill.
- Document share: dark glass HUD chips, theme accents; keep tracking logic as is; delete the dead
  floating-tile code (`combinedPipContainerView`).
- CallSettingsViewController, ScreenShareModalViewController, DocumentSharePromptViewController,
  network toasts, time-warning alert: theme colours, section-card look, labels.

## Phase 8: release

Bump to 2.1.0, `npm run build`, update README via docgen. Publish only on the user's go.

## App side

- Branch A (two-way coaching): `two-way-coaching.page.ts:2169` passes `theme` (from
  `getComputedStyle(document.documentElement)` for the `--ion-color-*` variables), `branding`
  (orgLogo, roleplayBackground, callAiSubtitle, level, language, scenario title) and `labels`
  (built with `translate.instant`, one per line for the pre-commit translation check).
  Fix the inverted `isCrossedLimit` on the web timer while there.
- Branch B (recording presentation): same hand-off from `recording-presentation.page.ts:469`.

## Verification

User runs the iOS builds. Check: theme with/without gradient colours, with/without background photo,
SVG/PNG logo, audio-only, screen share, document share (pdf/video/html), PiP, iPhone SE + iPad
landscape, an old app build against the new plugin (defaults).
