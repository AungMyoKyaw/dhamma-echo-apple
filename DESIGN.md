# DESIGN.md — Bagan Manuscript Hybrid

Visual identity and token specification for **Dhamma Echo** across macOS 26+, iOS / iPadOS 26+, and watchOS 26+.

## Principles

1. **Calm reading-room warmth**: Raw Cotton paper in Light mode and Monastic Lacquer charcoal in Dark mode, paired with hairline borders (`rule`) rather than heavy drop shadows.
2. **Script-aware typography**: Bundled **Source Serif 4** for editorial display titles, section headings, and teacher monogram seals; system sans-serif with Dynamic Type scaling for body text and Myanmar Unicode titles.
3. **Native Apple hybrid chrome**: `NavigationSplitView` on macOS/iPadOS, iOS 26 `TabView` with `.tabViewBottomAccessory` mini-player on iPhone, OLED vertical paging on watchOS, and full `accessibilityReduceMotion` respect.

## Color Tokens (WCAG 2.1 AA >= 4.5:1)

| Token | Light (Raw Cotton) | Dark (Monastic Lacquer) | Role |
|---|---|---|---|
| `paper` | `#FAF8F3` | `#141210` | Primary window canvas |
| `surface` | `#FFFFFF` | `#1D1A17` | Cards, bars, sheets |
| `surfaceSoft` | `#F2EFE7` | `#26221E` | Secondary controls, subtle fills |
| `hoverWash` | `#EBE6DA` | `#2E2924` | Hover/pressed state |
| `scrubberTrack` | `#DFD9CC` | `#3A342D` | Progress/scrubber track |
| `ink` | `#1A1918` | `#F3EFE8` | Primary text |
| `inkMuted` | `#57524B` | `#B2AA9E` | Secondary metadata |
| `inkSubtle` | `#6E685F` | `#968E82` | Captions, subtle labels (>= 4.5:1) |
| `lacquer` | `#9E3D20` | `#E38A6B` | Primary brand accent & CTA |
| `lacquerStrong` | `#7E2E16` | `#F0A58B` | Pressed primary accent |
| `lacquerSoft` | `#F5E4DC` | `#3A241C` | Active tint background & MP4 badge |
| `onLacquer` | `#FAF8F3` | `#141210` | Text on lacquer fills |
| `gold` | `#7A5A1E` | `#D4B06A` | Featured accent & MP3 badge text |
| `goldSoft` | `#F4ECDB` | `#332B1B` | Gold badge background |
| `sage` | `#3E5A47` | `#86B394` | Offline/synced status & PDF badge |
| `sageSoft` | `#E4EFE7` | `#1F3025` | Sage badge background |
| `rule` | `#E3DDD2` | `#332E28` | 1pt hairline border |
| `danger` | `#962B22` | `#F28B82` | Destructive/error foreground |
| `dangerSoft` | `#F8E2DF` | `#3B1E1C` | Error banner background |

## Layout & Accessibility

- Minimum interactive hit target on iOS: `44 × 44 pt`.
- All fixed font sizes use semantic SwiftUI text styles (`.callout`, `.subheadline`, `.caption`, `.caption2`) or `relativeTo:` custom serif fonts so Dynamic Type scales cleanly.
- Button press scale transforms, hover transitions, and toast slide animations are gated behind `@Environment(\.accessibilityReduceMotion)`.
- Teacher portrait seals fall back to deterministic 6-hue monogram tints keyed by `teacherId % 6`.
