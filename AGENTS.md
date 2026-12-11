# Pulser

An iPhone notification app for Nitin's self-hosted ntfy server, with a relay inside HomeLabber that sends to Apple directly
(no ntfy.sh, no Google). "Pulser" is a working name: it lives in one file and must stay easy to change.

**Status (2026-12-10): planning is done, nothing is built.** This folder is not a git repository yet; creating it on the forge
is the first work package.

**Reachability:** since 2026-12-10 the ntfy server (`ntfy.nateshome.net`) is internal-only, like HomeLabber: both answer only on
the home LAN and over Tailscale. Away from home the phone gets its alerts through Apple and nothing else (`docs/PLAN.md` section 3).
Do not re-publish either address; that is Nitin's decision.

## Read first

1. `docs/PLAN.md`: decisions, specifications, work packages in order, gates. Execute it one package at a time.
2. `docs/research/marquee-ios.md`: how an iPhone app is built here with no Mac (CI, tests, screenshots, house rules).
3. `docs/research/ntfy-ios.md`: what is ported from ntfy's app and how ntfy's server behaves.
4. The other files in `docs/research/` when a work package names them.

## What is here now

| Path | What |
|---|---|
| `docs/PLAN.md` | the plan |
| `docs/research/` | seven evidence files behind the plan (read-only reference) |
| `docs/design/mocks/` | the approved look: dark and light boards, a four-theme strip, icon options |
| `docs/design/helmarr-reference/` | two screenshots of the app whose backdrop and cards Nitin likes |
| `Design/AppIcon/*.svg` | three icon concepts; **Nitin chose Beacon** (`icon-beacon.svg`) |
| `Resources/themes.json` | the 40 themes Nitin chose (20 dark, 20 light, popular palettes); passes `tools/check_themes.py` |
| `tools/check_themes.py`, `tools/build_themes.py` | contrast gate and the builder that produced the draft |
| `tools/mock/` | generator for the mock boards (static HTML rendered with headless Chromium) |

## Rules

- Follow `docs/PLAN.md` section 0. Keep `docs/HANDOFF.md` current once work starts.
- No Mac exists: every iOS compile is a CI run. Batch changes, read the whole failure, fix everything, push once.
- Decisions go in `Packages/InboxCore` as pure functions with a Linux test; views and the extension only perform effects.
- No raw colours, sizes or the brand name in views or code: theme roles, tokens and `Config/Brand.xcconfig` only.
- Nothing secret in the repo, logs, docs or memory: no tokens, keys or message text.
- Anything about real pushes, Focus, buttons, sound or frame rate is proven on Nitin's phone and recorded in
  `docs/DEVICE-TEST.md`; never claimed from CI.
- Signed device builds, HomeLabber releases and changes to the ntfy server each need Nitin's OK at the time.
- A change to how something works is finished only when the docs listed in `docs/PLAN.md` section 12 say so.
- **Batch everything (Nitin's standing wish: efficient token use).** Read what a work package needs in one pass, make all its
  edits together, run its checks once at the end, and push once. Ask Nitin grouped questions in one form, not one at a time
  (steps he must perform himself are still given one action at a time). Report once per work package, briefly.
