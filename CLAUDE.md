# Repository agent instructions

## Commit before returning

After completing a user request, run the relevant validation and commit all
changes made for that request before sending the final response. Do not leave
agent-authored changes uncommitted.

Keep commits scoped to the requested work. Preserve unrelated or pre-existing
worktree changes, and do not include them in the commit. If a commit cannot be
created safely, explain the blocker in the final response.

Do not amend, rewrite, force-push, or otherwise alter existing history unless
the user explicitly requests it.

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

@docs/fork.md
