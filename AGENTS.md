# AGENTS.md — `broute`

## Rule #1 — ALWAYS Run `blood guide` First
Before writing or editing Blood code, run:
- `blood guide` (core syntax, 5 laws, workflow)
- `blood guide std` (typed stdlib signatures)
- `blood guide packages`, `blood guide ffi`, `blood guide list` (all 16 compiler topics)

Never guess Rust, Zig, or Go syntax.

## Engineering Skill
Read `../bloodtools/skills/blood-engineering/SKILL.md` (or [bloodtools.bloodpkgs.org/docs/](https://bloodtools.bloodpkgs.org/docs/)) for the full Blood `0.0.28` engineering laws and shipping gate.

## Blood `0.0.28` Hard Laws
- Keep new or edited functions `<= 450` lines with minimal `needs` (convention; only `btest`'s torture suite checks it mechanically, at `<= 500` lines for `fn`/`pub fn` in its own top-level files; prevents cold `--release` OOM).
- Keep `provide { std.sys.Host }` strictly in `main.blood` and `test` blocks — never inside exported library functions.
- Run `blood check && blood lint && blood test` (`0` lint findings) after edits (auto-syncs disk).

## Dogfood Local `bloodtools` (Already on `PATH`)
- `bbrain index --db /tmp/broute.bbrain.db --repo . --json` then `bbrain query --db /tmp/broute.bbrain.db "<symbol or concept>" --json` for `< 5 ms` navigation (`bbrain` expands `~/` via `$HOME` and auto-creates parent dirs)
- `bcomp run -- blood test` to compress verbose test/build output before reading it (compresses by default even in non-TTY agent shells; `--raw`/`--verbatim` for raw; `--boundary tool-result` still supported)
- `bsynth scan --repo . --json` for `< 100 ms` race/lock/crash hazard checks before commit
- `bdiff-live claim-check --files <paths> --repo . --json` when checking parallel worktrees
- `bloodtools doctor` to verify toolchain and installed suite health

## Repo-Specific Notes (`broute`)

- Run `blood show broute.route_fleet` and `blood map --hotspots` before editing the picker. Use Blood 0.0.28 and the SQLite CLI with JSON functions for test fixtures only.
- Rank exact models by role and language. Never use cost, token spend, remaining quota or historical 429 counts in quality scores. Compare quality before quota. Prefer known accounts only after score and tier. Keep blocked and cooling accounts out of fallbacks.
- Use read-only `bsqlite` statements in `t3_reader.blood` and `t3_ingest.blood`. Keep the cursor and evidence in one read transaction. Test committed WAL visibility, uncommitted updates, unchanged database and WAL bytes, corrupt inputs and empty `PATH`. Keep `.Random` in the root and `bsqlite` capabilities. Exclude native helper threads. Keep verified outcomes separate from run status. Only sync and learn may replace the local JSONL outcome snapshot. CLI pick can build a missing matrix. Matrix also refreshes it after 30 minutes. Never persist the optional JSON outcomes overlay. Keep explicit matrices read-only and test both opt-outs.
- Test pivots at three and reroutes at five identical failures. Include a reset case and an incremental watch escalation. Measure the 2 ms offline routing target separately from process startup. Timing assertions must allow at least 5000 ms.
- Preserve multi-provider account-shift-first routing (`--live-quota`), zero superseded-model selection, incremental `pread` spin detection, and `BROUTE_OFF=1` scoping (`pick` and MCP only; does NOT stop `spin-check`/`quota`).
- The quota cache lists local transcript paths: keep it and its staging file at mode `0600` (`write_private_atomic`), never `std.sys.Fs.write_atomic` (always `0644`). `--merge-quota` counts byte-identical snapshots once.
- Pool 5h and 7d usage, cooldowns and 30-minute burn by logical account before filtering. Keep model tokens additive. Count repeated account totals once per source. Strip effort only for billing and preserve exact skill IDs.
- Resolve real T3 IDs from read-only settings for quota and pick. Honor explicit overrides. Keep synthetic fallback IDs free of directory names. An unchanged cached pick reuses the projection without scanning transcripts, while cold picks with live transcripts and live transcript changes (including `ctime` / `touch -r` edits and rolling-window expiry) trigger an automatic refresh using schema 10 `(dev, inode, mtime_ns, ctime_ns)` + full consumed-prefix + 4096-ID `dedup_capped` validation. Stage the quota projection at mode `0600` and expire it on cache, live transcript, fleet or rolling-window changes. Check fenced launchers separately from physical account roots.
- Exercise `--exclude-model` on quota, pick, learn and watch fallbacks. Default to `claude-fable-*`. Test `--remote` with a mock `BROUTE_BSSH_BIN` and cover unreachable hosts. Supply `std.tasks.PoolTasks` and `std.sys.Net.Live` to CLI tests for directory discovery and loopback support.
- Keep `package.blood` `version` equal to `VERSION` in `types.blood`.
- Keep unit tests in `route_tests.blood`, `slice2_tests.blood`, `watch_quota_tests.blood`, `skill_routing_tests.blood`, `account_tests.blood`, `field_tests.blood`, `usage_tests.blood`, `live_quota_tests.blood`, `models_tests.blood`, `frontier_tests.blood`, `policy_tests.blood`, `cli_contract_tests.blood`, `mcp_telemetry_tests.blood`, `release_tests.blood` and `sota_tests.blood` passing with `0` lint findings.
- Telemetry: `main` records one `btelemetry` event per finished call and counts stdout in `CountedStdio`, so write stdout only through `std.sys.Stdio`. Add a new subcommand to `telemetry_cmd` as a constant and never pass arguments as labels. `cli_telemetry_broute` checks the release binary. Keep a warm `pick` below 5 ms with recording on.
- Never touch `logo/` or `LICENSE`. Stay 100% public-repo safe: zero personal local paths, private IPs, account IDs, client names, or secrets.
- Only `quota --live` and `watch --live` may replace schema 1 usage snapshots. Stage them at mode `0600` outside the schema 10 local cache. Test source precedence and expiry in `pick`, `quota` and `status`. Apply model windows only to matching candidates. Keep Claude and Codex accounts separate unless explicitly pooled.
- Test live probe failures independently. Keep account email matching in memory, reject redirects and non-loopback URLs, and preserve only unexpired last-good windows. Never call live probes from pick.

For 1.7.0, test file counts, code priority over sidecars, multi-language tasks and access rules. Keep unexpired readings usable on fenced launchers. Check two text fallbacks, compact MCP counts and `quota --compact`. Also verify compact `pick --json` stays within 750 bytes on representative routes, plus about 60 for each `filter_reasons` entry. Keep `quota_cache_age_s` tied to the reading used and `refresh_quota` at 30 minutes. Request `--verbose` or `--candidates` for full lists. Keep coding at or below high effort. Test documentation aliases, the security review prior, Sonnet 5.6 and Sol 6.2.

Use `models_tests.blood` to verify numeric major, minor and patch comparisons, provider ID spelling, live model lists and new transcript IDs. Give the latest Neon the first `perf` prior. Higher measured quality wins. Resolve `:latest` after merging built-ins, JSON or TOML additions, the optional catalog and observations. Use temporary policies for `models` CLI tests. Only update the target array, hold the policy directory lock from read to rename, write through symlinks and keep mode `0600`. Keep `frontier_tests.blood` passing for ID variants, exclusions, role spelling, perf lookalikes and model windows. The quota cache must stay compact JSON because `models list` scans it for the `model` key. Keep warm `pick --role perf --json` routing below 1 ms.

Build with `blood build --release -o broute` before the release test run. The `cli_contract_broute` test exercises that binary when present. It checks `--help` and an unknown flag on every subcommand.

For 1.7.0, run `blood test` and `./broute torture-check --all` after building the release binary. The script isolates HOME, XDG directories and probe programs under a temporary directory. Check pending T3 completions against a cold sync, CLI and MCP quota parity, disabled and shared launchers, remote concurrency, snapshot ordering and the 30-minute projection limit. Keep the private T3 cursor out of CLI output. Test compact views separately from the persisted matrix. Also verify `doctor`, `pick --explain` & `--cross-audit-of`, `plan --with-qa` multi-pool balancing, `quota` burn-rate ETA/risk/staleness, `spin-check` mode classification, `matrix` filtering/recency, and MCP `broute_plan` / `broute_doctor`.
