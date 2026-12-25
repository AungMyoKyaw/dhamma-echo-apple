# DESIGN.md — Bagan Manuscript Hybrid

## Overview

Dhamma Echo is a quiet, native Swift 6 listening room for Myanmar Dhamma audio, video, and PDF teachings across macOS 26+, iOS / iPadOS 26+, and watchOS 26+. Its concrete visual referent is a monastic reading room lined with warm Raw Cotton manuscript paper by day and oiled Bagan lacquerware by dusk—calm, legible, and free of feeds, ads, or visual clamor.

## Colors

Adaptive `light` (Raw Cotton) and `dark` (Monastic Lacquer) palettes keep every body, caption, and subtle label at or above WCAG 2.1 AA `4.5:1` contrast, including over `hoverWash` and `lacquerSoft` active row washes. Primary lacquer marks active playback and the single primary action per surface; gold signals featured teachers and MP3 audio; sage marks offline readiness, PDF manuscripts, and private iCloud sync.

```yaml
colors:
  light:
    primary: "#9E3D20"
    primary-strong: "#7E2E16"
    primary-soft: "#F5E4DC"
    on-primary: "#FAF8F3"
    paper: "#FAF8F3"
    surface: "#FFFFFF"
    surface-soft: "#F2EFE7"
    hover-wash: "#EBE6DA"
    scrubber-track: "#DFD9CC"
    ink: "#1A1918"
    ink-muted: "#57524B"
    ink-subtle: "#69635A"
    gold: "#7A5A1E"
    gold-soft: "#F4ECDB"
    sage: "#3E5A47"
    sage-soft: "#E4EFE7"
    rule: "#E3DDD2"
    danger: "#962B22"
    danger-soft: "#F8E2DF"
  dark:
    primary: "#E38A6B"
    primary-strong: "#F0A58B"
    primary-soft: "#3A241C"
    on-primary: "#141210"
    paper: "#141210"
    surface: "#1D1A17"
    surface-soft: "#26221E"
    hover-wash: "#2E2924"
    scrubber-track: "#3A342D"
    ink: "#F3EFE8"
    ink-muted: "#B2AA9E"
    ink-subtle: "#9B9387"
    gold: "#D4B06A"
    gold-soft: "#332B1B"
    sage: "#86B394"
    sage-soft: "#1F3025"
    rule: "#332E28"
    danger: "#F28B82"
    danger-soft: "#3B1E1C"
```

## Typography

Editorial display titles, section headings, and teacher monogram seals use bundled **Source Serif 4** paired with semantic SwiftUI Dynamic Type styles (`relativeTo:`). Body prose, controls, and Myanmar Unicode talk titles use the system sans-serif stack with extra line spacing and vertical line headroom so stacked Myanmar ascenders and descenders never clip. Tabular/monospaced numerals apply to timestamps, counts, and playback rates.

```yaml
typography:
  display:
    fontFamily: "Source Serif 4, Georgia, serif"
    fontSize: 28px
    fontWeight: 600
    lineHeight: 1.25
  heading:
    fontFamily: "Source Serif 4, Georgia, serif"
    fontSize: 20px
    fontWeight: 600
    lineHeight: 1.3
  body:
    fontFamily: "SF Pro Text, system-ui, sans-serif"
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1.45
  caption:
    fontFamily: "SF Pro Text, system-ui, sans-serif"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 1.4
  monogram:
    fontFamily: "Source Serif 4, Georgia, serif"
    fontSize: 20px
    fontWeight: 600
    lineHeight: 1.0
```

## Layout

macOS and iPadOS use a balanced `NavigationSplitView` paired with a persistent bottom player dock and an optional trailing Inspector column (`⌥⌘I`) for live bookmarks, transcripts, and queue. iPhone uses the native iOS 26 `TabView` with `.tabBarMinimizeBehavior(.onScrollDown)` and a `.tabViewBottomAccessory` mini-player adapting to `.inline` placement. watchOS uses vertical-page OLED tabs inside scrolling containers so transport and sleep controls remain reachable from 40mm to 49mm Ultra.

```yaml
spacing:
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px
  touch-target-ios: 44px
```

## Elevation & Depth

Hierarchy relies on tonal plane shifts (`paper` -> `surface` -> `surface-soft`) and crisp `1px` `rule` hairline borders rather than heavy drop shadows. Only transient floating overlays (toast pills and modal sheets) cast subtle shadows.

## Shapes

Cards and containers use continuous rounded rectangles graded by size, while filter pills, status badges, and teacher avatar seals use capsules and circles.

```yaml
rounded:
  badge: 5px
  control: 8px
  row: 11px
  card: 12px
  pill: 999px
```

## Motion & Micro-interaction

Interactions stay restrained and tactile: fast ease-out transitions on hover washes, subtle press scale on buttons, and calm slide/fade toast presentation. Every scale transform, hover animation, and toast transition is gated behind `@Environment(\.accessibilityReduceMotion)` (`prefers-reduced-motion`).

```yaml
motion:
  press:
    duration: 140ms
    timingFunction: ease-out
  hover:
    duration: 120ms
    timingFunction: ease-out
  toast:
    duration: 200ms
    timingFunction: ease-out
```

## Voice & Content Strategy

Copy is quiet, respectful, and direct—never promotional, gamified, or exclamation-heavy. Use sentence case for descriptions, title case for navigation and buttons, exact teacher and talk titles from `Resources/dhamma.db`, and canonical terminology (`Audio Talks`, `Videos`, `eBooks`, `Teachers`, `Collections`, `Library`, `Up Next`, `Offline`). Empty states describe the quiet room plainly and offer one clear action. Both English (`en`) and Myanmar (`my`) translations are maintained in `Localizable.xcstrings` and `DhammaCore/Utilities/DhammaLocalization.swift`.

## Components

Interactive buttons and controls reference the tokens above directly:

```yaml
components:
  window-canvas-light:
    backgroundColor: "{colors.light.paper}"
    textColor: "{colors.light.ink}"
    typography: "{typography.display}"
    rounded: "{rounded.card}"
    padding: "{spacing.xl}"
  window-canvas-dark:
    backgroundColor: "{colors.dark.paper}"
    textColor: "{colors.dark.ink}"
    typography: "{typography.display}"
    rounded: "{rounded.card}"
    padding: "{spacing.xl}"
  primary-button:
    backgroundColor: "{colors.light.primary}"
    textColor: "{colors.light.on-primary}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    padding: "{spacing.sm}"
  primary-button-pressed:
    backgroundColor: "{colors.light.primary-strong}"
    textColor: "{colors.light.on-primary}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    padding: "{spacing.sm}"
  primary-button-dark:
    backgroundColor: "{colors.dark.primary}"
    textColor: "{colors.dark.on-primary}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    padding: "{spacing.sm}"
  primary-button-dark-pressed:
    backgroundColor: "{colors.dark.primary-strong}"
    textColor: "{colors.dark.on-primary}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    padding: "{spacing.sm}"
  secondary-button:
    backgroundColor: "{colors.light.surface-soft}"
    textColor: "{colors.light.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    padding: "{spacing.sm}"
  secondary-button-dark:
    backgroundColor: "{colors.dark.surface-soft}"
    textColor: "{colors.dark.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    padding: "{spacing.sm}"
  talk-row:
    backgroundColor: "{colors.light.surface}"
    textColor: "{colors.light.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.row}"
    padding: "{spacing.md}"
  talk-row-active:
    backgroundColor: "{colors.light.primary-soft}"
    textColor: "{colors.light.ink-subtle}"
    typography: "{typography.caption}"
    rounded: "{rounded.row}"
    padding: "{spacing.md}"
  talk-row-hover:
    backgroundColor: "{colors.light.hover-wash}"
    textColor: "{colors.light.ink}"
    typography: "{typography.caption}"
    rounded: "{rounded.row}"
    padding: "{spacing.md}"
  hairline-rule-light:
    backgroundColor: "{colors.light.rule}"
    textColor: "{colors.light.ink}"
    height: 1px
  talk-row-dark:
    backgroundColor: "{colors.dark.surface}"
    textColor: "{colors.dark.ink-muted}"
    typography: "{typography.body}"
    rounded: "{rounded.row}"
    padding: "{spacing.md}"
  talk-row-dark-active:
    backgroundColor: "{colors.dark.primary-soft}"
    textColor: "{colors.dark.ink-subtle}"
    typography: "{typography.caption}"
    rounded: "{rounded.row}"
    padding: "{spacing.md}"
  talk-row-dark-hover:
    backgroundColor: "{colors.dark.hover-wash}"
    textColor: "{colors.dark.ink}"
    typography: "{typography.caption}"
    rounded: "{rounded.row}"
    padding: "{spacing.md}"
  hairline-rule-dark:
    backgroundColor: "{colors.dark.rule}"
    textColor: "{colors.dark.ink}"
    height: 1px
  filter-pill:
    backgroundColor: "{colors.light.surface}"
    textColor: "{colors.light.ink-muted}"
    typography: "{typography.caption}"
    rounded: "{rounded.pill}"
    padding: "{spacing.sm}"
  scrubber-track:
    backgroundColor: "{colors.light.scrubber-track}"
    textColor: "{colors.light.ink}"
    rounded: "{rounded.pill}"
  scrubber-track-dark:
    backgroundColor: "{colors.dark.scrubber-track}"
    textColor: "{colors.dark.ink}"
    rounded: "{rounded.pill}"
  audio-badge:
    backgroundColor: "{colors.light.gold-soft}"
    textColor: "{colors.light.gold}"
    typography: "{typography.caption}"
    rounded: "{rounded.badge}"
    padding: "{spacing.xs}"
  audio-badge-dark:
    backgroundColor: "{colors.dark.gold-soft}"
    textColor: "{colors.dark.gold}"
    typography: "{typography.caption}"
    rounded: "{rounded.badge}"
    padding: "{spacing.xs}"
  offline-badge:
    backgroundColor: "{colors.light.sage-soft}"
    textColor: "{colors.light.sage}"
    typography: "{typography.caption}"
    rounded: "{rounded.badge}"
    padding: "{spacing.xs}"
  offline-badge-dark:
    backgroundColor: "{colors.dark.sage-soft}"
    textColor: "{colors.dark.sage}"
    typography: "{typography.caption}"
    rounded: "{rounded.badge}"
    padding: "{spacing.xs}"
  error-banner:
    backgroundColor: "{colors.light.danger-soft}"
    textColor: "{colors.light.danger}"
    typography: "{typography.caption}"
    rounded: "{rounded.card}"
    padding: "{spacing.md}"
  error-banner-dark:
    backgroundColor: "{colors.dark.danger-soft}"
    textColor: "{colors.dark.danger}"
    typography: "{typography.caption}"
    rounded: "{rounded.card}"
    padding: "{spacing.md}"
```

## Do's and Don'ts

- **Do** use adaptive `BaganTheme.palette(for: colorScheme)` tokens on every view, widget, and sheet.
- **Do** enforce `44×44pt` minimum interactive hit targets on iOS/iPadOS with `.contentShape(Rectangle())`.
- **Do** use semantic SwiftUI text styles or `relativeTo:` custom serif fonts so Dynamic Type scales cleanly.
- **Do** add `.myanmarScriptSafeLine()` vertical headroom on single-line Burmese text labels.
- **Do** gate non-essential animations behind `accessibilityReduceMotion`.
- **Do** preserve verbatim catalogue titles and teacher attributions from `Resources/dhamma.db`.
- **Do** pair `on-primary` text with `primary` fills in both Light and Dark appearances.
- **Don't** hardcode Light-mode hex values inside Dark-mode widgets or badges.
- **Don't** add heavy drop shadows, neon glows, streaks, gamification badges, or exclamation marks.
- **Don't** expose unplayable archival formats (`WMA`/`WMV`/`DOC`/`file:///`) when `Include Archival Formats` is off.
- **Don't** use raw `String` literals in reusable components that bypass `LocalizedStringKey` lookup.
- **Don't** modify `Resources/dhamma.db` at runtime or relax the HTTPS host allowlist.
