# tailmix menu bar app

A macOS menu bar app for tailmix. Installing, adding a tailnet, signing in
and managing connections all happen in the app; none of it needs a terminal.

## What it is built around

1. **One switch per thing.** The switch in the header turns tailmix as a whole
   on or off, the switch in a row one connection. A click on a row opens the
   connection's own menu and never switches it.
2. **The state in words.** A row's second line starts with the state:
   `Connected · vpn.example.com`, `Off · Tailscale`, `Sign-in needed`.
3. **What is in the way sits at the top**, in one sentence, with the one
   button that fixes it: the service needs installing, repairing or updating,
   another Tailscale client is connected, tailmix turned itself off.
4. **The Mac keeps its internet connection.** tailmix does not turn on beside
   another connected Tailscale client and turns itself off when one connects.
   Ten seconds after tailmix or a connection is turned on, the app asks
   whether the internet still answers; if it answered before and does not
   now, tailmix is turned off again, and off survives a restart. The same
   check follows a switch of **Look Up Everything Through This Tailnet** in
   either direction, and every install or update of the service.
5. **A password once.** Installing and updating the service ask for the Mac's
   password. Everything else is done by the user who set tailmix up (the
   *operator*), without one.
6. **An option that cannot be used stays in the menu and says why.** It is
   greyed out, with the reason in the grey line below it — a tailnet without
   an exit node says so instead of hiding the option.
7. **Every action says what it does.** In a connection's menu each action has
   a grey line below it, so **Sign Out…** and **Remove…** can be told apart
   before either is clicked.

## The menu

- The header: `tailmix`, how many connections are on, and the switch for all
  of them.
- One row per connection: the account's picture (the one the Tailscale app
  shows; otherwise the connection's initial), its name, its state, and its
  switch. A connection that waits for a sign-in shows a **Sign In** button in
  place of the switch; once the browser is open the row reads `Waiting for
  sign-in in your browser…` with **Open Again**.
- A connection's own menu (point at the row, or press Return on it): who is
  signed in where, this Mac's name and address in that tailnet, the other
  devices, **Use This Tailnet’s Routes**, **Use This Tailnet’s Names**,
  **Look Up Everything Through This Tailnet**,
  **Send All Traffic Through This Tailnet**, **Sign In Again…**,
  **Sign Out…**, **Rename…**, **Remove…**, and the location actions of a
  profile that uses location. **Turn On / Turn Off** is there again for the
  keyboard.
- Each of these actions has a grey line below it that says what a click
  does:
  - **Turn Off** — `Disconnects this tailnet. You stay signed in`; **Turn
    On** — `Connects this tailnet. Opens the sign-in page if it is not
    signed in`.
  - **Use This Tailnet’s Routes** — `Reach the networks behind its
    devices`; **Use This Tailnet’s Names** — `Its device names resolve on
    this Mac`. The two items after them say what is in effect, see below.
  - **Sign In Again…** — `Opens the sign-in page again, to renew the sign-in
    or use another account`; **Sign Out…** — `Ends your sign-in. The
    connection stays in this list`. Both need the connection to be on; off,
    they are greyed out and say `Turn this connection on to use this`.
  - **Rename…** — `Changes the name shown here. Sign-in and settings stay`;
    **Remove…** — `Takes it off this list. The sign-in stays on this Mac;
    sign out first to forget it`.
  - The location actions: **Use … routes now** and **Skip … routes now** —
    `Ignores the location until it changes: its routes and names are used
    as set below` or `… stay unused`; **This network is home** — `Remembers
    this network as home. At home, its routes and names are not used`;
    **Forget this network** — `This network is no longer home, so its routes
    and names are used here`; **Return to automatic** — `Ends the override:
    home or away decides again whether routes and names are used`.

  While tailmix is off every action is greyed out; the menu says so once at
  its top and the lines stay. Before macOS 14.4 a menu item has no such
  line: the words are the item's tooltip.
- **Devices** says how many other devices the tailnet has and lists them in
  its submenu: each with its short name and, in the grey line below, the
  address this Mac reaches it at, `online` or `offline`, and `offers an exit
  node` where it does. A device's own submenu has **Copy Name** (the full
  name) and **Copy Address**. Online devices come first, then by name; after
  50 a last line says how many more there are. The address is the one
  tailmix gives the device on this Mac, the one its name resolves to here,
  not its address inside the tailnet; a device that has none yet says `no
  address yet`. The list is read when the connection's menu opens and shows
  what was read last until the answer is there. A service that is older
  than this list leaves the row greyed out: `Update the service to see
  them`.
- **Look Up Everything Through This Tailnet** decides who answers the names
  that belong to no tailnet. A tailnet is asked for its own names and for
  the domains its admin routes to it; every other name stays with the DNS
  server of the network the Mac is in. This item hands those names to one
  tailnet's DNS servers instead. The checkmark is the choice, the grey line
  below says what is in effect:
  - A tailnet that names DNS servers only as a fallback: off, `Off: your
    network’s own DNS answers other names`. A click turns it on (`This
    tailnet’s DNS servers answer all other names`), a second click off.
  - A tailnet whose admin ordered its DNS servers for every name: on, and
    not to be switched: `Set by this tailnet’s admin`.
  - Another connection has it, by choice or by its admin's order: off, the
    line names that connection, and a click moves it here — one connection
    answers other names. Two tailnets whose admins both order it are used by
    neither until one is chosen: `Undecided between this tailnet and work`.
  - A choice whose connection is off or still connecting stays checked,
    says `Waiting` with the reason, and can be taken back. While it waits,
    no tailnet answers other names.
  - Greyed out, with the reason, when it cannot be used: `This tailnet names
    no DNS servers for other names, so this is not available` (also every
    WireGuard connection); the tailnet's names are not in use, or are
    switched off where the Mac is now; the connection is not connected;
    tailmix is off; or the service is older than `v0.2.0-dev.96`, which
    cannot tell a fallback from an order (`Update the service to use this`).

  On the command line the choice is `tailmix dns routes bind --profile
  <name> .` and `tailmix dns routes unbind .`.
- **Send All Traffic Through This Tailnet** is the exit node, per connection:
  a click sends everything through the tailnet's exit node, a second click
  stops that. The grey line below says where the traffic goes. A tailnet with
  several exit nodes opens the choice, with **Off** first. When another
  connection has it, the line names that connection, and a click moves it
  here — only one connection can carry all traffic. A tailnet without an exit
  node keeps the item, greyed out: `This tailnet has no exit node, so this is
  not available`.
- **Add Connection…** opens one window: *Tailscale* or *My own server* (the
  address of a Headscale or other login server), and a name that is filled in
  from the server. The server has to answer as a login server before anything
  is created. Then the sign-in page opens in the browser; the window waits
  and closes by itself when the connection is on. Cancelling takes the
  unfinished connection away again.
- **Exit Node**, grouped by profile and, for nodes that report a location, by
  country and city; **None** turns it off, **Last used** back on. The row is
  there once a connection offers an exit node; it shows the same choice as
  the items in the connections' menus, in one place.
- **Settings…** is a window: open at login, one badge per connection in the
  menu bar instead of the single icon, sign-in notifications, the safety
  check, the state of the service, and who manages connections.

With no connection yet the menu shows what a connection is and one button.
At the very first start a window leads through three steps: install the
service, disconnect another Tailscale client if one is connected, add the
first connection.

The menu bar icon is three lines that run into one node. Its four states differ
in shape: thin lines short of a hollow ring, pale, while nothing is connected;
solid lines into a solid node when a connection is on; with the number from two
connections; and with an amber dot when a connection needs a sign-in or has a
problem.

The app posts one notification when a key is about to expire and one when it
has expired; clicking the second opens the sign-in page. macOS asks once
whether to allow these notifications.

It talks to `tailmixd` over its control socket (`/var/run/tailmix/tailmixd.sock`)
and reads the state every few seconds and each time the menu opens, and a
connection's devices each time that connection's menu opens.

## Requirements

- macOS 13 or newer
- the tailmix service: an app from a release or from `scripts/local-build.sh` carries it and installs it at
  its first start; an app built with `make macos-app` alone does not (install the service as the main README says)
- Xcode 26 or newer to build it (Swift, and `actool` for the app icon in
  `Resources/AppIcon.icon`, an Icon Composer document); the tests need only the
  Command Line Tools

## Build and install

```sh
make macos-app                         # from the repository root
cp -R "macos/TailmixMenu/build/tailmix.app" /Applications/
open "/Applications/tailmix.app"
```

`UNIVERSAL=1 make macos-app` builds for both Apple silicon and Intel Macs, which
needs Xcode. The app is signed ad hoc, so Gatekeeper accepts it only on the
Mac that built it.

For other Macs, `scripts/release-macos.sh` builds the app for both
architectures with the service inside, signs it and the service with your
"Developer ID Application" identity (hardened runtime, signed timestamp) and
has Apple's notary service check it:

```sh
CODESIGN_IDENTITY="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=name scripts/release-macos.sh
```

`NOTARY_PROFILE` names credentials stored once with
`xcrun notarytool store-credentials`. The result is
`dist/release/tailmix-macos.zip`: unpack it, move `tailmix.app` to
Applications and open it. Every step of a release, and what has
to be checked before and after: [docs/fork.md](../../docs/fork.md). The newest release is always at
<https://github.com/mgamadeus/tailmix/releases/latest/download/tailmix-macos.zip>.

Tick **Open tailmix at login** in **Settings…** to start it automatically.

## The service

Built with `scripts/local-build.sh`, the app carries the tailmix service
(`tailmixd`, the `tailmix` command and the installer) in
`Contents/Resources/service`. On a Mac without the service the first-start
window installs it; later a notice at the top of the menu offers **Repair
Service** when the service does not answer and **Update Service** when it
runs another version than the app carries. Each asks for the Mac's password.
A first install starts turned off and makes the user the operator; an update
keeps connections, settings and operator. Each is followed by the check of
rule 4: the internet is asked before the password prompt, which can take up
to four seconds when nothing answers, and again ten seconds after the
install.

## Updates

The app looks for a newer release of this fork on GitHub once a day: one
request to `github.com/mgamadeus/tailmix/releases/latest`. **Settings…** shows
the version and has **Check Now**. When there is a newer release, a notice at
the top of the menu offers **Update tailmix**: the app downloads the release,
takes it only if the same developer team signed it as the running app and
Apple's notary service has checked it, puts it in its own place and starts
again. Connections stay on; the menu then offers **Update Service** as above.
While a newer app is known the menu offers only the app's update, so the
service is updated once.

A copy built on this Mac (ad hoc signature) does not look for releases. A copy
that cannot replace itself, because it belongs to another user or was started
from the download without being moved, opens the release's page instead.

## Permissions

Anyone can read tailmix's state. Changes need root, except for those made by
one *operator* user, who manages their own connections: turning tailmix on
and off; adding, renaming, removing, connecting and disconnecting a profile;
starting a sign-in and signing out; choosing whether a profile's routes and
DNS names are used, and which profile looks up every other name; selecting
the exit node; the location actions. Root-only
stay: who the operator is, updates of tailmix itself, WireGuard profiles,
search domains, replacing all routes at once and where a profile's state
lives on disk.

A user who is not the operator sees a notice with **Allow <you>…**, which
runs `tailmix operator set <your uid>` behind the Mac's password prompt.
Adding a connection while tailmix is off turns it on first, because tailmixd
adds profiles only while it is on. Removing keeps the profile's state on
disk, as `tailmix profiles remove` without `--purge` does. A connection that
was chosen to look up everything loses that choice first: tailmixd keeps
such a binding for a profile that is gone, where it keeps every other
tailnet's DNS servers from answering other names and applies again to a
connection added later under the same name.

## Another Tailscale client

Two Tailscale clients that are connected at the same time fight over routes
and DNS. tailmixd reports the interfaces of another connected client in its
status (`otherClients`), refuses to turn on beside one
(`other_client_connected`) and turns itself off when one connects
(`offReason: other_client`). The app then shows **Tailscale is connected**
with **Disconnect Tailscale and Turn On**, which runs `tailscale down` of the
Tailscale installation it finds and waits until the client is gone. Only when
that fails does it offer **Turn On Anyway** (`POST /v1/up?force=1`).

A Tailscale app whose VPN service macOS shows as connected while the app
itself is stopped (VPN On Demand does that) holds no addresses and is not in
the way; tailmixd goes by addresses, not by the VPN service's state.

## Develop

The package has two targets:

- `TailmixKit` contains the control API client, its JSON models and the menu
  model. It does not depend on AppKit, so its tests also run on Linux:
  `make macos-app-test`. The tests use Swift Testing, so they run with the
  Command Line Tools alone; Xcode isn't needed.
- `TailmixMenu` contains the AppKit status item and menu.

To use another daemon socket directory, run
`defaults write io.github.maisem.tailmix.menu SocketDirectory /path/to/dir`.

Two aids for working on the app without clicking through it:

- `TAILMIX_MENU_PREVIEW=/tmp/preview <app>/Contents/MacOS/TailmixMenu` draws
  the menu's states, the three windows and the menu bar icon with sample
  connections into `/tmp/preview-menu.png`, `-windows.png` and `-icon.png`.
- `TAILMIX_MENU_DESCRIBE=1 <app>/Contents/MacOS/TailmixMenu` reads the service
  once and prints the menu it would show, with every submenu, and quits.
