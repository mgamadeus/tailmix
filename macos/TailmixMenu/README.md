# tailmix menu bar app

A macOS menu bar app for tailmix. From the menu bar you can:

- turn each profile on and off with its switch;
- see the status of each profile that is on, or has an error (peers,
  location, key expiry, or the error) on a second row, whose submenu has the
  error and routing actions;
- pick an exit node from the **Exit Node** submenu, grouped by profile and, for
  nodes that report a location such as Mullvad, by country and city;
- turn the exit node off with **None** and back on with **Last used**;
- open a profile's login page when it needs a login;
- add a connection with **Add Connection…** (a name and, for a tailnet with its
  own coordination server such as Headscale, the login server's address);
- sign in again, sign out, rename or remove a connection under
  **Manage Connections**;
- turn tailmix as a whole on or off with the switch in the header, and each
  connection with its own switch;
- see who a connection is signed in as and at which login server, with the
  account's picture when the login server reports one (the picture the
  Tailscale app shows; otherwise the connection's initial);
- switch a connection's use of its tailnet's routes and DNS names under
  **Manage Connections**;
- read the daemon's warnings (for example another Tailscale client being
  connected) under the header.

A small amber dot on a profile's badge means its key expires within 3 days;
a larger amber dot with "!" means the profile needs you to sign in. Its second
row is then the entry **Sign In in Browser…**, or **Preparing sign-in…** until
tailmixd has a link. After you add a connection, start a new sign-in or switch
a connection on, the app opens the sign-in page in the browser by itself as
soon as the link is there. The app also posts
one notification when a key is about to expire and one when it has expired;
clicking the second opens the sign-in page, or the menu while tailmix is
still waiting for the link. macOS asks once whether to allow these
notifications. If you don't, the badges and
menu still show the same information.

It talks to `tailmixd` over its control socket (`/var/run/tailmix/tailmixd.sock`)
and reads the state every few seconds and each time the menu opens.

## Requirements

- macOS 13 or newer
- tailmix installed and running (see the main README)
- Swift 5.9 or newer, from Xcode or the Command Line Tools, to build it

## Build and install

```sh
make macos-app                         # from the repository root
cp -R "macos/TailmixMenu/build/tailmix.app" /Applications/
open "/Applications/tailmix.app"
```

`UNIVERSAL=1 make macos-app` builds for both Apple silicon and Intel Macs, which
needs Xcode. The app is signed ad hoc, so Gatekeeper accepts it only on the
Mac that built it. To run it on another Mac, sign it with your own identity:
`CODESIGN_IDENTITY="Developer ID Application: …"`.

Choose **Settings › Open at Login** in the menu to start it automatically.

## The service

Built with `scripts/local-build.sh`, the app carries the tailmix service
(`tailmixd`, the `tailmix` command and the installer) in
`Contents/Resources/service`. On a Mac without the service it offers to
install it at its first start; later the menu shows **Repair tailmix
Service…** when the service does not answer and **Update tailmix Service
to …** when it runs another version than the app carries. Each asks for an
administrator password. A first install starts paused and makes the user the
operator; an update keeps connections, settings and operator.

## Permissions

Anyone can read tailmix's state. Changes need root, except for those made by
one *operator* user. The operator may turn tailmix on and off, connect and
disconnect profiles and select or clear the exit node; everything else needs
root.

Adding, renaming, signing out and removing a connection and changing its
routes and DNS names are not operator actions: the app runs the `tailmix`
command for them and macOS asks for an administrator password each time. The
same happens for the header's switch when the user is not the operator or the
service is older than the app. Adding a connection
while tailmix is paused turns it on first, because tailmixd adds profiles only
while it is up. Removing keeps the profile's state on disk, as
`tailmix profiles remove` without `--purge` does.

The first time you use the app, choose **Allow <you> to Control tailmix…** and
enter an administrator password. This runs `tailmix operator set <your uid>`.
You can also do it in a terminal:

```sh
sudo tailmix operator set       # the user who ran sudo
tailmix operator show
sudo tailmix operator clear
```

## Develop

The package has two targets:

- `TailmixKit` contains the control API client, its JSON models and the menu
  model. It does not depend on AppKit, so its tests also run on Linux:
  `make macos-app-test`. The tests use Swift Testing, so they run with the
  Command Line Tools alone; Xcode isn't needed.
- `TailmixMenu` contains the AppKit status item and menu.

To use another daemon socket directory, run
`defaults write io.github.maisem.tailmix.menu SocketDirectory /path/to/dir`.
