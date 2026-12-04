# Plugback

Plug in. Your apps come back. Nothing else moves.

<p align="center">
  <img src="assets/hero.svg" width="760"
       alt="Unplugged, your windows pile up on the MacBook screen. Plug back in, and Plugback returns them to their saved places on the external display — the MacBook's own window never moves." />
</p>

A macOS menu bar utility that restores your target apps' windows to their saved
positions when you reconnect an external screen — and touches nothing else.

Take your MacBook to the office, work on a different monitor, come home and
plug back in — your home layout is scrambled. macOS only remembers the
latest arrangement. Plugback keeps a saved workspace for each combination of
external screens, so returning home and returning to a two-screen office setup
use their own saved window positions. A screen on its own and that same screen
with another attached are separate workspaces.

Auto Save is on by default. Plugback collects changes while you work and saves
the latest valid arrangement when you leave that workspace or quit normally.
Restore always uses the last completed save; changes still waiting to be saved
do not change its source. Auto Save and automatic restore are separate settings.

Status: pre-release. Implementation complete (M1-M5), pending on-device
verification; no signed release yet. Design documents live in
[docs/](docs/) (currently written in Korean).

## Four layouts

Choose a layout in **Settings → Appearance**. **A · Status card** is the default:
restore at the top, with app selection one click away. Colors and light/dark
appearance can be changed independently.

<table>
  <tr><th>A · Status card (default)</th><th>B · Quick list</th></tr>
  <tr>
    <td valign="top"><img src="assets/layout-status.png" width="360" alt="Status card: restore and save at the top, saved profile status, app icons, and a button to manage target apps." /></td>
    <td valign="top"><img src="assets/layout-list.png" width="364" alt="Quick list: top restore controls, app search, and a compact scrollable list of target apps." /></td>
  </tr>
  <tr><th>C · Space browser</th><th>D · Icon board</th></tr>
  <tr>
    <td valign="top"><img src="assets/layout-spaces.png" width="440" alt="Space browser: top restore controls and a sidebar for browsing apps saved in each Space." /></td>
    <td valign="top"><img src="assets/layout-board.png" width="400" alt="Icon board: top restore controls, app search, an excluded-app filter, and a grid of selectable app icons." /></td>
  </tr>
</table>

Native SwiftUI screenshots using a sample profile with 20 apps across three
Spaces, in Sage dark mode. Browsing a Space filters the list; **Restore now**
still restores all target apps. Excluded apps can be included again; stored
app records can also be removed.

Open [the interactive prototype](prototypes/density-directions.html) locally
to compare layouts with 8 or 20 apps, or read the
[design notes](docs/THEME_DIRECTIONS.md).

## Build from source

Runs on macOS 13+. Building needs Xcode 26+ (the project uses Xcode 26 build
settings such as `SWIFT_DEFAULT_ACTOR_ISOLATION`; verified with Xcode 27.2). There is no signed release yet, so building
it yourself is the only way to run it.

```sh
git clone git@github.com:mabyko/plugback.git
cd plugback
xcodebuild -project App/Plugback.xcodeproj -scheme Plugback \
  -configuration Release -derivedDataPath build build
ditto build/Build/Products/Release/Plugback.app /Applications/Plugback.app
open /Applications/Plugback.app
```

On first launch, grant Accessibility permission in System Settings > Privacy &
Security > Accessibility. It is the only permission Plugback asks for, and it
is what lets it read and move windows.

That build is signed to run locally, which is enough to try it out. macOS ties
the Accessibility grant to the app's bundle ID and signature, so an ad-hoc
signature can make you re-approve the permission after a rebuild. (Saved
profiles live in a fixed path under Application Support and survive identity
changes.) To keep a stable identity, add `App/Config/Local.xcconfig` — it is
gitignored, so your identity never lands in a commit:

```
PLUGBACK_BUNDLE_ID = com.example.plugback.<your-handle>
PLUGBACK_BUNDLE_ID[config=Debug] = com.example.plugback.<your-handle>.dev
DEVELOPMENT_TEAM = <your-team-id>
```

Your team ID is in Xcode > Settings > Accounts (a free Apple ID works). Without
this file the build falls back to `forked.plugback.local`; the canonical bundle
ID is deliberately absent from the repo so that no fork can register it by
accident.

Policy tests live in the Swift package; presentation-mapping tests live in
an app-hosted unit test target:

```sh
swift test   # PlugbackKit — engine/controller policy
xcodebuild test -project App/Plugback.xcodeproj -scheme Plugback -destination 'platform=macOS'
```

## Contributing

Issues and pull requests are welcome. A few things worth knowing before you
open one:

- Read [CONTEXT.md](CONTEXT.md) first. It fixes the vocabulary — workspace,
  saved window placement, target app, restore — and the code and docs use those
  words exactly.
- The design documents in [docs/](docs/) are written in Korean and lead the
  implementation. If a change alters intended behavior, update the relevant
  document in the same pull request.
- Scope is a feature, not a limitation. Plugback moves the windows you asked
  for and nothing else; proposals that broaden that default are likely to be
  declined. [docs/BRANDING.md](docs/BRANDING.md) explains the reasoning.
- Commits follow [Conventional Commits](https://www.conventionalcommits.org).

## Open core

Plugback and its core package, PlugbackKit, are open source under the
[MIT License](LICENSE). The makers may also ship separate closed-source paid
apps built on PlugbackKit — and under the MIT terms, so can anyone.
