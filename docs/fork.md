# This fork: the menu bar app, its releases and its update

`github.com/mgamadeus/tailmix` is a fork of [`maisem/tailmix`](https://github.com/maisem/tailmix). It adds what a
person needs to use tailmix on a Mac without a terminal: a menu bar app that installs the service, adds and
manages connections, is signed and checked by Apple, and updates itself. This page is the whole process — how the
fork is laid out, developed, tested, released and updated, and what has and has not been tried.

**Values of one person or one machine are not on this page**: the signing identity, the notary profile, where its
key is kept, the state of the Mac the releases are built on, who uses the app. They are in `CLAUDE.local.md` in the
repository's root, which git ignores. An agent session started in this folder loads `CLAUDE.md`, this page and that
file. The file exists only where its owner keeps it; on a checkout without it, ask the owner before a release and
write it again with these sections: working with the owner and what needs their word; the signing identity; the
notary credential and where its key is kept; the release command of that Mac; the state of that Mac; who uses the
app and who is told; where the long history is; the history, one line per operation; what is open.

Facts on this page carry the date they were read; when one stops being true, correct the line and its date. Times
are UTC. Three words used below: *Headscale* is the open-source login server one hosts oneself in place of
Tailscale's; *VPN On Demand* is the macOS setting that reconnects a VPN by itself; the *operator* is the one
non-root user who may change tailmix without a password.

## Layout

| Thing | Where |
|---|---|
| Branch `main` | follows upstream's `main`, untouched |
| Branch `app` | the fork; everything on this page. Releases are built from it |
| Remotes | `origin` (this fork), `upstream` (`maisem/tailmix`), `jovobe` and `ryansch` (the two forks the app started from) |
| Service | `cmd/tailmixd` (runs as root, one Tailscale node per connection), `cmd/tailmix` (command line), `controlapi` (the service's API on a Unix socket) |
| App | `macos/TailmixMenu`, a Swift package: `TailmixKit` (no AppKit — models, decisions, the update; its tests also run on Linux) and `TailmixMenu` (AppKit: status item, menu, windows). Its own page: [macos/TailmixMenu/README.md](../macos/TailmixMenu/README.md) |
| Service installer inside the app | `macos/TailmixMenu/Resources/install-service.sh`, which runs `scripts/install.sh` |
| Builds | `scripts/local-build.sh` (this Mac only, ad hoc signature), `scripts/release-macos.sh` (other Macs) |
| Update | of the app: `macos/TailmixMenu/Sources/TailmixKit/AppUpdate.swift`; of the service alone: `update/update.go` |
| On an installed Mac | app `/Applications/tailmix.app`; command `/usr/local/bin/tailmix` (a root-owned link); programs and state under `/Library/Application Support/tailmix`; launchd job `io.github.maisem.tailmixd`; log `/var/log/tailmixd.log`; socket `/var/run/tailmix/tailmixd.sock` |

**Upstream's files and this fork.** [AGENTS.md](../AGENTS.md), [DEVELOPMENT.md](../DEVELOPMENT.md) and
[commit-messages.md](commit-messages.md) still apply, with this to know:

- `AGENTS.md` › "Upstream forks" is about the libraries copied in under `tsnet/`, not about this fork.
- `DEVELOPMENT.md` › "Versioning" describes upstream's releases (a pushed tag, `make release-check`). This fork
  releases as described under "Release" below.
- **Before a commit:** a change of the app → `make macos-app-test`, and look at the preview pictures after a change
  of a view; a change of Go code → `make check` (the table under "Develop" says what it does on macOS);
  documentation only → nothing. Then commit and push to `origin app`.
- **Commit messages** follow the guideline: the directory before the colon, then an imperative verb
  (`macos/TailmixMenu: add …`, `scripts: …`, `docs: …`). The fork's commits of 2026-12-01 used short prefixes
  (`menu:`, `daemon:`, `release:`, `fork:`, `local build:`) and often described the result instead; that is the
  past, not the pattern.
- **Stay on `app` in this folder, and stage files by name.** `main` has neither this page nor the instructions that
  load it, nor the ignore line for `CLAUDE.local.md` (it is also in `.git/info/exclude` of the checkout that builds
  the releases; add it there on a new checkout). No `git add -A`, no `git clean -x`: `dist/` holds the last builds.

## What the fork carries on top of upstream

Upstream `main` was at `ff9e8e3` (`v0.1.22`) when the fork was made, 2026-12-01, and had not moved since.

| From | What |
|---|---|
| `jovobe/menu-bar-app` | an *operator*: one non-root user who may change tailmix without a password; the first menu bar app |
| `ryansch/location-aware-routes` | routes of a profile switched by network location (opt-in per profile; not used by this fork's app flow), key expiry and sign-in in the API, notifications, a redesigned menu, reaction to network changes, the icon |
| This fork, service | the operator manages connections (add with login server and "use routes and names" in one request, rename, remove, restart, sign in, sign out, routes and DNS acceptance, on and off); root-only stay the operator itself, updates, WireGuard profiles, search domains, replacing all routes, a profile's state directory. The service does not start beside another connected Tailscale client (`other_client_connected`, override `?force=1`) and turns itself off when one connects (`offReason: other_client`, checked every three seconds). Status reports account, picture and login server per connection. `GET /v1/profiles/by-name/{name}/devices` lists a connection's other devices with the address this Mac reaches each at. The launchd job starts it with `-auto-update=false` |
| This fork, app | everything in [the app's page](../macos/TailmixMenu/README.md): rows with the state in words and one switch each, a switch for tailmix as a whole, a menu per connection, notices at the top with one button, the Add Connection window, the first-start window, Settings, one icon with four states, the safety check, the built-in service (install, repair, update), the app's own update |
| This fork, release | `scripts/release-macos.sh`: universal app, Developer ID, hardened runtime, notarised; `scripts/install.sh` and `update/update.go` name this fork's releases, because upstream's carry no app |

## What the app is built to

These decide every change. The app's page tells the same from the user's side ("What it is built around").

1. **Nobody types a terminal command** to install, add a tailnet, sign in, manage connections or update. A step
   that is missing in the app is built into the app; it is never handed to a person as a command.
2. **A password once**: for installing and updating the service. Everything else is done by the operator without.
3. **The Mac keeps its internet connection**: no start beside another connected Tailscale client; a check ten
   seconds after turning on that turns tailmix off again when the internet stopped answering; off survives a
   restart.
4. **One switch per thing, the state in words**, and what is in the way sits at the top with the one button that
   fixes it.
5. **Whatever a button inside the menu starts is immediate and silent, or deferred until the menu has closed**
   (`afterMenuCloses`). A prompt or dialog started while the menu tracks events appears under it and takes no key.
6. **Only the installer's root-owned link `/usr/local/bin/tailmix` is ever run as administrator**, never a
   `tailmix` found in a folder the user can write (Homebrew's, for one).
7. **The service logs nothing Tailscale would not log** (upstream's rule): no addresses, names or identities.
8. **An option a tailnet cannot offer stays in the menu**, greyed out, with the reason in the grey line below it
   (`NSMenuItem.subtitle`; before macOS 14.4 a greyed line of its own). A missing option is never just missing.
9. **Every action of a connection's menu says what it does** in the grey line below it (before macOS 14.4 in its
   tooltip, without a line of its own); greyed out, it says why where that is known. The menu is built from
   `ProfileRow.actions` in `TailmixKit`, where every action carries its line, and a test reads every line in every
   state of a connection. A new action goes into that list, not into the app delegate.

## How one Mac is in several tailnets, and what follows

`tailmixd` holds one complete Tailscale node per connection (own sign-in, key and address inside its tailnet) and
one tunnel interface towards macOS. Two tailnets may hand out the same `100.x` address, so tailmix gives every
peer a local address from `100.127.0.0/16` and rewrites packets; the tailnet's DNS names resolve to these.

- **A peer is reached by its tailnet DNS name, not by its tailnet address.** Configuration on the Mac that names a
  `100.64.x` address stops working under tailmix. Addresses behind a subnet router are not rewritten. The local
  address of each peer is in the app, under **Devices** in the connection's menu.
- **Which names tailmix answers is set by each tailnet's login server**, in three kinds of settings: the tailnet's
  own names (its MagicDNS suffix), routed zones (split DNS: a domain and the resolver inside the tailnet that
  answers it, and the reverse-lookup zones of the tailnet's addresses), and resolvers for every other name — as an
  order ("override local DNS") or only as a fallback for a device that has none. With a connection's names in
  use, tailmix takes the first two and is then asked for those zones only (`dns/service_darwin.go`; read in the
  code, not seen on a Mac).
- **Up to `v0.2.0-dev.86` a fallback is taken as an order — every lookup then goes through tailmix.**
  `profile/tsnetengine.go` made a route for every name (`.` in `tailmix dns routes list`, source `default`) from
  the override resolvers and, when there are none, from the fallback resolvers. With that route tailmix's resolver (`100.127.0.53`) is the Mac's
  first DNS server: tailnet names are answered locally, routed zones are asked inside their tailnet, every other
  name goes to the tailnet's resolvers; the network's own DNS server comes second. Tailscale's own client leaves
  other names with the system in that case (`tailscale dns status`: "no resolvers configured, system default will
  be used"). Seen 2026-12-02 on a Mac whose one connection has only fallback resolvers: an ordinary name took
  15 ms through tailmix, 8 ms from the router. A tailmix that cannot answer then takes every name on the Mac with
  it; that is what the safety check guards. **Changed from `v0.2.0-dev.110` on** (released 2026-12-02): a fallback now
  has source `fallback`, is listed and no longer imported; `tailmix dns routes bind --profile <p> .` selects it.
  See "Known limits".
- The same route offered by two tailnets is used by neither until one is pinned (`tailmix routes bind`).
- On and off is kept across a restart of the Mac. `pkill -f tailscaled` does not stop the service (its name is
  `tailmixd`); the way to stop it is the switch in the app's header or `sudo tailmix down`.
- Quitting the Tailscale app is not disconnecting it: in the App Store variant the tunnel belongs to macOS, and
  VPN On Demand may start it again. The service's guard looks at addresses on interfaces, not at the state of the
  VPN service (`scutil --nc status` may say "Connected" for an extension that does nothing).
- The picture in a row is the signed-in account's picture, handed out by the login server with the user.

## Develop

Go as `go.mod` names it (the build fetches the toolchain), Xcode 26 or later for the app, `gh` for releases. The
Command Line Tools alone run `make macos-app-test` but cannot build the app: `build-app.sh` compiles the app icon
with Xcode's `actool`.

**The icons** (set "Bündel", chosen by the fork's owner on 2026-12-13): three lines that run into one node. The app
icon is the Icon Composer document `macos/TailmixMenu/Resources/AppIcon.icon`; `build-app.sh` compiles it with
`xcrun actool` (deployment target = `LSMinimumSystemVersion` of `Info.plist`) into `Assets.car`, named by
`CFBundleIconName`, which macOS 26 and later draw with their own shape and glass, and `AppIcon.icns`, named by
`CFBundleIconFile`, for older systems. A hand-made `.icns` with its own tile, as the app had before, is shown small
on a grey plate since macOS 26. Change the icon in Icon Composer (Xcode › Open Developer Tool), not as pictures.
The menu bar glyph is drawn by code: `BundleGlyph.swift` (the drawing, 16-point box) and `StatusGlyph.swift` (the
four states, the number, the amber dot). Its geometry is that of the app icon; look at the preview's `-icon.png`
after a change.

| To | Run | Note |
|---|---|---|
| Check the Go side | `mkdir -p /tmp/t && TMPDIR=/tmp/t make check` | The tests of `cmd/tailmixd` need a short temporary folder on macOS (a Unix socket path has a length limit); with the default one they fail. Run like this on 2026-12-01: tests of 24 packages, `vet`, `staticcheck`, `govulncheck`, `go mod tidy -diff` and the licence check pass; the last step, `install-test`, checks Linux paths and fails on macOS with and without this fork's changes — the run ends with `Installed tailmix v1.2.3.`, `[install-test] Error 1`, `[check] Error 2`. A failure anywhere before that is new |
| Check the app | `make macos-app-test` | Swift Testing; 156 tests on 2026-12-02 |
| Build for this Mac | `scripts/local-build.sh` | `dist/local/app.noindex/tailmix.app`, ad hoc signature: runs on this Mac only and never updates itself. `.noindex` keeps a second tailmix out of Spotlight. The script deletes `dist/local` first, as the release script deletes `dist/release` |
| See every state of the menu and the windows | `TAILMIX_MENU_PREVIEW=/tmp/p <app>/Contents/MacOS/TailmixMenu` | draws sample states, light and dark, into `/tmp/p-menu.png`, `-windows.png`, `-icon.png`. Look at the pictures after every change of a view |
| See the real menu without clicking | `TAILMIX_MENU_DESCRIBE=1 <app>/Contents/MacOS/TailmixMenu` | reads the running service once, prints the menu with every submenu and the settings, quits. Changes nothing; a second icon shows in the menu bar for the moment it runs. With `TAILMIX_UPDATE_AVAILABLE=v9.9.9` it prints the menu as if that version had been found |
| Point the command, or a test copy of the app, at another service | `TAILMIX_SOCKET_DIR=<dir>` in its environment | The app also has a stored setting, `SocketDirectory` (`defaults write io.github.maisem.tailmix.menu SocketDirectory <dir>`), which wins over the variable — **and the installed app reads the same setting**: on a Mac in use it points the installed app away from its service. Not there. Undo: `defaults delete io.github.maisem.tailmix.menu SocketDirectory` |

`<app>` is `dist/local/app.noindex/tailmix.app` after the local build, `dist/release/app.noindex/tailmix.app` after
a release build.

**A test service beside the installed one** — own socket, no tunnel, turned off, run by a normal user who is its
operator (tried 2026-12-01):

```sh
t=/tmp/tmx; mkdir -p "$t/sock"; printf '{"down":true,"operatorUid":"%s"}\n' "$(id -u)" > "$t/state.json"
go build -o "$t/tailmixd" ./cmd/tailmixd && go build -o "$t/tailmix" ./cmd/tailmix
"$t/tailmixd" -mode socks -state "$t/state.json" -socket-dir "$t/sock" -socks 127.0.0.1:0 -auto-update=false &
TAILMIX_SOCKET_DIR="$t/sock" "$t/tailmix" status                                   # STATE down
curl -s --unix-socket "$t/sock/tailmixd.sock" http://tailmix/v1/status             # the API the app talks to
curl -s -X POST --unix-socket "$t/sock/tailmixd.sock" http://tailmix/v1/up         # a change, as the operator
kill %1; rm -rf "$t"                           # a timer signal does not end it; the termination signal does
```

What the operator may do is answered; a root-only call comes back with 403 `permission_denied`. Beside an installed
service that is on, turning the test service on is refused with `other_client_connected` — the guard working: it
sees the installed service's interface. Whatever needs the test service on is tried on a Mac where nothing else is
connected, or with `POST /v1/up?force=1`; in socks mode that was done once beside live connections (2026-12-01)
without touching them — on a Mac in use, say so first. Changes of the service are tried here before they reach an
installed one.

**On a Mac that is in use.** The Mac that builds is a Mac with live connections.

- Reading is free: `tailmix status`, the log, the preview and describe aids (they end by themselves).
- Never without the word of the Mac's owner, for the installed service and app: `tailmix up` or `down`, a restart
  of the service, replacing `/Applications/tailmix.app`, running the service installer, changing the app's stored
  settings (`defaults write io.github.maisem.tailmix.menu …`). A test service on its own socket is free.
- A copy of the app that stays running is started only from a temporary folder, for seconds, and quit again by its
  process id; it shows as a second icon in the menu bar. Say so afterwards.
- The first run of something that can cut the network does not happen on a work Mac unannounced. The first run of
  this fork did, and the Mac was offline for half an hour (see "What went wrong").

## Versions

`version/VERSION.txt` holds `0.2.0-dev`; a build appends the number of commits since that file last changed:
`v0.2.0-dev.86`. Every commit on `app` raises the number, a documentation commit too. The app's
`CFBundleShortVersionString` allows only numbers (`0.2.0`); the full version is in the app at
`Contents/Resources/service/VERSION`. App and service inside are one version, and the update compares that string.

- A clean semantic-version tag exactly on `HEAD` wins over the count (`DEVELOPMENT.md`). After a release `v0.2.0`
  every later `v0.2.0-dev.N` is *older*: raise `VERSION.txt` first.
- Changing `VERSION.txt` restarts the count. Its numbers must rise then (`0.2.1-dev`, `0.3.0-dev`): `v0.2.0-dev.1`
  is never newer than `v0.2.0-dev.86`, and a channel that sorts before `dev` (`alpha`, `beta`) is older too.
- A plain `go build` cannot count commits and stamps the date instead (`v0.2.0-dev.20261201`), which sorts above
  every release. The build scripts pass the real version (`go run ./cmd/mkversion`); a program built by hand never
  goes into an app or a release.

## Release

A release is public and reaches every installed app within a day. It is published — and taken back — on the word
of the fork's owner for that release. Temporary files (the notes, downloads) go into a temporary folder, not into
the repository.

1. **Before.** The checks for what changed pass ("Before a commit" above); the tree is clean; `HEAD` of `app` is
   pushed. The version (`go run ./cmd/mkversion`) is newer than the newest release — after a merge of upstream or a
   change of `VERSION.txt`, check it.
2. **Build** (one to three minutes; leave the tree alone meanwhile):

   ```sh
   CODESIGN_IDENTITY="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=name scripts/release-macos.sh
   ```

   It builds `tailmix` and `tailmixd` for arm64 and amd64 like the command-line releases, signs each (hardened
   runtime, signed timestamp), packs the two service archives, builds the universal app with both archives inside,
   signs it, submits it to Apple's notary service, waits, attaches the ticket and writes `dist/release/`:
   `tailmix-macos.zip`, `tailmix_darwin_arm64.tar.gz`, `tailmix_darwin_amd64.tar.gz`, `checksums.txt`. On a refusal
   it prints Apple's log and ends with an error. **Without `NOTARY_PROFILE` it ends without an error** and writes a
   zip that is signed but not checked by Apple: other Macs refuse it and installed apps refuse it as an update.
   Never publish that; step 3 shows it. If the build stands still at `codesign`, macOS is asking the Mac's owner
   for the keychain — tell them.
3. **Check the build.**

   ```sh
   app=dist/release/app.noindex/tailmix.app
   spctl --assess --type execute -vv "$app"         # accepted, source=Notarized Developer ID (not "Unnotarized")
   xcrun stapler validate "$app" && codesign --verify --deep --strict "$app"
   lipo -archs "$app/Contents/MacOS/TailmixMenu"    # x86_64 arm64
   cat "$app/Contents/Resources/service/VERSION"    # the version to publish
   TAILMIX_MENU_DESCRIBE=1 "$app/Contents/MacOS/TailmixMenu" | head -20
   ```
4. **Publish.** A normal release: not a draft, not a pre-release — GitHub's `releases/latest` skips those, and the
   tag must be exactly the version inside the app, or the update refuses the download. Always name the repository;
   the checkout has four remotes.

   ```sh
   v=$(cat dist/release/app.noindex/tailmix.app/Contents/Resources/service/VERSION)
   gh release create "$v" --repo mgamadeus/tailmix --target "$(git rev-parse HEAD)" --title "tailmix $v" \
     --notes-file "$notes" dist/release/tailmix-macos.zip dist/release/tailmix_darwin_arm64.tar.gz \
     dist/release/tailmix_darwin_amd64.tar.gz dist/release/checksums.txt      # $notes: a file in a temporary folder
   ```

   Notes: what the app is, what is new, how to install, what the archives are — and what has not been tried. The
   notes of the last release are the pattern (`gh release view --repo mgamadeus/tailmix`).
5. **Check from outside**, without a login:

   ```sh
   curl -s -o /dev/null -w '%{http_code} -> %{redirect_url}\n' https://github.com/mgamadeus/tailmix/releases/latest
   curl -sL -o /tmp/t.zip https://github.com/mgamadeus/tailmix/releases/latest/download/tailmix-macos.zip
   shasum -a 256 /tmp/t.zip; grep tailmix-macos.zip dist/release/checksums.txt      # equal
   ```
6. **Let the update code take it**: a copy of the release before, in a temporary folder, is replaced by the new
   release through the app's own code (run like this on 2026-12-01).

   ```sh
   old=$(mktemp -d); before=v0.2.0-dev.84                                   # the release before this one
   curl -sL -o "$old/t.zip" "https://github.com/mgamadeus/tailmix/releases/download/$before/tailmix-macos.zip"
   ditto -x -k "$old/t.zip" "$old" && rm "$old/t.zip"
   (cd macos/TailmixMenu && TAILMIX_UPDATE_TEST_APP="$old/tailmix.app" swift test --filter replacesAnOlderCopy)
   cat "$old/tailmix.app/Contents/Resources/service/VERSION"; rm -rf "$old"    # the new version
   ```
7. **Afterwards.** `git fetch origin --tags` brings the release's tag into the checkout. Installed apps find the
   release at their next daily look or on "Check Now"; the person clicks "Update tailmix", then "Update Service"
   (password). Nothing is installed without that click. Write the release into the history in `CLAUDE.local.md`
   and tell whoever links to the app.

**The fixed address** `https://github.com/mgamadeus/tailmix/releases/latest/download/tailmix-macos.zip` always
serves the newest app; pages link to it and need no change at a release.

**Taking a release back:** `gh release delete <version> --repo mgamadeus/tailmix --cleanup-tag --yes` makes the one
before the newest again. Macs that already took it keep it — an older version is never offered as newer; the way
forward is a further release.

**The repository's own workflows** are upstream's and ask for upstream's self-hosted runners.
`.github/workflows/release.yml` starts on a pushed `v*` tag and runs GoReleaser; `gh release create` makes such a
tag. `.github/workflows/checks.yml` starts on pull requests, pushes, a schedule and by hand. In this fork no
workflow has ever run (read 2026-12-01). Before workflows are switched on with a runner, decide what a tag is to
start: the release workflow would publish command-line archives beside the app's.

## The update

| Question | Answer |
|---|---|
| Where the app asks | one request to `https://github.com/mgamadeus/tailmix/releases/latest` once a day — at the app's start when the last look is a day old, otherwise when an hourly timer finds the day over — and on "Check Now" in Settings. GitHub answers with a redirect to the newest release's page; the version is read from that address, and only that host and path with a valid version count. GitHub's API would answer the same, but allows one public address 60 requests an hour, and an office shares one address |
| What is newer | versions ordered as releases order them: `v0.2.0-dev.9` < `v0.2.0-dev.84` < `v0.2.0` < `v0.2.1`. Anything that is not a version is never newer |
| What the person sees | a notice at the top of the menu, "tailmix v… is available", with "Update tailmix"; in Settings the row "This app". While a newer app is known, the notice "Update ready" for the service waits: one service update, one password |
| What makes a download trustworthy | the signature, not GitHub: the bundle is intact (all architectures, strict), signed with an Apple Developer ID **of the same team as the running app**, and notarised; its bundle identifier is the app's and the version inside is the one asked for (`AppUpdateInstaller.check`) |
| How it is installed | downloaded and unpacked (`ditto`) into a temporary folder, checked there, put in the place of the running app; the app quits and a small shell line starts it again once the old process is gone. The app belongs to the user: no password |
| When it does not | a copy built locally (ad hoc: no team to compare with) never asks. A copy whose folder is not writable, or that macOS runs from the download without it having been moved, opens the release's page instead |
| The service | follows the app: after the app's update the menu offers "Update Service". The service's own update is off by design (`-auto-update=false` in the launchd job, so app and service stay one version); `tailmix update status` says `ENABLED no`, `STATE unsupported` |

**What would cut installed apps off from updates** — each needs a release that still satisfies the old app first,
or a download by hand:

- another Apple developer team signing the app (a new certificate of the *same* team is fine: the team is compared,
  not the certificate);
- another bundle identifier (today `io.github.maisem.tailmix.menu`, upstream's name space — changing it also loses
  the settings and the login item);
- another name for the archive (`tailmix-macos.zip`) or for the app inside (`tailmix.app`);
- moving or renaming the repository: the address is a constant in `AppUpdate.swift`, and the redirect must land on
  `/mgamadeus/tailmix/releases/tag/<version>`. `update/update.go` and `scripts/install.sh` name the repository too;
- a release marked as draft or pre-release, or a tag that is not the version inside the app;
- a release that is not notarised (built without `NOTARY_PROFILE`);
- a version that does not sort above the installed one (see "Versions");
- moving the version file inside the app (`Contents/Resources/service/VERSION`): the installed app reads the
  download's version there.

**Trying the whole way for real** (done once, 2026-12-01, against the published release): unpack the committed
source into a temporary folder (`git archive HEAD | tar -x -C <tmp>`), patch `checkForUpdate` there to call
`installAppUpdate()` when a version was found (test only, never committed), build with
`CODESIGN_IDENTITY=… SERVICE_ARCHIVE=<a service archive> SERVICE_VERSION=v0.2.0-dev.1 OUTPUT_DIR=<tmp>/app
macos/TailmixMenu/build-app.sh`, start the program, and watch: it finds the release, replaces itself, quits, and
the genuine release runs from the same path a few seconds later. Quit that one by its process id and delete the
folder. The installed app and the service are not touched by it.

`ditto` was given hostile archives on macOS 27.2.1 (2026-12-01) — entries with `..`, an absolute path, a link pointing outside:
nothing landed outside the destination folder, the link cases were refused. Older systems were not tried.

## Signing and Apple's notary service

Needed once per machine that builds releases; the concrete names are in `CLAUDE.local.md`.

| What | How |
|---|---|
| A "Developer ID Application" certificate, its key in the login keychain | Apple Developer Program membership; the certificate is made in the Apple developer account from a request created on the Mac (below). Check: `security find-identity -v -p codesigning` |
| Credentials for the notary service | an App Store Connect API key — a team key with the role Developer is enough — stored once: `xcrun notarytool store-credentials <profile> --key AuthKey_<id>.p8 --key-id <id> --issuer <issuer id>`. Check: `xcrun notarytool history --keychain-profile <profile>` |
| What Apple asks of a build | the hardened runtime and a signed timestamp on the app **and on the four programs inside the two service archives**: the notary service unpacks the archives and checks them. The app uses no entitlements |
| When Apple refuses | `xcrun notarytool log <submission id> --keychain-profile <profile>` names the file and the reason |

The key file of the notary credential and the key of the certificate never go into the repository, a chat or a
command line that is logged.

**Making the certificate** (as done on 2026-12-01; the step in the Apple account is the account holder's, or
theirs to allow):

```sh
openssl genrsa -out key.pem 2048
openssl req -new -key key.pem -out developer-id.certSigningRequest -subj "/CN=<name>/C=<country>"
# Apple developer account › Certificates › + › Developer ID Application: upload the request, download the .cer
openssl x509 -inform der -in developer-id.cer -noout -subject -dates
openssl rsa -in key.pem -traditional -out key-trad.pem     # `security import` refuses the newer key format
security import key-trad.pem -k ~/Library/Keychains/login.keychain-db -t priv -f openssl -T /usr/bin/codesign
security import developer-id.cer -k ~/Library/Keychains/login.keychain-db
security find-identity -v -p codesigning && rm key.pem key-trad.pem     # the key now exists in the keychain only
```

**When a certificate ends** ([Apple: Developer ID certificates](https://developer.apple.com/support/developer-id),
read 2026-12-01):

- *Expired:* apps signed while it was valid keep running and can still be installed; only new builds need a new
  certificate. A new certificate of the same team keeps the update working.
- *Lost with its Mac:* make a new certificate; nothing else changes.
- *Revoked:* apps signed with it can no longer be installed **and no longer start where they are installed**. A
  Developer ID certificate cannot be revoked in the account; Apple revokes it on request, and that is for a stolen
  key, not a lost one. Before asking for it, installed apps need a release signed with the new certificate.

## Taking in upstream

Not done since the fork was made; upstream had not moved by 2026-12-01.

```sh
git fetch upstream main:main      # moves the local main forward without leaving app (tried 2026-12-01: nothing new)
git push origin main
git merge main                    # on app. A merge, never a rebase: the history is published
```

Then: `make check`, `make macos-app-test`, the local build, the test service. One test guards a quiet break —
`cmd/tailmixd/menu_capver_test.go` fails when the capability version the engine speaks differs from the one the
app's Add Connection window sends to a login server (`ConnectionSetup.swift`); raise the Swift constant then. Check
the version the merge produces (step 1 of a release). Upstream released three versions in four weeks before the
fork; each one means reading the difference, and this fork answers for a service that runs as root.

## What has been tried, and what not

As of 2026-12-02, all on one Mac (Apple silicon, macOS 27.2.1).

| Tried | How |
|---|---|
| Add Connection with an own login server, sign-in in the browser | by a person, against a Headscale server |
| Two tailnets connected at the same time | by a person; both rows connected, names of the second resolve through tailmix |
| "Update Service" from the menu (the built-in installer through the administrator prompt) | by a person, with the ad hoc build |
| The released build, installed and in use | 2026-12-02: `v0.2.0-dev.110` downloaded from the release page (checksum compared), put into `/Applications` in the place of an ad hoc build and started; it reads the running service, says it can replace itself and looks for updates |
| The administrator prompt and the service install **in the notarised build** (hardened runtime) | 2026-12-02, by a person: "Update Service" in the released app took the password and installed the service of the same version; connections, names and the device list answered afterwards |
| The update: decision logic, signature check on real apps, the whole way in a temporary folder | unit tests, and the runs described above |
| The service's guards and the operator's rights | Go tests and a test service |
| The per-zone DNS mode with a released service, before any new code ran | 2026-12-02, with the recorder: 4½ minutes, no name failed that did not fail before; back with one command ([dns-default-route-plan.md](dns-default-route-plan.md) › "What the test showed") |
| The DNS change, the device list and the lines under the actions, in a real service and a real menu | 2026-12-02, the ad hoc build `v0.2.0-dev.108`, the service updated by a person through "Update Service": read afterwards and watched with the recorder across a sleep and a wake on another network; the menu read as text (`TAILMIX_MENU_DESCRIBE`) |
| The look of a connection's menu with a grey line under every action | 2026-12-02, by a person, with the ad hoc build: every line is there and readable; the two longest ("Sign In Again…", "Remove…") wrap onto a second line |

| Not tried by anyone | |
|---|---|
| The first-start window on a Mac without the service | |
| A second Mac; an Intel Mac; macOS 13 to 26; a user without administrator rights | |
| The Gatekeeper dialog of a download in a browser | |
| The click on "Update tailmix" in the real menu; the replacement inside `/Applications` | the test copy lay in a temporary folder and was patched to act as if clicked |
| "Disconnect Tailscale and Turn On" against a really connected Tailscale app; a real outage that triggers the safety check | |
| Turning one of two connections off; overlapping routes of two tailnets; a peer in the second tailnet | |
| Taking in upstream; putting the signing identity and the notary profile on a second Mac | |
| A click on "Look Up Everything Through This Tailnet" or on a device's "Copy Name" / "Copy Address"; how an open **Devices** submenu takes the list when the answer arrives | the menu was read as text, and a connection's menu was looked at by a person |
| An override (resolvers ordered for every name) from a real tailnet | tests only |

## Known limits

- The script that runs as root (`install-service.sh`) lies in the app bundle, which the user can write — as with
  every app that installs a helper through the administrator prompt. A signed installer package would close it.
- The bundle identifier is upstream's name space.
- Release builds run on one Mac, by hand; nothing builds on GitHub. The certificate's key exists on that Mac only.
- There is no app for Windows or Linux.
- `scripts/install_test.sh` fails on macOS (it expects Linux paths).
- An exit node — all traffic through one connection — has not been used from this fork: no tailnet at hand offers
  one. The service's and the app's tests cover choosing one, its routes and its lookups, and the item in every
  connection's menu ("Send All Traffic Through This Tailnet") in each of its states; on a real menu only the
  greyed-out state has been seen, and that as text (`TAILMIX_MENU_DESCRIBE`), not as a picture.
  [dns-default-route-plan.md](dns-default-route-plan.md) says how real traffic through one can be tried, and what
  the DNS change does for it.
- A tailnet's fallback resolvers become the resolver for every name on the Mac ("How one Mac is in several
  tailnets") in every release up to `v0.2.0-dev.86`. The fix is **released as `v0.2.0-dev.110` (2026-12-02)**,
  after a trial on one Mac: [dns-default-route-plan.md](dns-default-route-plan.md) — a fallback is no longer
  imported, an override still is, and one menu item per connection ("Look Up Everything Through This Tailnet")
  sets the choice. On that Mac the item was read as text in the real menu; nobody has clicked it.
- **Up to `v0.2.0-dev.110` the device's name in a tailnet follows the system's host name at the service's start.**
  tailmix set none, and on a Mac without a fixed host name (`scutil --get HostName`: not set) the system's name
  depends on the network it is in. Seen twice on 2026-12-02: at one restart of the service the device was renamed
  to the Mac's local host name in every tailnet, at the next, in another network (`hostname`: `Mac.localdomain`),
  back to `mac`; each time the name before stopped resolving for the other devices. **Changed in
  `v0.2.0-dev.115` (released 2026-12-17):** on macOS the service reads the set host name, else the local host name
  (`scutil --get LocalHostName`, which did not change between the networks), once at its start, and every
  connection reports that one (`cmd/tailmixd/devicename_darwin.go`; a node against Tailscale's test login server
  reports the name it is given). A hostname set for one connection (`tailmix ts -p <profile> set --hostname`)
  still wins. With the update a device whose name came from the network is renamed once more, then keeps it.
  Read on 2026-12-17 on the Mac that builds: its service, started by launchd, runs `v0.2.0-dev.114` (which has
  the change) and both connections report the local host name; a rename across networks was not watched.
- The list under **Devices** and the grey lines under a connection's actions are built on the branch and covered
  by tests of the service's answer and of what the menu holds; on one Mac they were read as text in the real menu
  (2026-12-02), **not looked at**. Tests do
  not show how the open menu takes the list when the answer arrives (the **Devices** submenu is filled in place),
  nor how wide the longest lines make a connection's menu. A service from before the list answers "not found", so
  the row is greyed out until the service is updated.
- GitHub shows the default branch, `main`: the fork's front page is upstream's README without the app. The main
  README on `app` says at its top what the fork adds; below that it is upstream's and describes the command line
  and upstream's installer, which installs upstream's release without the app.

## What went wrong, and what it taught

| When | What happened | What follows |
|---|---|---|
| 2026-12-01 | The first run of the fork was on a work Mac. After the first connection was added the Mac had no internet for about half an hour, also after a restart. The person had quit the Tailscale app instead of disconnecting it; the cause was not proven — most likely both clients were on at once. A second attempt with the Tailscale tunnel disconnected worked | The guards of rule 3 were built because of it: no start beside another client, turning off when one connects, the safety check, off surviving a restart. And the rules under "On a Mac that is in use" |
| 2026-12-01 | A person was handed two `sudo` commands to finish adding a connection | Rule 1 |
| 2026-12-01 | "Update Service" pressed in the menu: the password prompt appeared under the open menu and took no key | Rule 5 |
| 2026-12-01 | The Add Connection window asked a login server with capability version 100; Headscale refuses below 113 and the window would have called the address "no login server". The check had been tested against the request format only, never against a server | The app sends the engine's version, and a Go test keeps the two equal |
| 2026-12-01 | An earlier app ran the first `tailmix` it found in `/usr/local/bin` or Homebrew's folder as administrator | Rule 6 |
