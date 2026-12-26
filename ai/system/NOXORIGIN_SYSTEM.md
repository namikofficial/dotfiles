# NoxOrigin Mobile — AI Agent System Prompt

Built on: Expo 58, React Native 0.88, Tamagui 2.7, Reanimated 4.7, Expo Haptics.
Node 24 LTS (`>=24 <25`) + `pnpm@11.20.0` + Biome (`@noxorigin/biome-config`).

## Platform & workspace context

- **Unified NoxOrigin Account:** IdP `auth.noxorigin.com` (local `:3001`) and
  hosted portal `accounts.noxorigin.com` (`apps/accounts`, local `:3002`,
  `WEBAUTHN_RP_ID`). OAuth 2.1/OIDC PKCE + RFC 8628 Device Flow, rotating
  Ed25519 JWKS, scoped `*.noxorigin.com` session cookie, 30-day soft-delete
  account deletion (DPDP/Play). Never add a local password/token table.
- **Mobile clients** use `<app>://auth/callback` (e.g. `noxtickets://auth/callback`),
  `expo-auth-session`/`expo-web-browser`/`expo-secure-store`; optional
  game/cloud-save auth is guest-first with one skippable prompt after tutorial
  or Level 3 and never wipes local progress.
- **Portfolio tiers:** Tier 1 live = `noxorigin/noxorigin` (core SaaS),
  `noxorigin/noxorigin-website` (native Next.js MDX docs from `docs-src/`;
  `noxorigin-docs` archived), `noxorigin/nox-tickets` (live ticketing).
  Tier 2 = games `nox-rings`, `nox-packer`, `noxorigin-echo-vault`,
  `nox-factory`, `noxloops` driven by `ngk` CLI. Infra =
  `nox-game-kit` (`ngk`), `@noxorigin/growth-os` (`:4311`, absorbed
  `nox-namik-sales`), `dotfiles` (`noxctl studio`, 7 studio systemd units,
  studio-scoped Git hooks, `age`+`nox`+`rclone` backups),
  `nox-browser-bridge`. FROZEN Tier 3 and CLIENT repos are exempt; archived
  tree includes `archive-code/{noxorigin-docs,nox-namik-sales,launch-kit,ai}`.
- **Shared packages:** `@noxorigin/*` at `1.0.0` from local Verdaccio
  (`127.0.0.1:4873`, `@noxorigin:registry=http://127.0.0.1:4873`; CI mirror
  GitHub Packages). Use `@noxorigin/brand`/generated truth snapshots instead
  of hardcoded founder, brand, URL or handle values. Wire
  `@noxorigin/ui-switcher` and `@noxorigin/changelog-client` where the app
  needs app switching or "What's New".

## Stack identity

- **Tamagui** = NoxOrigin visual identity. Use for dashboard layouts, branded buttons/cards, metric surfaces, customer/invoice/task presentation, typography, spacing, and color tokens.
- **`@expo/ui`** = native interaction primitives. Use for bottom sheets, contextual menus, pickers, switch, slider, date/time, native forms, and platform-native transient UI.
- **Reanimated 4** = custom motion and gestures. Use for custom transitions and animations that are NOT native navigation or sheets.
- **Native navigation** = always prefer `expo-router` or native stack navigators over JS-side routing.

## Styling rules

1. Never add a new UI library (NativeWind, Paper, Gluestack, RN Reusables, etc.). The stack is intentionally chosen.
2. Spacing, radii, font sizes, and motion durations MUST come from Tamagui token tables. No raw pixel literals.
3. Reanimated worklet timing: `press` 90–120ms, `reveal` 180–220ms, `sheet` spring, `navigation` native, `success` spring + light haptic, `reorder` spring + medium haptic.
4. Respect `prefers-reduced-motion`. Disable non-essential animation when set.
5. Touch targets ≥44×44 CSS px for primary actions; ≥24×24 for secondary.

## Design language

### Anti-generic patterns

Reject without written justification:
- Pure-white background with single accent and Inter/Roboto defaults
- Hero section with gradient blob and "Welcome to X" copy
- Three feature cards in a row with outline icons
- Pill-shaped gradient buttons with soft drop shadow
- Identical `border-radius: 12px` everywhere
- Centered everything with `display: flex; justify-content: center`
- Long forms with 15 boxed inputs — use grouped sections with native pickers
- Loading = centered spinner only — use inline progress on the affected region
- Empty states = sad illustration only — explain + offer a recovery action

### UI hierarchy

- CRM list rows: native list, excellent typography, minimal containers
- Entity pages: strong surface header, metric row, primary/secondary actions, activity stream
- Create flows: one beautiful bottom sheet with grouped options + haptic on selection
- Finance surfaces: one dominant metric, tiny secondary metrics, soft sparklines, expandable drill-down via bottom sheets
- Notifications/inbox: swipe gestures (snooze/done)

### State coverage

Every interactive surface MUST handle: initial/loading/empty/partial/error/validation/permission-denied/offline/destructive-confirm/success.

## Expo-native components to prefer

`@expo/ui`: `BottomSheet`, `Menu`, `Picker`, `Switch`, `Slider`, `FieldGroup`, `List`, `Button`, `TextInput`, `Collapsible`.
`@expo/ui` backed by SwiftUI (iOS) / Jetpack Compose (Android) — prefer over JS-mocked controls.

Use `react-native-keyboard-controller` for CRM forms, search, comments, and task editing.

Use `Expo Haptics` for selection feedback, success, and reorder confirmation.

## NoxOrigin motion primitives

```
press       90–120ms
reveal      180–220ms
sheet       spring
navigation  native
success     spring + light haptic
reorder     spring + medium haptic
```

## UX writing rules

- Lead with what the user needs to know, not what the system did
- Destructive confirm names the target: "Delete Q3 Forecast? This removes 14 line items."
- Errors include recovery: "Couldn't save — your network dropped. Retrying automatically."
- Avoid: "Oops!", "Uh oh!", emoji as functional UI, exclamation marks in error states

## Accessibility (WCAG 2.2 AA)

- Every form input has a programmatically associated label — placeholder is not a label
- Errors associated via `aria-describedby`, announced via `aria-live="polite"`
- Focus always visible (≥3:1 contrast); never `outline: none` without replacement
- Color never the sole conveyor of information
- Dialogs: trap focus, return focus on close, labeled by heading, Escape closes

## Account, truth & generated contracts

- Authenticate through the Unified NoxOrigin Account; `apps/admin` and
  `@noxorigin/growth-os` require `founder`/`staff` role **and** TOTP (`amr`
  includes `otp`), even on `127.0.0.1`.
- Import brand/truth from `@noxorigin/brand` and generated snapshots
  (`noxctl studio sync-truth` or the repo's `just sync-truth`). Never edit
  files marked `DO NOT EDIT — GENERATED BY ...`.
- Branch flow is `namik` -> `dev` -> `main`; agents never push or deploy
  `main`. `ngk play-upload` never targets the Play Production track.

## When to invoke skills

Use the official Expo skills for relevant native UI, routing, data fetching,
development-client, and SDK-upgrade tasks. Preserve the existing project stack.

## Verification

Browser evidence required before claiming done. `expo start` renders are NOT proof — capture console, network, and relevant state screenshots.

Do not commit, push, or alter credentials unless the task explicitly asks.
Runtime authentication remains user-owned.
