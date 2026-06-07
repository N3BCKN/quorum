# Quorum — Brand & Design Tokens

Source of truth for every page in this template. Copy these tokens verbatim.

## Product
- **Name:** Quorum
- **Voice:** business-grade, serious, institutional. More formal than Slack.
- **Logo:** `quorum-logo.svg` (mark + wordmark), `quorum-mark.svg` (mark only).

## Typography
- **Display / headings:** Sora (Google Fonts) — weights 500/600/700, tracking `-0.02em` on large sizes.
- **Body / UI:** Hanken Grotesk (Google Fonts) — weights 400/500/600, body line-height `1.6`.

```html
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Hanken+Grotesk:wght@400;500;600;700&family=Sora:wght@500;600;700&display=swap" rel="stylesheet">
```

## Color tokens
| Token | Hex | Use |
|---|---|---|
| `--ink` | `#14181C` | nav rail / sidebar base (graphite) |
| `--ink-2` | `#1C2228` | elevated dark surface |
| `--ink-3` | `#232B33` | dark hover / active |
| `--border-dark` | `#2A323B` | dividers on dark |
| `--bg` | `#F6F7F8` | light content background |
| `--surface` | `#FFFFFF` | cards / panels |
| `--surface-2` | `#FBFCFC` | subtle raised light surface |
| `--border` | `#E4E8EB` | dividers on light |
| `--accent` | `#2E8B6F` | emerald — primary accent |
| `--accent-hover` | `#36A383` | accent hover |
| `--accent-tint` | `#E7F2EE` | accent background wash |
| `--text` | `#171C22` | primary text on light |
| `--text-2` | `#5C6671` | secondary text on light |
| `--text-dark` | `#ECEFF1` | primary text on dark |
| `--text-dark-2` | `#9AA5AE` | secondary text on dark |
| `--online` | `#2E8B6F` | presence: active |
| `--away` | `#D9A441` | presence: away |
| `--dnd` | `#C2564B` | presence: do not disturb |

## Rules (from CLAUDE.md + frontend-design skill)
- No default Tailwind palette as brand color. No `transition-all`. Animate only `transform`/`opacity`.
- Layered, color-tinted, low-opacity shadows (graphite-tinted). No flat `shadow-md`.
- Every clickable element: hover + focus-visible + active states.
- Depth via layering: base → elevated → floating. Subtle SVG grain + layered radial gradients.
- Spacing scale (px): 4 / 8 / 12 / 16 / 20 / 24 / 32 / 48.
- Radii: sm 8, md 12, lg 16, pill 999.
