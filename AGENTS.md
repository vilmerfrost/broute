# AGENTS.md — `broute`

## Rule #1 — ALWAYS Run `blood guide` First
Before writing or editing Blood code, run:
- `blood guide` (core syntax, 5 laws, workflow)
- `blood guide std` (typed stdlib signatures)
- `blood guide packages`, `blood guide ffi`, `blood guide list` (all 16 compiler topics)

Never guess Rust, Zig, or Go syntax.

## Engineering Skill
Read `../bloodtools/skills/blood-engineering/SKILL.md` (or [bloodtools.bloodpkgs.org/docs/](https://bloodtools.bloodpkgs.org/docs/)) for the full Blood `0.0.25` engineering laws and shipping gate.

## Blood `0.0.25` Hard Laws
- Keep new or edited functions `<= 450` lines with minimal `needs` (legacy functions and `src/gen/` exempt; mechanically enforced in `btest`'s torture suite; prevents cold `--release` OOM).
- Keep `provide { std.sys.Host }` strictly in `main.blood` and `test` blocks — never inside exported library functions.
- Run `blood check && blood lint && blood test` (`0` lint findings) after edits (auto-syncs disk).

## Dogfood Local `bloodtools` (Already on `PATH`)
- `bbrain index --db /tmp/broute.bbrain.db --repo . --json` then `bbrain query --db /tmp/broute.bbrain.db "<symbol or concept>" --json` for `< 5 ms` navigation
- `bcomp run --boundary tool-result -- blood test` to compress verbose test/build output before reading it
- `bsynth scan --repo . --json` for `< 100 ms` race/lock/crash hazard checks before commit
- `bdiff-live claim-check --files <paths> --repo . --json` when checking parallel worktrees
- `bloodtools doctor` to verify toolchain and installed suite health

## Repo-Specific Notes (`broute`)
- Preserve multi-provider account-shift-first routing (`--live-quota`), zero superseded-model selection, and incremental `pread` spin detection.
- Keep unit tests in `route_tests.blood`, `slice2_tests.blood`, and `watch_quota_tests.blood` passing with `0` lint findings.
- Never touch `logo/` or `LICENSE`. Stay 100% public-repo safe: zero personal local paths, private IPs, account IDs, client names, or secrets.
