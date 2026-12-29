# CLAUDE.md — `broute`

1. **Rule #1 (`blood guide` first):** Run `blood guide`, `blood guide std`, `blood guide packages`, `blood guide ffi`, and `blood guide list` BEFORE writing Blood code. Never guess Rust or Zig syntax.
2. **Read repo conventions:** Follow [AGENTS.md](AGENTS.md) and `../bloodtools/skills/blood-engineering/SKILL.md`.
3. **Dogfood local `bloodtools` on `PATH`:** Actively use `bbrain`, `bcomp run -- ...` (compresses by default even in non-TTY shells; `--raw`/`--verbatim` for raw), `bsynth scan --repo . --json`, `bdiff-live`, and `bloodtools doctor` during development.
4. **Blood `0.0.26` laws:** Keep new or edited functions `<= 450` lines with minimal `needs` (convention; only `btest`'s torture suite checks it mechanically, at `<= 500` lines for `fn`/`pub fn` in its own top-level files); keep `provide { std.sys.Host }` in `main.blood` and tests only.
5. **Shipping gate:** Pass `blood check && blood lint && blood test` (`0` lint findings). Zero PII, account IDs, or private paths; never touch `logo/` or `LICENSE`.
6. **Routing 1.5.0.** Keep quality independent of cost and quota. Match exact model IDs, then select an available account. Protect sole reviews after declines and preserve the three-failure pivot and five-failure reroute.
7. **Telemetry.** Use read-only SQLite with JSON support for sync tests. Keep native helpers out of worker metrics and review text out of snapshots. Stage both cache files at mode `0600`. Exercise `pick` and MCP against the same offline matrix.
8. **Account quota.** Resolve T3 settings read-only. Keep explicit IDs and mappings authoritative. Pool normalized billing rows before exclusions. Check local schema 1 usage snapshots, provider reset expiry and per-account fallback. Keep raw tokens separate from Claude weighted usage. Keep 30-minute samples private and age them on cache hits. Check grouped accounts, unknown readings and the absence of guessed caps and ETAs.
9. **Host merging.** Mock `BROUTE_BSSH_BIN` for `--remote`. Check partial failure, byte-identical snapshots and shared account totals with `account_tests.blood`. Keep the default `claude-fable-*` exclusion effective even for pinned models.

10. **Field checks.** Test compact JSON and opt-in candidates, docs aliases, fenced worker selection and root exclusion. Preserve the high coding cap and xhigh security reviews. Exercise legacy and schema 4 quota caches and the private projection. Check lazy T3 refresh, the optional JSON outcomes overlay and the distinction between completed runs and verified outcomes.
11. **Live collection.** Keep `quota --live` and `watch --live` separate from picks. Test private atomic writes, stale window expiry, in-memory account matching and direct loopback requests without redirects.
