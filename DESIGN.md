# Smroute — Blue Lane design system

## Discovery

Smroute is a map-first ride-booking and carpool app on Flutter. Riders book private
and shared rides, follow a live route, pay, and review their trips; drivers apply,
accept a carpool run, and work through a sequence of stops. The primary rider action
is **getting from pickup to drop-off with confidence**; the primary driver action is
**advancing the correct stop at the correct time**.

Positioning: practical, calm, and legible at a glance on a moving phone. It is not a
luxury concierge service, an entertainment product, or a generic startup dashboard.

Approved direction: **B · Blue Lane** — map-first hierarchy, cool blue surfaces,
compact booking sheet. The user also asked for typography and icons different from
the preview and the old Uber-inspired theme.

Brand adjectives: **precise · assured · legible · human**. Essence: **a clear route,
calmly explained**.

External grounding (adapted, not copied): Uber's ride flow establishes upfront
pricing, pickup confirmation and driver verification [source](https://www.uber.com/us/en/ride/how-it-works/);
Bolt groups ride types around a single pickup/drop-off decision [source](https://bolt.eu/en/rides/);
Transit GO demonstrates stop-by-stop guidance, a minimizable live view, and
shareable trip progress [source](https://help.transitapp.com/article/549-how-to-use-go).
Mobbin's screen library was unavailable (paid plan), so no Mobbin assets were used.

## Aesthetic commitment

A cool, map-led instrument: deep navy ink, a pale blue paper field, one confident
electric-blue action colour, and a warm amber reserved for live trip state. Content
is organized by its job — map, then current decision, then what happens next — not
by a uniform stack of rounded cards.

The signature move is the **shared route spine**: pickup uses a ring, shared stops
use numbered circles, and drop-off uses a square marker; the same markers and
ordering appear on the map and in every trip timeline. A thin connector makes the
vehicle's progress readable without relying on colour alone.

Type is **IBM Plex Sans** for body and interface text, with **IBM Plex Mono** only
for ETAs, fares, vehicle plates, and stop numbers. Plex has a quiet, engineered
character that differs from both the old Inter theme and the usual geometric
startup sans. Icons are **Lucide** with a consistent 1.75–2px optical stroke and
one semantic set across rider and driver screens. Phosphor was the first choice
but its Flutter package cannot compile on this project's Flutter 3.44 / Dart 3.12
toolchain (it extends the now-final `IconData` class), so Lucide Flutter (MIT)
is the compatible equivalent.

## Tokens

| Role | Token | Light | Dark |
| --- | --- | --- | --- |
| Canvas | `bg` | `#F2F5FB` | `#0E1729` |
| Surface | `surface` | `#FFFFFF` | `#17233B` |
| Nested surface | `surfaceAlt` | `#E8EEF8` | `#1F2D48` |
| Ink | `textPrimary` | `#111D3A` | `#F3F7FF` |
| Secondary text | `textSecondary` | `#465675` | `#B4C4DE` |
| Border | `border` | `#CBD5E6` | `#33456A` |
| Action | `action` | `#213BB3` | `#7E9DFF` |
| Action text | `onAction` | `#FFFFFF` | `#0E1729` |
| Live route | `route` | `#2A48C7` | `#8FA9FF` |
| Warm live accent | `signal` | `#C66A16` | `#F5AF58` |
| Success | `success` | `#187D54` | `#6BDCA8` |
| Warning | `warning` | `#A35A0B` | `#F2B35C` |
| Error | `error` | `#B3261E` | `#FF8A80` |

Spacing base: 4px. Scale: 4, 8, 12, 16, 20, 24, 32, 48.
Radii: **8px** for controls and rows, **16px** for the booking sheet and panels.
Elevation: a single low, directional sheet shadow; hairline borders do the rest.
Type scale (1.20 ratio, 14px base): 14 / 17 / 20 / 24 / 29 / 35 / 42.
Numbers use tabular figures; large amounts use Plex Mono at 600.

## Craft rules

- Layout: map occupies the visual first fold; the booking panel is compact, with a
  clear grip and no opaque full-screen takeover. Dense driver screens use columns
  and rows, not decorative cards.
- Components: every primary action has a distinct filled style; secondary actions
  are outlined or text-only. Selected states use weight and a marker, not colour
  alone. Empty, loading, error, and success states keep a recoverable action.
- Motion: 120ms press feedback, 180ms state swaps, 260ms page transitions,
  ease-out only; respect reduced motion.
- Icons: Lucide. Active navigation has a text label and underline in addition
  to its colour; the navigation controls expose semantic labels.
- Imagery: no stock photography or AI illustration. Maps, markers, and typography
  carry the visual identity.
- Accessibility: minimum 48px touch targets, visible focus, WCAG AA text contrast,
  semantics for live status, and layouts that remain usable at large text sizes.
- The approved light theme is the current app theme. A separate dark theme is
  not yet implemented. The existing map tile sources remain dark.

## Change log

- 2026-12-01 — Initial Blue Lane system approved by the user; rider, driver, and
  shared-route patterns adapted from the sources above.
