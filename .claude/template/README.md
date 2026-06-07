# Quorum — Business Team Messaging UI Template

A self-contained, business-grade team messaging UI template (Slack-style, more formal).
This folder is **fully portable** — copy it anywhere and open the `.html` files directly
or serve the folder statically. Its only local dependency (`brand_assets/`) lives inside.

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

## Responsiveness
Fully mobile-friendly. On small screens the dark navigation columns (workspace rail +
channel/DM/settings sidebar) collapse into an **off-canvas drawer** opened by the
hamburger button in the header; side panels (channel details, thread) become **slide-over
drawers** with a dimmed backdrop. On `lg`/`xl` and up the full multi-column layout returns.
A few lines of vanilla JS (`openNav` / `openDetails` / `openThread` / `closeDrawers`) at
the bottom of each app page drive the drawers — no framework required.

## Usage
Open `index.html` in a browser, or serve the folder:

```bash
npx serve quorum    # or any static server
```

All content is in English. Replace copy, names, and `placehold.co` images with your brand.
