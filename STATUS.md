# broute Status

- **Toolchain:** Blood `0.0.28`
- **Status:** **1.7.0** (`broute pick`, `broute plan`, `broute doctor`, `broute models`, `broute matrix`, `broute sync-telemetry`, `broute learn`, `broute spin-check`, `broute quota`, `broute watch`, `broute mcp` with fleet-wide multi-account routing, policy-aware version filtering, and Antigravity [P0] / Factory Droid / Muse support)

## 1.7.0

- `btelemetry` 0.4.0 records `ok` or `error` with optional session and worktree labels.
- Added `broute doctor [--json]` read-only health check across policy, instances, T3 SQLite/WAL, quota cache, usage snapshot freshness, skill matrix and spin alerts.
- Upgraded `broute pick` with `--explain` decision receipts (`confidence_badge`, `why`, `reasons[]`, `runner_up_deltas[]`, `follow_ups[]`), `--cross-audit-of` / `--qa-for` cross-family QA routing, and `Explore deeper:` commands while keeping default compact JSON within 750 bytes.
- Added `broute plan` multi-agent wave & cross-model QA fleet planner (`--tasks`, repeatable `--task`, `--file`, `--stdin`, `--with-qa`, `--max-per-pool`, `--compact`, `--json`) balancing tasks across healthy pools by quality, headroom and burn risk.
- Upgraded `broute quota` / `status` with per-pool burn-rate `risk` (`green`/`amber`/`red`), `eta_minutes`, `snapshot_stale`, `snapshot_age_min` and scannable `--compact` warnings.
- Upgraded `broute spin-check` with 5 spin modes (`failing_tool_loop`, `edit_oscillation`, `context_thrash`, `quota_backoff`, `read_loop`), sanitized signatures and concrete recovery actions (`escalate_model`, `switch_account`, `compact_context`, `pause_for_human`).
- Filtered synthetic/superseded rows out of default `broute matrix` with `--all`, `--role`, `--lang`, `--min-runs`, `--top`, recency weight and confidence tiers (`high`/`medium`/`low`).
- Expanded `broute mcp` with `broute_plan`, `broute_doctor`, `broute_pick` `explain` / `cross_audit_of`, strict JSON-RPC 2.0 parameter validation, and `follow_ups[]`.
- Upgraded the private `0600` local quota cache to schema 10 (`(dev, inode, mtime_ns, ctime_ns)` identity, rolling-window expiry bounds, full consumed-prefix validation, and 4096-ID `dedup_capped` full-rescan fallback) with automatic cold/live transcript refresh on `pick`.

## 1.6.0

- Sync uses `bsqlite` in process. Read-only statements include committed WAL changes. Run `./broute torture-check --all` to test sync with an empty `PATH`.
- Version 1.6.0 used Blood 0.0.28 and pinned `btelemetry` 0.2.0.

### T3 sync timings on macOS arm64

We alternated the 1.5.3 and 1.6.0 release binaries on the 48,885-row fixture in `torture.sh` before the pending update. Each ran `sync-telemetry --compact --json` with its own matrix. All samples returned 48,883 terminal runs and excluded one native helper. The table shows medians. A full scan starts without a matrix. A warm sync reuses it and checks one pending run.

| Measurement | Trials per version | 1.5.3 | 1.6.0 | Speedup |
| --- | ---: | ---: | ---: | ---: |
| Full scan, command timer | 11 | 135.37 ms | 25.33 ms | 5.34× |
| Warm sync, command timer | 31 | 5.71 ms | 1.05 ms | 5.46× |
| Full scan, wall time | 11 | 140.23 ms | 29.06 ms | 4.83× |
| Warm sync, wall time | 31 | 9.63 ms | 4.77 ms | 2.02× |

The command timer uses the local telemetry event’s `us` field. Wall time includes process startup and telemetry recording. With 256 worker threads and nested model options, the command timer showed 2.59× for a full scan and 6.13× for warm sync.

## 1.5.3

- T3 sync caches a row ID and revisits unfinished runs. Compact matrix and sync JSON omit inactive models and effort details.
- CLI and MCP use T3 identities, shared quota, local usage and the optional outcomes overlay. A newer provider reading protects an exhausted account immediately.
- Remote scans overlap. Merges preserve the latest snapshot. The pick projection lasts up to 30 minutes and expires earlier at a window boundary.
- Run `sh torture.sh` after the release build for offline CLI, MCP, SQLite, quota and configuration checks.

- Picks count file extensions, report all languages and recognize mixed code and access rules.
- Quality leads across available models. Fenced launchers inherit account mappings and Codex plan matching. Unexpired windows survive the refresh threshold.
- Text picks show two fallbacks. MCP picks accept `compact`. Use `quota --compact` for account summaries.

## 1.5.1

- All policy readers use `--policy PATH`, then `policy.json`, then `policy.toml` under `$XDG_CONFIG_HOME/broute` or `~/.config/broute`. Without a default file they keep the built-in policy. A missing explicit file fails at startup.
- MCP resolves and reads the policy for each pick, quota and spin check. The release CLI test keeps one server open across `models add` and `models pin`. The next pick sees each edit.

- Performance tasks and `--role perf` prefer the latest Gemini Neon. Security review, root and master also follow family releases.
- Model discovery combines JSON or TOML policy, optional local catalog, usage snapshots, quota and learned IDs. Dotted and hyphenated versions compare numerically and keep their original spelling.
- `models list` reports family aliases, pins and superseded models. `models add`, `pin` and `unpin` edit JSON policies atomically. Tests cover new provider releases across transcripts, outcomes, quota, routing and the release CLI.
- Audit fixes: `:latest` no longer returns an effort variant when the plain ID exists, and recognizes ISO dates and `[1m]` tags. An excluded release no longer hides its predecessor. Deprecation aliases resolve to a concrete ID. Versioned model windows apply only to that version.
- Role names ignore case and hyphens. "Optimistic", "user profile", "RSS feed" and security tasks no longer infer `perf`.
- Concurrent `models` edits cannot lose changes, and symlinked policies stay symlinks. `models list` scans cached names instead of decoding the quota cache. The picker checks each distinct model once.

## 1.5.0

- Quota JSON groups models by account. Local token estimates alone give null headroom. Known readings break ties after quality and tier. Exhausted accounts cannot be fallbacks.
- `filter_reasons` records each filtered model, its replacement and the applicable rule.
- `quota_cache_age_s` follows the reading that set the headroom. Verbose candidates add `quota_age_s`. The `refresh_quota` guardrail marks a snapshot reading older than 30 minutes. The quota table widens for long account IDs.

- `quota --live` and `watch --live` collect private schema 1 snapshots in Blood. Codex session tails, Vitals, Muse, Antigravity and optional loopback endpoints supply account windows. Each source can fail independently.
- `live_quota_tests.blood` covers matching, timestamp conversion, loopback restrictions, stale recovery, file permissions and watch refreshes.

- `usage.blood` reads local schema 1 snapshots for pick, quota and status. JSON reports the source and next reset. `usage_tests.blood` covers discovery, account matching, freshness and expiry.
- Codex percentages override soft caps. Schema 3 caches both reset times. Claude estimates discount cached prompts while retaining raw totals. Policy can map launcher IDs to shared pools.

- Pick emits a compact decision by default. Use `--verbose` or `--candidates` for the full fleet.
- The catalog includes Sonnet 5.6 and Sol 6.2. The picker recognizes documentation aliases and applies role-specific priors and effort limits.
- Workers prefer enabled fenced launchers. Root roles exclude them. Cached picks read legacy and current quota schemas and expose snapshot age. Use `--no-quota-cache` to bypass them.
- Pick builds missing T3 data. Matrix also refreshes it after 30 minutes unless disabled with `--no-auto-learn`. Optional JSON outcomes merge in memory. Run counts and verified results retain distinct confidence labels.
- `field_tests.blood` covers the CLI contract, account selection and cache lifecycle.

## Account quota updates

- Quota and pick resolve T3 IDs and share per-account limits, cooldowns and burn. Model exclusions apply to recommendations and transcript reports.
- `quota_cache.blood` merges local, file and opt-in remote observations. `account_tests.blood` checks pooled usage, cached burn, settings precedence, exclusions and mock host failures.

## 1.1.0

- `snapshot.blood`, `t3_ingest.blood`, `t3_reader.blood` and `skills_score.blood` implement offline skill learning, read-only SQLite projections, private outcome snapshots and the role/language scoreboard.
- `routing.blood` and `pick.blood` share role, language, effort, review protections, active streak handling and account failover between the CLI and MCP.
- `skill_routing_tests.blood` covers the quality prior, decay, three accounts, decline detection, effort, cache permissions, read-only SQLite and CLI/MCP parity.

## Milestones

| Milestone | Status | Notes |
|---|---|---|
| Repo bootstrap & architecture | Done | Standalone Blood package + `DESIGN.md` / `PLAN.md` |
| **Slice 0:** `broute learn` (transcript win-rate miner) + `broute spin-check` (stuck-agent detector) + `broute pick` (`<2 ms` qualified router) | Done | Pure-Blood streaming 256 KB buffer + zero-copy `std.json.Cursor` (`>500 MB/s`, `~11 MB` RSS), all 6 task buckets, 3 spin signatures with 0 false alarms, strict qualification-before-quota invariant, `BROUTE_OFF=1` |
| **Slice 1:** Live local quota estimator (`broute quota`), active cooldown failover (`broute pick --live-quota`), incremental spin watcher (`broute watch`), and thin advisory stdio MCP server (`broute mcp`) | Done | Read-only 5h/7d quota & 429 cooldown scanner (`>800 MB/s`, `~9.6 MB` peak RSS), incremental `pread` byte-offset watcher (`<10 ms` delta detection, atomic 1-line alert JSON + JSONL events), stdio JSON-RPC 2.0 MCP server honoring `BROUTE_OFF=1` & explicit user model choices |
| **Slice 2:** Multi-Account & Custom Provider Instances, Strict Latest-Model Supersession, and Antigravity [P0] / Factory Droid / Muse Support | Done | Fleet-wide `(instance_id, provider, model)` routing, Same-Flagship Account-Shift First (`claude-1` 1% -> `claude-2` `claude-opus-5-6`), strict latest-version supersession (`0` superseded models ever picked/recommended/suggested), `--instance` / `instances.toml` / T3 discovery with synthetic fallback, `--tag` fence routing, Antigravity + Factory Droid + Muse streaming, `0` lint findings |

## Slice 0 Deliverables
- `types.blood`: Shared types, task buckets, spin kinds, JSON schemas, FNV-1a hashing, zero-alloc RFC 3339 & Unix timestamp parsers, and zero-copy byte helpers.
- `learn.blood`: Read-only streaming multi-provider JSONL win-rate miner (`broute learn`) with 256 KB reusable buffer, zero-copy `std.json.Cursor`, Claude multi-block `message.id` usage deduplication, 6-bucket auto-classification, compaction/429/spin aggregation, `[SUPERSEDED]` historical visibility tagging, and atomic JSON stats export.
- `spin.blood`: Real-time spin-loop detector (`broute spin-check`) catching `REPEATED_TOOL_ERROR`, `ZERO_EDIT_BURN`, and `TEST_THRASH` with anonymized session tags, `instance_id` attribution, and strictly non-superseded qualified fallback recommendations.
- `pick.blood`: Quality-ranked fleet picker (`broute pick`) honoring `BROUTE_OFF=1`, policy-aware version filtering, Same-Flagship Account-Shift First, `--tag` routing, `--policy` (`policy.toml`/JSON), `--quota-json`, and `--live-quota`.
- `main.blood`: Unified CLI dispatcher (`sync-telemetry`, `matrix`, `learn`, `spin-check`, `pick`, `quota`, `status`, `watch`, `mcp`, `--version`, `--help`) with repeatable `--instance`, `--instances`, `--policy`, and `--tag`.
- `route_tests.blood`: Hermetic Slice 0 unit test suite covering all 6 task buckets, compaction/429/unclean completion, all 3 spin signatures + coordinator/review/clean zero-false-alarm checks, qualification-before-quota at 0% quota, `BROUTE_OFF=1`, and CLI `--json` round-trips.

## Slice 1 Deliverables
- `quota.blood`: Read-only streaming 5h/7d fleet quota headroom & 429 cooldown estimator (`broute quota`) pooled by logical account across local Claude, Codex, Antigravity, Factory Droid, and Muse transcripts (zero network calls, zero secret reads), filtering 100% of superseded models from active entries.
- `watch.blood`: Real-time incremental spin watcher (`broute watch`) using `std.sys.Fs.read_at` (`pread`) byte-offset tracking across all configured instances so each polling cycle reads only newly appended bytes and atomically writes compact 1-line alert JSON + `events.jsonl` under `--alerts-dir` without leaking private prompts or secrets.
- `mcp.blood`: Thin advisory MCP server (`broute mcp`) over stdio JSON-RPC 2.0 exposing `broute_pick` (returning `instance_id`, `provider`, `model`, `superseded_filtered`, and supporting `tag`, `explicit_model`, `live_quota`), `broute_spin_check`, and `broute_quota`, honoring `BROUTE_OFF=1`.
- `watch_quota_tests.blood`: Hermetic Slice 1 test suite covering 5h/7d quota pressure + active 429 failover, qualification-before-quota under full 429 cooldown, incremental byte-offset `broute watch` (`<10 ms` delta detection without re-reading earlier bytes), clean active sessions (`0` false alerts), and end-to-end `broute mcp` JSON-RPC 2.0 + `BROUTE_OFF=1` round-trips.

## Slice 2 Deliverables
- `policy.blood`: Policy-aware version filtering (`SupersessionIndex`, automatic same-family semver supersession preserving distinct tiers like `gpt-6.3-astra` vs `gpt-6.2-sol`) plus native `policy.toml` / JSON parser supporting `[[deprecated]]`, `[[allowed_models]]`, and `[[rules]]`.
- `instances.blood`: Multi-account and custom provider instance loader supporting repeatable `--instance <id>:<provider>:<path>[:tags]`, `--instances instances.toml`, and T3 discovery with synthetic fallback IDs (`claude-1`, `claude-2`, `codex-1`, `antigravity-1`, `factory-droid-1`, `muse-1`).
- Multi-provider transcript streaming (`learn.blood`, `quota.blood`, `watch.blood`): Added read-only streaming parsers for Antigravity (`PLANNER_RESPONSE`, `USER_INPUT`, `GENERIC`, `CHECKPOINT`, `ERROR_MESSAGE`, skipping `transcript_full.jsonl`), Factory Droid (`session_start`, `message`, sibling `.settings.json` hydration), and Muse (`payload_type` envelope + generic JSONL).
- `slice2_tests.blood`: Hermetic unit & adversarial test suite proving supersession (deprecated versions stay out even at 100% vs 1% headroom), Same-Flagship Account-Shift First (`claude-1` -> `claude-2`), custom instances (`antigravity-fenced`, `factory-droid-1`, `muse-1`) + `--tag fenced` routing + incremental `pread` watch, synthetic fallback when T3 settings are absent, and Slice 2 `broute mcp` contract.

## Historical Multi-Instance Read-Only Benchmark (Anonymized)
- **Fleet scanned:** 5,932 files (`5,611.2 MB`) across anonymized multi-account local instances (`claude-1`, `claude-2`, `claude-3`, `codex-1`, `codex-2`, `codex-3`, `antigravity-1`, `antigravity-2`, `muse-1`).
- **Latency & memory:** `15.4 s` cold / `8.7 s` warm (`~644 MB/s` warm), `11.4–11.8 MB` peak memory footprint (`13.1–13.6 MB` max RSS — `<15 MB` budget).
- **Routing decision (`broute pick --live-quota`):** `56 µs` decision latency; shifted from pressured `claude-1` (`claude-opus-5-6`, `1.0%` headroom) -> `claude-2` (`claude-opus-5-6`, `65.9%` headroom) before switching providers; `2` superseded models automatically filtered (`0` superseded models recommended).
