---
name: design-system
description: This skill should be used whenever building or modifying any UI in the Slack-clone — ERB views, ViewComponents, Tailwind styling, or porting the existing HTML/CSS template into the app. It defines component conventions, design tokens, and the template-to-ERB workflow including visual verification.
---

# Design system & UI conventions

## Where the source template lives

<!-- TODO(kostek): fill these in once before first UI work -->
- Source HTML/CSS template: `.claude/template`
- Entry pages / key screens in the template: `index.html`
- Tailwind config / token source: `README.md` AND `brand_assets/brand.md`

## Core rules

- Reusable UI is a **ViewComponent** in `app/components/`, never a deep partial.
  One component = one folder: `app/components/message_component.rb` +
  `message_component.html.erb`.
- Style with **Tailwind utility classes**. Do not write bespoke CSS unless the
  template requires something Tailwind cannot express; if so, put it in the
  project stylesheet, not inline `<style>`.
- Interactivity is a **Stimulus controller** (`app/javascript/controllers/`).
  No ad-hoc inline JS. Examples: `mention_controller` (the @-autocomplete
  tooltip), `emoji_picker_controller`, `voice_recorder_controller`.
- Real-time UI updates arrive as **Turbo Stream** broadcasts — render the same
  ViewComponent server-side and stream it. Never duplicate markup in JS.
  
## Pages
| File | View |
|---|---|
| `index.html` | Main channel view (`#general`) — rail, channel sidebar, messages, composer, details panel |
| `channel.html` | Channel `#deals-q2` with an open **thread** panel |
| `dms.html` | Direct messages — conversation list + 1:1 chat |
| `profile.html` | User profile — cover, info, contact, activity |
| `settings.html` | Settings — account, notifications, appearance, danger zone |
| `workspaces.html` | Workspace (group) picker + create/join |
| `login.html` | Sign in (split brand + form) |
| `signup.html` | Create account |

All pages cross-link, so you can click through the whole flow.

## Tech
- Single-file HTML pages, all styles inline.
- [Tailwind CSS via CDN](https://cdn.tailwindcss.com) (no build step).
- Google Fonts: **Sora** (display) + **Hanken Grotesk** (body).
- Placeholder imagery via `placehold.co`. Avatars/logos are easy to swap.

## Design system
Defined per page in the inline `tailwind.config` and `<style>` block, mirrored from
`brand_assets/brand.md` (the source of truth):

- **Mode:** dark graphite navigation + light content.
- **Accent:** emerald `#2E8B6F`.
- **Surfaces (dark):** `#14181C` / `#1C2228` / `#232B33`.
- **Surfaces (light):** `#F6F7F8` / `#FFFFFF`, borders `#E4E8EB`.
- Layered tinted shadows, subtle SVG grain, hover/focus/active states, transform/opacity-only motion.

## Design tokens (fill from the template)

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

## Typography
- **Display / headings:** Sora (Google Fonts) — weights 500/600/700, tracking `-0.02em` on large sizes.
- **Body / UI:** Hanken Grotesk (Google Fonts) — weights 400/500/600, body line-height `1.6`.

## Template → ERB/ViewComponent workflow

When porting a screen from the template:
1. Identify the repeating units (message row, channel list item, member row,
   reaction pill) → each becomes a ViewComponent.
2. Identify the static shell (sidebar, header, room layout) → layout + container
   components.
3. Translate template classes to the project's Tailwind tokens. Do not paste raw
   hex colors when a token exists.
4. Wire interactivity as Stimulus controllers.
5. **Verify visually** (see below) before considering it done.

## Visual verification

After building or changing a screen, verify it renders correctly. Either:
- delegate to the **`visual-qa` subagent** (it drives Playwright MCP), or
- if Playwright MCP is available in the current session, navigate to the page,
  take an accessibility snapshot, then a screenshot, and compare against the
  template screen.

Check both mobile (~390px) and desktop (~1280px). A feature is not done until the
rendered result matches the template and has no console errors.
