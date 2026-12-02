# Plan: a tailnet answers its own names, not every name

Status: **plan after review**, 2026-12-02 — challenged by three independent reviewers (two Claude models and one
model of another vendor), every finding checked at the code or on the Mac before it was taken in ("What the review
changed" at the end). **Built 2026-12-02, in the repository only:** the service's part — the source `fallback`
and the import that skips it, H1, H3, H4, the tests of steps 1–5 and the in-process half of step 7 — and the
app's part: the menu item with its tests from sample statuses (step 6 without the preview picture), "Remove…"
that takes the connection's binding along, and the internet check after "Update Service" ("What was built" at the
end). Not built: H2, H5, the test service of step 7. **Tried on one Mac on 2026-12-02 — steps 6a and 6b, "What the
test showed" at the end. **Released as `v0.2.0-dev.110` on 2026-12-02 13:50** (signed, checked by Apple's notary
service, the download checked from outside, and a copy of the release before replaced by the app's own update code).
Times are UTC. Tailscale's
behaviour is read from the version this repository builds against, `tailscale.com v1.104.7`.

## The problem

On a Mac with a connection whose names are in use, every DNS lookup can end up going through tailmix, although
no tailnet asked for that.

| Fact | Source |
|---|---|
| A tailnet's login server sends up to three kinds of DNS settings: its own names (MagicDNS suffix), routed zones (split DNS: a domain and the resolver inside the tailnet, plus reverse-lookup zones), and resolvers for every other name — as an order (`DNS.Resolvers`, "override local DNS") or as a fallback (`DNS.FallbackResolvers`) | Tailscale's netmap |
| Tailscale's own client makes an override the resolver for every name. It uses a fallback **only** while an exit node is selected that cannot answer DNS itself; otherwise other names stay with the system | `ipn/ipnlocal/node_backend.go`, `dnsConfigForNetmap` (the `switch` after "Set FallbackResolvers as the default resolvers in the scenarios that can't handle a purely split-DNS config") |
| tailmix builds a route for every name, `.` with source `default`, from the override resolvers **and, when there are none, from the fallback resolvers** — always, not only with an exit node | `profile/tsnetengine.go:299` (upstream commit `711821a`). Upstream's pages describe the import as following a tailnet's "default/fallback resolver behavior" (`docs/design.md`, `docs/profile-management.md`) — so it is meant there, though Tailscale's behaviour with a fallback is a different one |
| With a connection's names in use, every route the connection reports is imported, `.` included | `routingpolicy/policy.go`, the loop over `EffectiveAcceptAllDNSRoutes()` |
| A `.` route becomes the resolver's default resolvers; on macOS that is the "global" case: tailmix's resolver becomes the first DNS server of the system and every per-zone file is removed | `dns/service.go:127`, `dns/service_darwin.go` (`global := …`), Tailscale's `net/dns/manager_darwin.go:62` |
| Seen on one Mac, 2026-12-02: two connections; one tailnet sends no override, two fallback resolvers and 75 zones, the other sends zones only. `scutil --dns`: resolver #1 is tailmix without a domain, the network's own DNS server second; `/etc/resolver` is empty. Asked directly with `dig`, tailmix's resolver answered an ordinary name in 15 ms, the router in 8 ms (two servers compared — not the system's own lookup path). Tailscale's status for that connection: "no resolvers configured, system default will be used" | `scutil --dns`, `tailmix dns routes list`, `tailmix ts --profile <name> dns status` |

What it costs: every lookup takes a detour through a service that runs as root; when tailmix cannot answer, every
name on the Mac is gone, not only the tailnets'; names that only the local network's DNS server knows are asked
at the tailnet's resolvers, which do not know them (expected from the design, not tried); and a tailnet's fallback
resolvers see every lookup of the Mac although its admin did not ask for that.

What it gives, and what goes with the change: today the local network's DNS server sees none of the Mac's lookups.
Afterwards it sees every name that is not a tailnet's — as on any Mac without tailmix, and as with Tailscale's own
client. Whoever wants the tailnet's resolvers for everything switches that on (below).

## Decided

- **An override that a tailnet's admin ordered is honoured** (the fork's owner, 2026-12-02). tailmix keeps importing
  it; this plan changes only the fallback.
- **tailmix supports sending all traffic through a connection — the exit node — although none of the owner's
  tailnets gets one** (the fork's owner, 2026-12-02). The function stays, gets its item per connection, and is
  checked without a real exit node ("All traffic through a connection").

## The goal

A tailnet is asked for exactly what its admin made it responsible for: its own names and its routed zones. Every
other name stays with the Mac's own DNS, unless

1. the tailnet's admin ordered an override, or
2. the person chose a connection for all other names, or
3. an exit node is selected (the exit node's connection answers what no other route covers — as today).

Not a goal: changing which zones a tailnet may claim (one that routes a whole top-level domain still gets all of
it — that is its admin's order), or the order of the three tiers (explicit choice, import, automatic).

## Options

| | What | For | Against |
|---|---|---|---|
| A | Drop the fallback: no route is made from it | five lines | the fallback can no longer be chosen where it is wanted — for example to keep lookups away from a hotel network's DNS server |
| **A′ (proposed)** | Report the fallback as its own source and never import it. The explicit choice already exists: a binding of `.` to a connection (`tailmix dns routes bind --profile <p> .`), the top tier. The app gets one menu item that sets and removes that binding | no new field in state or API, so no trouble between app and service of different versions; the choice also settles two tailnets that both order an override | an override cannot be switched off per connection (not wanted — "Decided"); a binding stays when its connection is off (below) |
| B | As A′, plus a new per-connection setting with three values (follow / use / skip) | an override can be declined | new state and API field: today's service refuses a request with an unknown field (`controlapi/server.go:489`), an older service drops the field from the state at its next save (`state/jsonstore.go`); "use" duplicates the binding and can contradict it. This was the first draft; the review took it apart |
| C | Never import a route for every name | simplest rule | drops an admin's override silently — against "Decided" |
| D | Leave tailmix; remove the fallback resolvers in the tailnet | no code | a change for every device of that tailnet; tailmix does the same with the next tailnet |

## The design (option A′)

### Service

1. `profile/tsnetengine.go`: the route `.` gets source `default` when it comes from `DNS.Resolvers` and the new
   source `fallback` when it comes from `DNS.FallbackResolvers`. Both stay in the list of available routes. The
   mapping moves into a small pure function so that it can be tested without a netmap.
2. `routingpolicy/policy.go`: the import under "names in use" skips a route with source `fallback`. It is skipped
   before it becomes a candidate — it must not appear in the imported tier as an inactive entry, because an entry
   there overrides the automatic tier whether it is active or not (`dnsOverride`, `policy.go:573`).
   `dnsSourcePriority` names `fallback` explicitly.
3. Nothing else: a binding of `.` already takes whatever `.` route the connection offers, of any source
   (`coveringDNSRoute`). No state field, no API field, nothing to migrate — imports are computed from the live
   settings at every start.

| The tailnet sends | no binding | `.` bound to this connection |
|---|---|---|
| nothing for other names | other names stay with the system | binding waits (`dns_route_not_advertised`) and, as the top tier, keeps every other connection's `.` out |
| a fallback | **stays with the system** (today: every name goes to the fallback) | every name goes to the fallback — today's behaviour, chosen |
| an override | every name goes to the override (as today) | the same; needed only to pick one of two |
| an override, and a second connection orders one too | neither is used (`ambiguous_route`, as today) | this connection's is used |

### The exit node

| Case | Today | After |
|---|---|---|
| Exit node selected; the same or another connection sends only a fallback | the imported fallback takes the place of the exit node's DNS: other names are answered by the fallback resolvers of whichever connection sent them | the exit node's connection answers other names through its own resolver, which applies Tailscale's exit-node rules — the fallback included where Tailscale uses it (`profile/tsnetengine.go`, `QueryDNS`) |
| Exit node selected; another connection orders an override, or `.` is bound elsewhere | that connection's resolvers answer; the exit node's DNS is off | unchanged — the tier order is not part of this plan. Listed so that nobody is surprised |
| Exit node selected; two connections order an override | no default at all: other names go to the system although an exit node is on | unchanged, and shown in the app as a conflict to settle with the menu item |
| `.` is bound to a connection that is then switched off | the binding keeps its place: no connection answers other names, an exit node's included, until the binding is removed | unchanged — a binding is an explicit reservation. New is only that the menu item makes bindings common, so the app says on the item of every other connection which connection holds the choice |

The first row is a fix that comes with the change and gets its own test.

### App

One item in a connection's menu, below "Use This Tailnet's Names". Working title: **"Look Up Everything Through
This Tailnet"**, with a second line like its neighbours have — "Asked for by the tailnet's admin", or "Off: your
network's own DNS answers other names" (the wording is the owner's to settle).

| What the service reports for the connection | The item |
|---|---|
| no `.` route offered (also every WireGuard connection) | there, greyed out, with the line "This tailnet names no DNS servers for other names, so this is not available" — the rule of the exit-node item (below), applied here |
| a fallback, no binding | off; a click binds `.` to the connection |
| `.` bound to this connection | on; a click removes the binding |
| an override, in use | on, not clickable, with the line "set by this tailnet's admin" |
| an override or a choice, but another connection's is in use, or two compete | off, with a line naming the other connection; a click moves the binding to this one (a binding has one owner — the service refuses a second, `dns_route_binding_conflict`, unless it is told to replace; `cmd/tailmixd/policyapi.go`) |
| names not in use for the connection, or switched off by the network location | not clickable, with the reason |

The checkmark shows the choice, the line below shows what is in effect — so a choice that is not in effect can
still be seen and undone. Switching it, in either direction, runs through the app's safety check
(`perform(checksInternet: true)`; the names item checks only when switched on). With a service that does not
report the source `fallback` yet, the app cannot tell an order from a fallback: the item is greyed out with the
line "Update the service to use this" (the service's version is known to the app).

"Add Connection" stays as it is. **"Remove Connection" removes the connection's `.` binding first:** the service
keeps a binding of a removed connection — it would hold the place, and come back to life with a connection added
later under the same name (`supervisor.go:1195`) — and refuses to delete a connection's data while a binding points
at it (`profile_has_bindings`, `supervisor.go:1394`).

### All traffic through a connection

Asked for by the fork's owner (2026-12-02): to say per connection, by hand, "all traffic goes through this
connection" — for a stay in a country where that is wanted.

| | |
|---|---|
| What that is | an exit node: a device in the tailnet through which the Mac's traffic leaves into the internet. The service, the command line (`tailmix exit-node`) and the app (the row "Exit Node") have it; one exit node for the whole Mac, chosen by hand |
| What it needs | a device in that tailnet that offers itself as an exit node, approved by the tailnet's policy. A connection alone leads nowhere. On the Mac above neither tailnet offers one (`tailmix exit-node list`: none, read 2026-12-02), and none is planned there ("Decided") — the function is for a tailnet that has one |
| Lookups | follow the exit node's connection (the table above). Today another connection's fallback displaces them: by the code they would then be asked from the Mac itself, past the exit node — not tried. The first row of the table above fixes that, so this plan comes before an exit node is relied on |
| In the app (built 2026-12-02) | in every connection's menu: "Send All Traffic Through This Tailnet" — a switch when the tailnet offers one exit node (a second click turns it off), a choice with "Off" first when it offers several; the item of every other connection says which one holds it, and a click moves it. **It is always there:** a tailnet without an exit node shows it greyed out with the line "This tailnet has no exit node, so this is not available" (the owner, 2026-12-02). It uses the call the "Exit Node" row uses; that row stays. Eight tests for its states |
| How it is checked without one | what exists: the service's tests for choosing one (`TestExitNodePreferenceReconciliationSelectsOnlyOneProfile`), for the routes it installs (`TestTUNPlanInstallsSelectedExitNodeDefaults`) and for its lookups (`TestExitNodeAddsAutomaticEffectiveProfileDNSDefault`), the command line's, and the app's for the list and the remembered choice. New: the rows of "The exit node" above, and the item per connection from sample statuses. The Mac's real traffic through an exit node can be tried only with a tailnet that has one — a throwaway one made of the test login server and a second node that offers itself (step 8); until then it is untried in this fork, and `docs/fork.md` says so |
| Not known | whether a tailnet connection gets through in a network that hinders such connections (a relay over HTTPS exists for that; not tried) |

### What else changes when the route for every name goes

| What | Today | After | Source |
|---|---|---|---|
| The system's configuration (macOS) | "global": one entry in the system's DNS, no files | "split": one file per zone under `/etc/resolver` (on the Mac above 334: 2 name suffixes, 332 routed zones, of them 322 reverse zones), tailmix is asked for those only | `net/dns/manager.go:453`, `manager_darwin.go:110` |
| Programs that read `/etc/resolv.conf` themselves — `dig`, `host`, `nslookup`, software with its own resolver | the file lists tailmix alone (read on the Mac above), so they find tailnet names | the file lists the network's server; they find tailnet names only when told to ask tailmix. The system's own lookups — browsers, `ssh`, `curl` — are not affected (expected; 6a shows it) | `/etc/resolv.conf`, `man dig` |
| A device shared in from another tailnet, with a name outside the connection's own suffix | dropped: the name falls under the other connection's `.` | answered | `cmd/tailmixd/main.go:806` |
| A configured search domain that only `.` covered | installed | waits (`no_active_route`; under a `.` binding that itself waits, `dns_route_not_advertised`) — none configured on the Mac above | `routingpolicy/policy.go`, `BuildDNS` |
| A public name that is an alias of a tailnet name | tailmix follows the alias to the address in use | the system's resolver answers; the alias is not followed | `dns/forwarder.go:288` |
| Reverse lookup of an address tailmix gives a device | always answered | answered only if a tailnet happens to route that reverse zone (H1). The addresses a tailnet itself gives are not answered today either — tailmix keeps records for its own addresses only | `net/dns/config.go:232` (zones come from routes only), `cmd/tailmixd/main.go:781` |
| Which resolvers see ordinary lookups | the tailnet's fallback resolvers | the local network's DNS server | — |

### Split mode needs care of its own

A Mac whose tailnets send nothing for other names is in split mode **today**, with the released app — it is the
normal case for a tailnet without fallback resolvers, and upstream's documented mode for macOS
(`docs/darwin-testing.md`). On the Mac above the service's log shows it applied 3 times out of 142, in a row —
presumably at a start, while only the connection without a fallback was up — between 2026-12-01 12:26 and
2026-12-02 00:53: on average about eleven applications of the DNS configuration an hour. Nobody has watched
lookups while it was on. Five things the review found in it, independent of the change above and in this order of worth:

| | What | Change |
|---|---|---|
| H1 | Reverse lookups of tailmix's own address pool work only by the accident of a tailnet routing that zone | tailmix adds the reverse zones of its own pools as local zones; test |
| H2 | Tailscale's configurator writes every zone file again at every update of any connection, changed or not (`net/dns/manager.go`, `setLocked`, calls the system part without comparing; `dns/service_os.go:108` neither) — a few hundred writes each time | measured first (below). If lookups stall around the rewrites: the macOS wrapper skips a configuration equal to the last one it applied successfully; test |
| H3 | A file that already exists under `/etc/resolver` for a zone a tailnet routes is overwritten, and later removed as tailmix's own (`net/dns/manager_darwin.go`, `SetDNS` and `removeResolverFiles`) | the wrapper leaves such a zone to the existing file and reports it; test with a temporary directory |
| H4 | A zone whose name cannot be a file name (a slash in it) makes the whole configuration fail half-way — the system's entry is already removed, some files are written — so one login server can break the names of every connection. Only in split mode (`manager_darwin.go:110`, `isValidResolverFileName`) | such a route is left out before the manager sees it and listed with a reason; test |
| H5 | 322 of the 334 files on the Mac above are reverse zones without a resolver. tailmix can answer them with nothing but "no such name", unless one of its own addresses lies in them | if 6a shows that the number of files matters: write one file for a parent zone when a tailnet sends all 256 zones below it (nothing is lost; 334 become 79 on the Mac above). Not proposed: leaving those zones out altogether — reverse lookups of tailnet addresses would then go to the local network's server |

## How it is checked

| Step | What | Where |
|---|---|---|
| 1 | Policy: both tables above row by row; a disabled and a signed-out connection; names switched off by location; a shared-in name; a search domain that loses its cover; an excluded fallback does not touch the exit node's entry | `routingpolicy/policy_test.go` (the three tests that pin source `default` are adjusted: `policy_test.go:123`, `:165`, `cmd/tailmixd/main_test.go:695`) |
| 2 | The source of `.`: override → `default`, fallback → `fallback`, both → `default`, none → no route | the pure function of step 1 of the design |
| 3 | macOS: the existing tests that compile global and split (`dns/service_darwin_test.go:43`, `:185`) extended: global → split → global, H1, H3, H4. They redirect the wrapper's own file to a temporary directory. Tailscale's per-zone writing has no seam for that (`resolverDir` is fixed inside its package); one test sets its unexported fields by reflection to run it in a temporary directory, and fails with "update this test" when a field is gone — there an existing file was seen kept with the wrapper, and overwritten and removed without it | `dns/service_darwin_test.go`, `dns/service_darwin_zones_test.go` |
| 4 | Other systems: the resolver configuration of this plan fed into Tailscale's manager with a stand-in for the system part, once per kind of backend (zones supported / not; base resolvers present / empty / unreadable) | new test beside `dns/service_os_test.go` |
| 5 | The state of step 6a as a test first: `.` bound to a connection that offers none, through the policy and the manager with a stand-in — the expected result is zones only, no default | the tests of steps 1 and 3 |
| 6 | App: the item's six rows from sample statuses; the preview picture | `TailmixKitTests`, `TAILMIX_MENU_PREVIEW` |
| **6a** | **Split mode on a real Mac, before any new code runs there.** Today's released service can be put into the state after the change: bind `.` to the connection that offers no resolvers for other names. That binding waits, keeps the other connection's fallback out, and every zone of both tailnets stays. Two differences to the real change, seen in tests: under the waiting binding a name shared in from another tailnet is still dropped (`cmd/tailmixd/main.go`, the records loop — after the change it is answered), and a search domain that only `.` covered waits with another reason. Undo: `tailmix dns routes unbind .` — a local call that needs no DNS. With the recorder running, at a time the Mac's owner picks | the Mac of the fork's owner, on their word |
| **6b** | The new build on that one Mac, **before it is published** — a release reaches every installed app within a day. The installed app copied aside first; then the new app and "Update Service", with the recorder | the same Mac, on their word |
| **6c** | The release, only after 6b was good | — |
| 7 | An override, a fallback, both, and two tailnets, without a real tailnet: Tailscale's own test login server (`tailscale.com/tstest/integration/testcontrol`, in the module cache; it hands a node any DNS settings and asks for no sign-in). In-process for step 2 — **built:** this repository's copy of `tsnet` joins it on localhost in about 0.15 s per case, with a relay map that holds a local STUN server only (skipped with `-short`); behind a test service on its own socket for the list output and the app's item — not built | `profile/tsnetengine_netmap_test.go`; the test service of `docs/fork.md` |
| 8 | Optional, if a macOS virtual machine is at hand: the same in tunnel mode there — the real files, a killed service, a restart; a second node that offers itself as an exit node, for real traffic and lookups through it; and a script that writes a few hundred files of the same shape, to see what macOS does with them without tailmix | — |

**The recorder** is `scripts/dns-recorder.py` (read-only, every few seconds, every sample with its clock time;
its output holds the names of the tailnets and stays out of the repository). It asks through the system's own
path, because `dig`, `host` and `nslookup` do not use the per-zone files (`man dig`, "macOS NOTICE").

- `scutil --dns`: number of resolvers, how many point at tailmix, whether one of them has no domain.
- `/etc/resolver`: number of files against the number of zones, the seconds until they match, the newest change
  time (the rewrites of H2); the service's `reconcileError`.
- Per connection: one tailnet name, one name of a routed domain, one shared-in name where there is one, the
  reverse lookup of the address the tailnet name gave; a single-label name.
- One ordinary name, `captive.apple.com`, one name only the local network knows, and one name that cannot be in
  any cache (a fresh random label below a real domain); each with its time.
- The same ordinary name asked directly at tailmix's resolver and at the network's server — to see who answers.
  After the change tailmix answers it with a server failure instead of an address (seen in a test).

Expected in 6a: tailmix no longer first; every tailnet name and routed domain answers as before; ordinary names
answer from the network's server; the local name answers; the internet stays.

Two samples of today's state, taken with this recorder on the Mac above (2026-12-02 01:01 and 01:05): ten
resolvers in the system's list, one of them tailmix, without a domain and first; no file under `/etc/resolver`,
334 zones in the service; each connection's own name answered, and so the reverse lookup of the address it gave;
the reverse lookup of the address the tailnet itself gave not; a single-label name not (no search domain is
configured); an ordinary name asked directly was answered by tailmix and by the network's server alike.

## The way back

Written before the switch, in the order to try. Steps 1–3 need neither DNS nor a download.

| | Step | Works when |
|---|---|---|
| 0 | Before 6b: copy the installed app aside (an update replaces it) and note the installed versions of app and service | — |
| 1 | 6a: `tailmix dns routes unbind .`. After 6b: the menu item on, or `tailmix dns routes bind --profile <p> .` — today's behaviour back, with the old and the new service | the service answers |
| 2 | The app's main switch off: with no connection up the service asks the system for nothing, and Tailscale's configurator removes its entry and every file it wrote (read in the code, not tried) | the service answers |
| 3 | Stop the service (administrator password) | — |
| 4 | If the service died without tidying up: remove the files under `/etc/resolver` that begin with `# Added by tailscaled`, and the system's entry `State:/Network/Service/FF457792-79C0-4A25-8392-D875BBEACCA6/DNS` (`manager_darwin.go:130`) | a terminal, administrator rights |
| 5 | Start the kept previous app and let it install its own service — it offers the install whenever the installed version differs from its own (`ServiceInstaller.need`), and the service's archive is inside the app | the kept app |

The menu item is **not** a way back in every case: an app older than the service has no item, a connection that
is reconnecting offers nothing to bind, and a service that does not answer takes no call. "Update Service" asks the internet before the
password prompt and again ten seconds after the install, with the same notice as the other switches (built
2026-12-02, `61bd2ce`). That check asks two public hosts (`Connectivity.swift`): it sees a dead internet, not dead
tailnet names — those the recorder watches.

## Other systems

The policy is the same everywhere — no test of the operating system inside it. What the system then does, read
from Tailscale's code, **not run on a Linux host**:

| Backend | After the change |
|---|---|
| systemd-resolved; NetworkManager with dnsmasq or resolved | zones only — the goal is met |
| plain `/etc/resolv.conf`, resolvconf, openresolv, NetworkManager otherwise | no per-zone DNS: tailmix stays the resolver for everything and hands other names to the host's own resolvers instead of the tailnet's fallback. The detour stays, the foreign resolver goes |
| any of the second row, on a host whose own DNS configuration is empty or unreadable | Tailscale's manager refuses the configuration and leaves the system's DNS alone; tailnet names stop resolving where the fallback made them work. **In tailmix that refusal fails the whole update:** the routes are applied, the new state is not committed, and the service reports the error at every update (`cmd/tailmixd/supervisor.go`, `reconcileLocked` — read in the code; the manager's part seen in the test of step 4). The binding of `.` restores it. A tailnet without fallback resolvers meets the same today; the change brings more hosts there, so this needs its own handling before the change is offered upstream — not built |

Step 4 covers these cases as tests, and with them one more: Tailscale's guard against a resolver asking itself
knows Tailscale's own address, not the one tailmix puts in its place (`net/dns/direct.go`, `GetBaseConfig`;
`dns/service_os.go:24`), so tailmix's address is taken out of a host's saved configuration before it is used. This
fork publishes no Linux build.

## Mixed versions

| App | Service | Result |
|---|---|---|
| new | old | the item is there, greyed out, with "Update the service to use this" (the service does not report `fallback`); everything else as today |
| old | new | the fallback is no longer used; no item — the command line sets the binding. The release notes say so |
| service back to an older one | | the fallback is imported again; a binding made in between stays valid |

## Rollout

1. 6a first — it needs no new code and decides H2 and H5. (The service's part was built before it, on the owner's
   word of 2026-12-02 to work the plan through; nothing of it runs on a Mac before 6b.)
2. Commits in this order, each with its tests: source and policy; H1, H3, H4 (H2 and H5 as 6a decided); app; docs
   (`README.md` › DNS, the app's page, `docs/design.md`, `docs/profile-management.md` and `docs/architecture.md`
   where they say "default/fallback", `docs/fork.md`: the bullet under "How one Mac is in several tailnets" and the
   entry under "Known limits").
3. 6b on the one Mac, then the release as `docs/fork.md` describes (6c). The notes say: a tailnet's fallback
   resolvers no longer answer every name; where the switch is; that the local network's DNS server sees ordinary
   lookups again; that `dig` and its kind no longer find tailnet names by themselves.
4. The source split and the policy line are small enough to offer upstream as one change. Upstream's pages
   describe the present behaviour as meant, so it would be a proposal to change intent, not a bug fix; whether to
   make it is the owner's decision.

## What is not known

- (Answered in part by "What the test showed": a few hundred files work, and three rewrites in a row disturbed
  nothing that was measured.) How macOS behaves with a few hundred files under `/etc/resolver`, how fast it picks up a change, and whether
  rewriting unchanged files disturbs lookups — 6a measures it.
- Whether macOS follows a public alias to a tailnet name across the per-zone resolvers, and whether it skips a
  first resolver that does not answer.
- What an override looks like in practice; no tailnet at hand sends one (step 7 makes one).
- Whether a tailnet on Tailscale's own login server sends reverse zones as the two read here do.
- Networks with a login page, and networks that block outside DNS: split mode should behave better there (today
  the check for the login page goes to outside resolvers). Not tried.
- Whether a name that only the local network's DNS server knows fails today: the one tried (the reverse name of
  the gateway) is unknown to that server too.

## What was built

2026-12-02, branch `app`: the service, then the app (the last two rows). `make check` passes except
`install-test`, which fails as before; `make macos-app-test` passes with 138 tests.

| Commit | What | Differs from the plan above |
|---|---|---|
| `e4bfd77` | the pure function for the source of `.`; accept-all skips source `fallback`; the list and its help name it; upstream's pages changed where they said "default/fallback" | upstream's three tests that pin source `default` needed no change — they bind `.` to an override-shaped route |
| `4366559` | H1: the service hands its address pools to the resolver, and a pool gets its reverse zones as local zones | only while a record lies in the pool — otherwise an idle service would install files, and a Linux host without per-zone DNS would be taken over. A pool that ends inside an octet or a hex digit gets several zones (up to 128 for IPv4) |
| `24e014b` | H3 and H4 in the macOS wrapper: a zone with a foreign file, or with a name that is no file name, is kept from Tailscale's configurator | reported as a line under the status' `warnings` (the app shows those in amber), not as a row of the routes list; the log carries counts, never names. When no zone is left, the name servers are dropped too — alone they would make tailmix the resolver for every name |
| `57d9913` | step 4: zones without a default, per kind of backend; tailmix's own addresses are taken out of a host's base configuration | — |
| `b233efa` | step 7, in-process: the source of `.` read from a real netmap of the test login server | two indirect requirements in `go.mod` |
| `61bd2ce` | the internet check after "Update Service": asked before the password prompt, again ten seconds after the install, with the notice of the other switches | one function installs, repairs and updates the service, so all three get the check — only when the install went through and the check is on in Settings. The prompt comes up to four seconds later when nothing answers. No test of its own: the verdict is the tested one of the other switches, the rest is window code |
| `1091d71` | the item "Look Up Everything Through This Tailnet" in every connection's menu, from the status alone: bind, unbind and move (bind with replace), each through the safety check; "Remove…" unbinds `.` first; 18 tests (every row of the item's table, the version rule, the requests) | below |

Where the app differs from "App" and "Mixed versions" above:

- **No new read of DNS routes.** The status the app reads anyway holds what the item needs: per connection the
  routes its tailnet offers (`availableDnsRoutes`), and under `dnsRoutes` the bindings, the imports, the automatic
  routes and the connections whose names are in use. New is one read of `GET /v1/version`: the item goes by the
  version of the service that answers, not by the installed command's.
- **With an older service the item is there, greyed out** ("Update the service to use this"), as "App" says and
  rule 8 of `docs/fork.md` asks — not absent, as the table "Mixed versions" says. A choice made on the command
  line still shows as a checkmark. Older means before `v0.2.0-dev.96`, the version of `e4bfd77`; a version the
  app cannot read counts as older.
- **"Names not in use" greys out only the switching on.** A binding does not depend on that setting
  (`routingpolicy/policy.go`, the loop over the bindings; run through the policy once by hand, in no kept test):
  one that exists stays in effect when the names are switched off, by hand or by the network location, and the
  item then shows it checked and lets it be taken back.
- **While tailmix is off the item is greyed out in both directions**, like every item of a connection's menu
  ("Turn on tailmix to use this"). The service would take the call (`cmd/tailmixd/policyapi.go`,
  `applyDNSPatchLocked` asks for no running service — read, not tried). For "The way back" this means: after the
  safety check has turned tailmix off, the menu item is a way back only once tailmix is on again; the command line
  is not bound to that.
- **Two lines the table does not have.** With an exit node selected and no other choice, the off line names the
  exit node's tailnet instead of the network's DNS. And where two admins order an override, the line names the
  tailnets between which it is undecided.
- **"Remove…" removes the `.` binding only**, not bindings of single domains or routes made on the command line.
  The refusal `profile_has_bindings` named in "App" applies to a removal with `--purge` alone
  (`cmd/tailmixd/supervisor.go`, `RemoveProfile`), which the app never asks for; what the step prevents is the
  binding that keeps its place and comes back. A binding left by a connection that an older app removed is not
  cleaned up; the item of a connection that offers resolvers shows it and can move it.
- **No preview picture** (step 6): the preview draws the main menu and the windows, no connection's menu.

Counter-check: with the skip switched off, four of the new tests fail. Not built: H2 and H5 (6a decides them), the
test service of step 7. Not run: anything on Linux beyond `go vet`; the app with the item, on any Mac.

## What the test showed

2026-12-02, on the Mac the plan's readings come from (two tailnets: one sends fallback resolvers, the other
nothing for other names), with the recorder. Sample counts and times are the recorder's.

| Step | What was done | Seen |
|---|---|---|
| 6a | with the released service `v0.2.0-dev.82`: `.` bound to the connection that offers no resolvers, 4½ minutes, 52 samples, then unbound; a watchdog stood by to unbind after three failed checks | the binding waited (`dns_route_not_advertised`), the other connection's root route was `overridden`; 334 files, the network's own name server first; **no name failed that did not fail before**; the Mac's own names in at most 3 ms, an ordinary name in at most 18 ms; four real device names of each connection resolved; an ordinary name asked directly at tailmix got a server failure. After the unbind the starting state was back |
| 6b | the test build `v0.2.0-dev.108` put in the place of the installed app (the old one kept aside), the service updated by a person through "Update Service" | the fallback is listed with source `fallback` and not imported; 335 files (the 334 and the reverse zone of tailmix's own pool); device names of both tailnets, their reverse lookups (eight of eight gave the device's own name), ordinary names and the web answered; the device call answered for both connections; no warning, no reconcile error. The menu was read as text: the device list and the item, off and clickable on the connection with the fallback |
| 6b, awake | six minutes, 72 samples | no failure; the zone files were not written again |
| 6b, sleep and another network | the lid closed for 35 minutes; on waking the Mac had no network for three minutes (its Wi-Fi password had changed and was typed in) | without a network every name failed at once, tailnet names too; with the network there everything answered again by itself, the configuration intact |
| H2 | at that moment the 335 files were written three times within twelve seconds | no failed lookup, the slowest answer 28 ms. One measurement; H2 and H5 stay unbuilt |

Not tried: a click on the item or on a device's entries, the look of the menu (read as text only), an override
from a real tailnet, a name only the local network knows.

**Found on the way, not part of this plan:** the service sets no device name, so Tailscale takes the system's
host name at the service's start. On this Mac the system has no fixed one; at the restart for 6b the Mac's name in
both tailnets changed and the old one stopped resolving (`docs/fork.md` › "Known limits").

## What the review changed

| Finding | From | Checked at | Result |
|---|---|---|---|
| The choice already exists as a binding of `.`; a new setting is not needed and breaks between versions | A, B | `policy.go` (bindings loop, `coveringDNSRoute`), `controlapi/server.go:489`, `state/jsonstore.go` | option A′ replaces the first draft's three-valued setting |
| Split mode can be seen today, with released code, before the release | B | bindings loop, `main.go:820`, `dns/service.go:127`, the command line's help | step 6a; the first draft made the first split run coincide with the service update |
| `dig` does not see per-zone DNS | B | `man dig` | the recorder asks through the system's path |
| The menu item is not a way back in every case | A, B | `net/dns/manager.go` (`setLocked`), `AppDelegate.swift:1811`, `ServiceInstaller.swift` | the ladder above; an internet check after "Update Service" |
| An imported `.` — also an inactive one — switches the exit node's DNS off | A, B | `policy.go:359`, `:573`, `main.go:838` | the exit-node table; excluded fallbacks never enter the imported tier |
| Every zone file is rewritten at every update | B | `net/dns/manager.go` (`setLocked`), `dns/service_os.go:108`, `manager_darwin.go:110` | H2, measured in 6a |
| An existing zone file is overwritten | A | `manager_darwin.go` (`SetDNS`, `removeResolverFiles`) | H3 |
| Reverse lookups of tailmix's own addresses depend on a tailnet's zones | B | `net/dns/config.go:232`, `dns/service.go:107` | H1 |
| Search domains, shared-in names and aliases change with the route | A, B | `policy.go:377`, `main.go:806`, `forwarder.go:288` | the table "What else changes" |
| Linux: some backends cannot do zones; a host without own resolvers loses tailnet names | A, B | `net/dns/manager.go:453`–`505` | "Other systems", step 4 |
| A checkbox that shows the effect cannot be switched in some states | A, B, C | — | the checkmark shows the choice, the line the effect |
| A fallback, an override and two tailnets can be made without a real tailnet | C | `tstest/integration/testcontrol/testcontrol.go:59`, `:63` | step 7; the first draft said an override could only be unit-tested |
| A new service is tried on one Mac before it is published | C | `docs/fork.md` › Develop | 6b before 6c |
| Split mode has been applied on the Mac before | C | the service's log: 3 of 142 | "never seen running" corrected to "never watched" |
| Programs that read `/etc/resolv.conf` lose tailnet names | C | `/etc/resolv.conf` on the Mac | the table "What else changes", the release notes |
| Most zone files are reverse zones that can answer nothing | C | `cmd/tailmixd/main.go:781`, the recorder's sample | H5 |
| A zone name that is no file name breaks every connection's names | C | `manager_darwin.go:110`, `:209` | H4 |
| A binding outlives its connection | C | `supervisor.go:1195`, `:1394` | "Remove Connection" removes it first |
| Upstream's pages call the present behaviour intended | C | `docs/design.md:179`, `docs/profile-management.md:340` | the problem table; the note on offering it upstream |

A = the reviewer of another vendor, B and C = the two Claude reviewers. Not taken over: limiting the change to
macOS (A; B argued against it — no system test inside the policy, covered by step 4 instead), letting the exit
node win over an imported override (B; it changes the order of the tiers, outside this plan), a spare Mac before
the owner's (A, C; step 8 if one exists, otherwise 6a with the way back ready), and leaving reverse zones out
altogether (C; H5 says why not).
