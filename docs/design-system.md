# Edgehop design system: a desk plan in chalk

Owner brief (13 Nov 2026): "a desk plan in chalk. The layout window is a slate surface with screens drawn as
chalk outlines to scale, doorways marked where the pointer can cross, and the active screen filled in.
Hand-drawn in feeling but geometrically exact. Typeface: Rubik." Edgehop does not use Liquid Glass, system
materials or the Macloving glass window. It must not resemble Fontwell or any other Macloving app.

Code: `App/Sources/Design/DesignSystem.swift` (colour roles, type scale, spacing, radii, strokes, motion),
`Glyphs.swift` (the glyph set and the menu bar icon), `Controls.swift` (every control). Views use these tokens,
never literals.

## Where it comes from

The app icon (`script/make-icon.swift`, drawn as vector paths): a slate square, two screens in chalk sharing an
edge, the shared edge dashed in yellow chalk (the doorway), and a yellow pointer hopping over it on a dotted arc.
The palette is the icon's: slate `#2B3D42`, chalk `#F1F3EC`, yellow chalk `#F3D36F`.

"Hand-drawn in feeling, geometrically exact" is carried by colour, weight and rhythm, not by wobble: rectangles
are exact, strokes have round ends, doorways are dashed like chalk ticks, the slate has a faint dot grid every 200
desk points, and the active screen gets a chalk wash. A grain texture was tried on the icon and dropped: at small
sizes it read as ruler ticks, not chalk.

## Colour (by role)

Light mode is "slate in daylight" (pale dusted slate with graphite-dark chalk); Dark mode is "slate at night"
(deep slate, white chalk). Increase Contrast gives every text and line role a stronger value. All surfaces are
solid; nothing is translucent, so Reduce Transparency changes nothing.

| Role | Light | Dark | Use |
|---|---|---|---|
| `window` | #E3E8E3 | #1B272B | window background, Settings, guide |
| `slate` | #D6DED9 | #162024 | the desk plan |
| `panel` | #EDF1EC | #223136 | inspector, bottom bar, Settings sections, banners |
| `raised` | #F6F8F4 | #2A3B40 | fields, fingerprint wells, selected segment |
| `chalk` | #18252A | #EEF1EA | primary text, screen outlines |
| `chalk2` | #3A4B50 | #BFCAC5 | secondary text |
| `chalk3` | #4F6166 | #9FADA8 | captions, units, hints |
| `line` | #6E7F7A | #7E8F8A | control outlines (3:1), unconnected screen outlines |
| `hairline` | chalk at 12% | chalk at 12% | separators only (never the only way to see a control) |
| `yellow` | #6E5100 | #F1D27A | doorways, "Pointer here", focus of attention, step numbers |
| `yellowFill` | #8A6600 | #F1D27A | primary buttons, switches on, chosen radio |
| `onYellow` | #F6F8F4 | #162024 | text on a yellow fill |
| `activeWash` | yellowFill at 16% | yellow at 16% | the screen the pointer is on |
| `focus` | #1D5A80 | #9ACDE8 | keyboard focus rings |
| `good` / `bad` | #2D6331 / #9A3324 | #A9D9A1 / #F2A595 | connected / refused, destructive |

## Contrast (WCAG 2.x, measured)

Text against every surface it can sit on (`window`, `panel`, `slate`, `raised`):

| Text | Light (lowest) | Dark (lowest) |
|---|---|---|
| chalk | 11.45 (slate) | 10.24 (raised) |
| chalk2 | 6.65 (slate) | 6.94 (raised) |
| chalk3 | 4.73 (slate) | 5.01 (raised) |
| yellow | 5.39 (slate) | 7.92 (raised) |
| focus | 5.42 (slate) | 6.82 (raised) |
| bad | 5.33 (slate) | 5.89 (raised) |
| good | 5.21 (slate) | 7.30 (raised) |
| onYellow on yellowFill | 4.94 | 11.25 |

Non-text (3:1 needed): `line` lowest 3.07 (light, on slate) and 3.44 (dark, on raised); `yellowFill` 3.85
(light, on slate); `focus` 5.42. Re-measure after any colour change (the script used is in the session log;
any WCAG calculator gives the same numbers).

## Type

Rubik (SIL Open Font License 1.1, bundled variable font `App/Resources/Fonts/Rubik-Variable.ttf`, registered
through `ATSApplicationFontsPath`). No SF in Edgehop's windows. Every size scales with the person's text size
(`Font.custom(_:size:relativeTo:)`).

| Role | Size / weight | Use |
|---|---|---|
| title | 22 semibold | window and guide titles |
| heading | 15 semibold | section headings, banner titles |
| screenName | 14 medium | names on the plan |
| body / bodyStrong | 13 regular / medium | text, control labels |
| caption / captionStrong | 11 regular / medium | hints, units, field labels |
| number | 12 regular, monospaced digits | sizes, addresses, ports |
| fingerprint | 13 medium, monospaced digits | fingerprints, in eight groups of four pairs |

## Space, shape, strokes, motion

Spacing 2, 4, 8, 12, 16, 24, 32. Control height 28. Inspector 288 wide. Radii: controls 7, panels 12, screens on
the plan 0 (exact rectangles). Strokes: chalk outline 2, selected screen 3, doorway 4 dashed 10/7 (butt ends,
locked: 2/6 in `line`), control outline 1.5, focus ring 2.5. Motion: quick 0.12 s ease-out for presses;
settle, a 0.28 s spring with little bounce, for a screen snapping into place and the segment marker; with Reduce
Motion every animation is a 0.1 s fade and the onboarding illustration holds still.

## Controls (`Controls.swift`)

- **Buttons** (`ChalkButtonStyle`): primary is a yellow-chalk fill with `onYellow` text; secondary a 1.5 pt `line`
  outline; destructive a `bad` outline and text; quiet has no outline (icon buttons). Pressed: 82% opacity and a
  wash. Disabled: 45% opacity, and a tooltip says why.
- **Switch** (`ChalkToggleStyle`): 36 × 20 capsule; off is a `line` outline with a chalk knob, on is a yellow fill
  with an `onYellow` knob. VoiceOver reads it as a toggle with On/Off.
- **Segmented** (`ChalkSegmented`): 2 to 4 short choices; the chosen one is a `raised` well with a yellow chalk
  underline that slides.
- **Radio list** (`ChalkRadioGroup`): for choices whose names are too long for a segment (Option keys).
- **Field** (`ChalkField`): `raised` fill, `line` outline; focused: a 2.5 pt `focus` outline.
- **Section** (`ChalkSection`), **FieldRow** (label above, hint below), **StatusBadge** (dot shape and words,
  never colour alone: filled = connected, ring = waiting, warning glyph = refused), **KeyCaps**,
  **FingerprintBlock** (with copy).
- **Banner** and **ApprovalCard**: a `panel` card over the plan with a coloured outline by meaning.

## Glyphs (`Glyphs.swift`)

28 glyphs on a 16-point grid, 1.5 pt round-ended strokes at 16 pt: screen, laptop, plus, minus, lock, unlock,
doorway, shield, shieldOff, key, warning, check, cross, gear, guide, pointer, copy, refresh, power, arrows,
keyboard, clipboard, link, dot, chevron, info. The menu bar icon is a template image of two screens sharing a
dashed doorway; the right screen fills while the pointer is on another computer, the doorway turns solid when
locked, and a dot shows when something needs attention.

## Surfaces and their states

- **Desk plan window**: plan (left), inspector (right, This Mac or the chosen computer), bottom bar (role,
  status, Lock, Setup Guide, Add Computer). States: empty (a card offering Add Computer and the guide),
  populated, connected / waiting / refused per computer, approval card, permission banner with live status,
  error banner (e.g. port in use), secure-input notice, damaged-file notice. Smallest size 820 × 520: small
  tiles keep their status dot and pointer mark beside the name.
- **Setup guide**: numbered steps for Windows or Linux, for either role, with this Mac's addresses, names and
  fingerprint to copy.
- **Settings**: in the app's look, sectioned (General, Pointer, Connection, Approved computers, Permissions).
- **Onboarding**: the Macloving template with `Onboarding.style` (Rubik, the palette, chalk buttons, a working
  mini desk plan as the welcome illustration).
- System-drawn on purpose: the About window (shared Macloving), alerts (turning encryption off, resetting the
  certificate), the menu bar menus.

## Decisions

- 13 Nov 2026, no owner review yet (owner away; see `docs/design-review/`): chalk look as above; Rubik only (no
  second face); light mode as "slate in daylight" rather than forcing dark.
