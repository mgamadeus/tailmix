# Repository agent instructions

## Language preference

Prefer Go for tools, helpers, and automation. Implement actual test logic and
test helpers in Go, not Python. Python is acceptable for CI orchestration and
tests of that orchestration.

## Commit before returning

After completing a user request, run `make check` and commit all changes made
for that request before sending the final response. Skip `make check` when the
change touches only documentation (Markdown files and comments); it does not
exercise them. Do not leave agent-authored changes uncommitted.

Keep commits scoped to the requested work. Preserve unrelated or pre-existing
worktree changes, and do not include them in the commit. If a commit cannot be
created safely, explain the blocker in the final response.

Do not amend, rewrite, force-push, or otherwise alter existing history unless
the user explicitly requests it.

Follow the repository's [commit message guidelines](docs/commit-messages.md) for
every commit.

## Logging and privacy

Do not add logs containing information that Tailscale does not already log for
the equivalent operation. In particular, do not log IP addresses, DNS names,
node names, peer identities, packet endpoints, or similar identifiers.

Sensitive logging may be added temporarily for local debugging only. Remove all
such instrumentation, its tests, and its documentation before committing.

## Upstream forks

Keep the first commit that imports an upstream library as an unmodified
snapshot of the selected upstream revision. Preserve upstream copyright
headers and include its license. Do not mix tailmix adaptations, generated
metadata, or unrelated changes into that import commit.

Add tailmix-specific changes only in follow-up commits. Apply the same split
when refreshing a fork: first commit the clean upstream update, then commit the
adaptations needed to reconcile tailmix.

Every fork directory must contain a README that links to the upstream
repository and exact commit, identifies the upstream module version and source
path when applicable, explains why the fork exists, and summarizes the
behavioral differences carried by tailmix. Keep a machine-readable `UPSTREAM`
record beside the README.

## This fork

This checkout is the fork `mgamadeus/tailmix`, branch `app`: the menu bar app, its signed releases and its own
update. [docs/fork.md](docs/fork.md) is the whole process — layout, the rules the app is built to, development,
tests, release, update, signing, taking in upstream, what has not been tried — and says how upstream's rules above
apply here. Read it before any work and follow it. Stay on `app`.

Values of the person and the machine that build the releases (signing identity, notary profile, where its key is
kept, the state of that Mac, who uses the app, the history, what is open) are in `CLAUDE.local.md` in the
repository's root. Git ignores it and nothing from it goes into a commit or any public text.

Keep both true. After every operation — a change of behaviour that was committed, a build that was installed or
published, a change on the Mac, in an account or on GitHub, a decision of the owner, an attempt that failed — add
a line to the history in `CLAUDE.local.md`; when a fact in either file stops being true, correct the line.
