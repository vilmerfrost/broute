<picture>
  <source media="(prefers-color-scheme: dark)" srcset="logo/wordmark-dark.svg">
  <img src="logo/wordmark-light.svg" alt="broute" height="56">
</picture>

## Version 1.7.0

`btelemetry` 0.4.0 records `ok` or `error` and accepts optional model, account, provider, session and worktree labels.

`pick` reads an existing T3 matrix without waiting for a refresh. Run `broute matrix` to refresh a stale matrix. `quota --json` groups models under `accounts[].models`. Read `shared_pool` once per account and treat null headroom as unknown.

Use `broute COMMAND --help` for usage. Exit codes: `0` on success; `1` on runtime/I/O errors, unreadable or malformed config/data files (`--policy`, `--quota-json`, `--usage-snapshot`, `--instances`, `--instance-map`, `--stats`, `--file`, `--matrix`, `pick --session`), or `doctor` error checks; `2` on invalid flags, repeated single-value options, conflicting options, missing required arguments, invalid option values, or missing/unreadable `spin-check --session` files (with a command-specific example on stderr). A quoted task may start with another tool's flag. An empty `--files ""` means there are no changed files. Unavailable picks report counts for exhaustion, cooldowns, policy blocks and declines, plus the earliest known reset.

Use `--lang go`, `--lang c`, `golang` or a filename to identify Go or C. Plain words such as “go”, “props”, “author” and “format” no longer trigger unrelated routes. TSX and JSX files select UI work while keeping their TypeScript or JavaScript language.

broute 1.7.0 recommends a model, account and effort for a task. It runs locally and only gives advice. Cost, subscription spend, estimated quota and historical rate limits have zero weight in the model score.

## Pick a model

```sh
./broute pick --task "optimize CPU and peak RSS" --json
./broute pick --task "Change API access rules" --files A.vue,B.vue,C.vue,api.py,ci.yml --explain
./broute pick --cross-audit-of claude-opus-5-6 --task "Audit auth middleware" --explain
./broute plan --tasks "auth api|ui table|sql index|parser fix" --with-qa
./broute doctor --json
./broute pick --task "Build a parser in Blood" --json
./broute pick --task "Security review of access control" --role audit --lang ts --live-quota
./broute pick --task "Fix the Python importer" --session active.jsonl --json
```

Use `--explain` (text or `--json`) for a full decision receipt: winning model/account/effort, confidence badge (`high` / `medium` / `low`), fallback ladder, `reasons[]` (`why`), `runner_up_deltas[]` explaining why runner-ups were not chosen, and runnable `Explore deeper:` (`follow_ups[]`) commands. Use `--cross-audit-of MODEL` (or `--qa-for MODEL`) to pick the highest-ranked reviewer from a different model family than the author.

## Plan a parallel wave

```sh
./broute plan --tasks "auth middleware|billing webhook|sql migration|docs update" --with-qa
./broute plan --task "fix parser" --task "audit rbac" --max-per-pool 1 --json
./broute plan --file tasks.txt --with-qa --compact
printf '%s\n' '["task one","task two"]' | ./broute plan --stdin --with-qa --json
```

`broute plan` balances parallel tasks across all healthy provider pools using empirical quality, live headroom and burn-rate risk so a multi-agent wave never dogpiles a single low-headroom pool. Add `--with-qa` to pair each builder with a cross-model QA reviewer from a different model family, and `--max-per-pool N` to cap concurrent assignments per pool.

## Health check (`broute doctor`)

```sh
./broute doctor
./broute doctor --json
```

`broute doctor` runs a fast read-only check across policy loading, discovered instances and `--instance-map`, read-only T3 SQLite/WAL readability via `bsqlite`, private `0600` quota cache status, `usage-snapshot.json` freshness (flagging snapshots older than 30 minutes and `unknown` pools with `broute quota --live`), skill matrix age and sample counts, and spin alerts. It works cleanly with zero configuration.

The example with five files returns `"language":"vue"` and `"languages":["vue","python","yaml"]`. Extensions count once per file. Ties sort by language name. Code takes priority over docs, YAML, JSON and TOML for the primary language. `--lang` overrides that choice. Without recognized extensions, the picker matches whole words in the task.

Two code languages, four nonempty paths including a non-document file, or access-control work select `multi_file_impl`. Read-only reviews and documentation-only file lists keep their own routes.

broute ranks eligible models by quality. Unknown quota is neutral across models. A blocked account cannot win or serve as a fallback.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pick-dark.svg">
  <img src="docs/pick-light.svg" alt="Example with no learned outcomes. The auth refactor goes to Opus at 40% headroom. The README typo goes to Neon at 15%. Haiku has 100% headroom and wins neither task." width="760">
</picture>

Supply a task, role or language. Without verified evidence, the following models lead their qualified lists.

| Task or role | First choice | Effort |
| --- | --- | --- |
| Security review or access-control audit | Opus 5.6 | xhigh |
| Other review, Python, SQL or tight fix | Astra 6.3 | high |
| Blood, UI or greenfield multi-file work | Opus 5.6 | high |
| Performance and optimization | Latest Neon (initially Gemini 4) | high |
| Documentation, root or master | Neon 4, then Astra 6.3 | high |

Use `--role worker|subworker|reviewer|security_review|root|master|parent|audit|debug|docs|perf`. Coding effort is capped at `high`, including explicit `--effort` requests. Read-only security, access-control and deep audits default to `xhigh`. The language aliases `markdown`, `md`, `mdx`, `docs`, `rst` and `txt` select `docs` without a task. A reviewer gets `review_audit`. The alias `py` selects `python`.

Text shows up to two fallbacks. Add `--verbose` for all names and filter reasons. Use `pick --json` for one compact decision (up to 750 bytes on representative routes, plus about 60 for each `filter_reasons` entry). It includes the chosen `provider_instance_id` and `instance_id`, model, effort, fallback, quality, evidence, quota, guardrails and reason. The `latency_us` timer covers input loading and routing. It excludes process startup and JSON formatting. Add `--verbose` or `--candidates` to include `candidates`, `fallbacks`, `superseded_filtered`, `account_instance` and `elapsed_ms`. Unchanged cached picks reuse the private projection without opening transcripts; cold picks with live transcripts, live transcript changes, rolling-window expiries, `--live-quota`, or an explicit `--session` read transcripts.

Supply at least one of `task`, `role` or `lang` to `broute_pick`. The top level includes `provider_instance_id`, `status`, `quota_source`, `quota_headroom_pct`, `quota_cache_age_s`, `resets_at` and `resets_in_min`. MCP uses the local matrix and optional outcomes overlay. It shares the CLI's launcher mapping, cached pressure, pool rules and usage snapshot. Disabled launchers stay out. Launchers sharing a home keep distinct IDs and scan the home once. A bad `quota_json` returns JSON-RPC error `-32602`.

MCP `live_quota` and `broute_quota` update the local transcript cache. Set `compact: true` on `broute_quota` to show one summary per pool. Only pools with different model readings expand their model lists.

The MCP tool `broute_pick` accepts `role`, `lang`, `effort`, `session`, `cross_audit_of` (or `qa_for`) and `explain`, and preserves an explicit model choice. Set `compact: true` to return up to three candidates and two fallbacks. `candidate_count` and `fallback_count` give the full totals. The MCP server also exposes `broute_plan` (multi-agent wave planner with optional `with_qa` and `max_per_pool`) and `broute_doctor` (read-only health check), and includes concise `follow_ups` arrays in tool outputs. Start it with `broute mcp [--matrix PATH] [--policy PATH]`.

## Policy lookup

All policy readers use the same order, including `learn`, `sync-telemetry`, `matrix`, `watch`, `spin-check` and `mcp`.

1. `--policy PATH` selects a specific file. A missing file is an error.
2. Otherwise, broute looks for `policy.json` first and `policy.toml` second under `$XDG_CONFIG_HOME/broute` (default `~/.config/broute`).
3. With neither file present, broute uses its built-in policy. The optional model catalog still applies.

The MCP server repeats this lookup for every `broute_pick`, `broute_quota` and `broute_spin_check` call. Run `broute models add gemini-5-neon` in another terminal. The next performance pick can use the new model without a server restart. Pins and unpins also take effect on the next call. If you started MCP with `--policy PATH`, pass the same path to `models`. If that file becomes unreadable, the tool call reports an error. Restore the file and retry in the same session.

## Track model releases

`--role perf` also accepts `optimize`, `optimization`, `optimise`, `optimisation` and `performance`. Roles ignore case, and `security-review`, `security-audit` and `security` all select `security_review`. Tasks about performance, optimizations, benchmarks, profiling, latency, throughput, CPU, RSS, memory, speed or allocations infer `perf`. Words such as "optimistic", "user profile" and "RSS feed" do not. Explicit roles, review or audit requests and security work take precedence. The latest Neon leads the performance prior. Higher measured quality wins. A bucket rule can supply its own qualifications.

```sh
broute pick --role perf --json
broute models list --usage-snapshot usage.json --json
broute models add gemini-4.1-neon --policy policy.json
broute models pin gemini-4-neon --policy policy.json
broute models unpin gemini-4-neon --policy policy.json
```

`models list` shows each family, its current ID, policy pins and superseded IDs. It reads the local matrix and quota cache without scanning transcripts. The picker uses the matrix, selected quota rows and usage snapshot. Run `quota --live` to refresh the snapshot. No rebuild or policy edit is needed when a provider reports a higher version. Versions compare numerically by major, minor and patch. Both `gemini-4.1-neon` and `gemini-4-1-neon` mean 4.1.0. The returned ID keeps the provider's spelling. When one version has several IDs, `:latest` prefers the plain ID, then the `-high` variant, then the last one observed. Dates (`-20270301` or `-2027-01-15`) and context tags (`[1m]`) do not affect the version. An excluded release never supersedes an older visible one.

Use `<family>:latest` in `rules[].qualified_models`, `fallback_order` or `pinned_models`. Built-in families include `gemini-neon`, `claude-opus`, `claude-sonnet`, `claude-haiku`, `gpt-astra`, `gpt-sol` and `muse-ember`. A concrete pin keeps that ID eligible alongside the new release. An alias pin moves with the family. Exact qualifications and fallback IDs retain their existing protection.

```json
{
  "latest_models": ["gemini-4.1-neon", "claude-opus-5-7"],
  "rules": [{"bucket": "tight_fix", "qualified_models": ["gemini-neon:latest"]}],
  "fallback_order": ["gpt-astra:latest", "gpt-sol:latest"],
  "pinned_models": ["claude-opus-5-6"]
}
```

JSON and TOML policies accept `latest_models` and `catalog_models` arrays. The optional `catalog.json` in the same configuration directory accepts an array of IDs or an object with those keys, `models` or `available_models`. A `providers` object or array can also hold provider-specific lists. Schema 1 usage snapshots accept model lists at the top level and on accounts, plus individual model windows. Lists can contain strings or objects with an `id`.

`models add` updates `latest_models`. `pin` and `unpin` update `pinned_models`. These commands write JSON atomically at mode `0600`, preserve unrelated fields and skip unchanged writes. They lock the policy directory during an edit, so concurrent commands cannot lose changes, and they update the target of a symlinked policy. The default destination is `policy.json` in the configuration directory. If only a TOML policy exists, choose a JSON destination explicitly with `--policy`.

## Refresh the skill matrix

`pick` builds the default matrix on first use when T3 exists. `matrix` also refreshes data older than 30 minutes. With no T3 database they use the existing matrix or the built-in order. Use `--no-auto-learn` to skip refreshing. An explicit `--matrix PATH` stays read-only. You only need the manual commands below to import local outcomes, select another database, rescore immediately or scan transcripts.

```sh
./broute sync-telemetry --outcomes-jsonl outcomes.jsonl
./broute sync-telemetry --t3-db runs.sqlite --policy policy.toml
./broute matrix --json
./broute learn --no-t3 --outcomes-jsonl - --out stats.json < outcomes.jsonl
```

Sync and learn reload verified outcomes. They reuse decayed T3 totals and query new rows plus unfinished runs. A database replacement, a half-life change or changed normalized outcomes trigger a full scan. Delete the cached matrix after editing historical terminal rows in place.

Default `broute matrix` filters placeholder/synthetic rows (`auto`, `default`, `unknown`, empty) and superseded or excluded models, and includes recency weight and confidence tiers (`high` >= 25, `medium` >= 5, `low` < 5). Pass `--all` to inspect all rows, or filter with `--role ROLE`, `--lang LANG`, `--min-runs N` and `--top N`. Use `matrix --compact --json` or `sync-telemetry --compact --json` to omit effort breakdowns. The saved matrix retains all evidence.

Learn also scans provider transcripts and exports the legacy clean-session report. Use `--stats` to supply that proxy for buckets without verified outcomes. A clean transcript ends without an unresolved tool error, compaction or spin.

`broute` reads `~/.t3/userdata/statev2.sqlite` in process with Blood’s `bsqlite`. It needs no SQLite executable for routing or sync. One read transaction includes committed write-ahead log (WAL) rows and excludes uncommitted changes. SQLite shared-memory read marks coordinate with writers. The reader leaves the database and WAL contents unchanged. Busy reads retry for up to 250 ms. A failed read leaves the previous matrix in place.

On sync or learn, set `--t3-db PATH` or skip this step with `--no-t3`. Missing databases are skipped. The projection query separates delegated child threads from parents and excludes native helper threads. It keeps exact model IDs, observed efforts, durations and terminal status counts. Use `matrix --json` for terminal rates and the `by_effort` breakdown. Completions and speed inform the prior. Only exported outcomes count as verified samples.

Supply one JSON object per line, or use `-` for standard input.

```json
{"model":"gpt-6.3-astra","effort":"high","role":"worker","language":"python","host":"linux","true_done":true,"stop_reason":"done","times_compacted":0,"handoffs":0,"rework":false,"gate_passed":true,"p0_p1_findings":0,"retry_loops":0,"declines":0,"duration_s":900,"recorded_at":"2026-12-28T10:00:00Z"}
```

For optional remote evidence, place a JSON array of those records or an object with an `outcomes` array in `$XDG_CACHE_HOME/broute/outcomes-snapshot.json` (default `~/.cache/broute/outcomes-snapshot.json`). Use `pick --outcomes PATH` or `matrix --outcomes PATH` to override it. Missing files are ignored. This overlay is added in memory and never saved into the matrix. Supply distinct outcomes from the local JSONL export.

Each local JSONL export replaces the cached snapshot. Subsequent syncs reuse it without duplicating samples. Optional `review_text` is checked for declines and stripped before caching. The snapshot and matrix are atomically staged and saved with mode `0600` under `$XDG_CACHE_HOME/broute` (default `~/.cache/broute`). On sync or learn, `--cache PATH` moves `outcomes-snapshot.jsonl`. Use `--matrix PATH` on writers and readers to move `skill-matrix.json`.

## Quality policy

To override the default policy, pass `--policy policy.toml` to `sync-telemetry`, `matrix` and `pick`. Rerun sync after changing the half-life. The other weights apply to the cached sums on each pick.

```toml
excluded_models = ["claude-fable-*"]

[quality]
half_life_days = 14
min_samples = 15
worker_effort = "high"
audit_effort = "xhigh"
avoid_sole_reviewer = ["security", "access control", "access-control"]

[weights]
true_done_rate = 0.30
gate_first_pass_rate = 0.20
no_rework = 0.15
context_health = 0.15
no_retry = 0.10
speed_efficiency = 0.10
```

Each outcome loses half its influence per half-life. The score combines completion, first gate pass, freedom from rework or P0/P1 findings, remaining context health after compactions, limits and handoffs, freedom from retries or spins, and speed. Speed is `900 / (900 + duration_s)` with a neutral 0.5 for missing durations.

The prior combines the policy order and the exact model's other buckets. The default order starts at 0.78 and steps down by 0.06. Sparse estimates stay within 0.025 of their policy prior so a few runs cannot reverse two sparse choices. With verified outcomes, `sample_n` counts them and `win_rate` is the weighted true-done rate. Otherwise, `t3` means same-role and same-language terminal runs and `t3_general` means same-role general runs. For both, `win_rate` reports completions divided by terminal runs. These runs cannot unlock verified confidence. Explicit `--stats` clean sessions take precedence over T3 when verified evidence is absent. Confidence is `prior` without evidence, `low` below the minimum, `medium` from the minimum and `high` at twice the minimum. The scoreboard uses the default task category for each role and language. Specific tasks can have a different qualification order.

A model with a recorded review decline cannot be the sole reviewer for a protected domain. The `no_sole_security_review` guard identifies this filter. If no eligible reviewer remains, arrange dual review. A weighted `CODE_DONE` share of at least 20% adds `require_final_verification`.

## Account quota and burn rate

`quota --compact` prints a scannable dashboard with pool status, headroom %, 30-minute burn rate, time-to-exhaustion `eta_minutes`, burn-rate `risk` (`green` / `amber` / `red`), snapshot staleness (`snapshot_stale`, `snapshot_age_min`), an explicit warning + `broute quota --live` fix command whenever any pool is `unknown` or stale, and `Explore deeper:` follow-ups. `quota --live --compact` omits successful probe lines. JSON retains all rows and adds `risk`, `eta_minutes`, `snapshot_stale` and `snapshot_age_min` per pool. `broute quota` reads local transcripts. It contacts another machine only when you pass `--remote`. A regular `pick` reads the default quota cache. The `quota_cache_age_s` field reports the age in seconds of the account reading behind `quota_headroom_pct`. Without a dated reading it reports the age of the cache file, or `null` without a cache. Verbose candidates report their own `quota_age_s`. A `refresh_quota` guardrail means the chosen snapshot reading is more than 30 minutes old, so run `broute quota --live`. Use `--no-quota-cache` to bypass cache reads and writes. Use `--live-quota` for a fresh transcript scan or `--quota-json` to route from a saved report.

```sh
./broute quota --json
./broute pick --role worker --lang python --json
./broute pick --live-quota --task "Fix the export"
./broute quota --remote host-a --remote host-b --json
./broute quota --out laptop.json
./broute quota --merge-quota laptop.json,server.json
./broute quota --exclude-model 'example-*' --exclude-model other-model
```

### Collect live quota

```sh
./broute quota --live --json
./broute watch --live --interval-ms 60000
./broute quota --live --out ./usage.json
./broute pick --usage-snapshot ./usage.json --role worker --lang python --json
```

`quota --live` and `watch --live` write a schema 1 snapshot. Both use `--out PATH`, then `BROUTE_USAGE_SNAPSHOT`, then `usage_snapshot_path` in policy, then `$XDG_CACHE_HOME/broute/usage-snapshot.json` (default `~/.cache/broute/usage-snapshot.json`). The terminal report shows account headroom, source and reset time. JSON includes each window and a `probes` list with the result for each source and account. Use ordinary `quota` for model token counts, host merges and local estimates. Keep `--remote`, `--merge-quota` and `--usage-snapshot` separate from `--live`.

`watch --live` refreshes once per cycle before checking for spin. It waits the interval after each cycle. Add `--once` for one refresh. Neither command needs Python or an orchestrator. Picks read the file locally and never run these probes. The separate `pick --live-quota` flag scans local transcripts.

| Source | Reading |
| --- | --- |
| Codex | The newest valid session event in recent JSONL tails supplies primary and secondary windows. A fresher Vitals reading wins for matching 100 and 200 plans. |
| Vitals | `vitals limits --json` matches Claude accounts by email in memory. It checks the account's `.claude.json` and falls back to `~/.claude.json` for the default home. |
| Muse | `muse usage --json` supplies shared session and weekly windows. A null allowance yields `no_reading`. |
| Antigravity | `antigravity usage --json` uses PATH, then the active platform build under `~/.t3/tools/antigravity-acp`. Set `antigravity_usage_home` in JSON policy to override HOME for this command alone. |
| Factory or another pool | Set `quota_endpoints` in JSON policy. Use the pool ID, provider and a local v1 quota URL. |

Replace `PORT` with the numeric port of your local service.

```json
{"quota_endpoints":[{"id":"factory","provider":"factory","url":"http://localhost:PORT/v1/quota/aurora"}]}
```

Only HTTP to `localhost`, `127.0.0.1` or `[::1]` with an explicit port is accepted. The client connects directly to loopback and never follows redirects. Optional CLIs run concurrently with a 15-second budget each. Each endpoint has a two-second budget. The provider tools may use their own signed-in connections.

The collector writes atomically at mode `0600`. Use nonpersonal machine IDs for accounts and pools. It discards account emails, raw provider output, service URLs and home paths. On a failed probe, the collector reuses unexpired windows from the same account at the destination, retains the original observation time and sets `stale` to true. A successful reading replaces that fallback.

### Supply a local usage snapshot

By default, `pick`, `quota` and `status` (an alias for `quota`) read an optional JSON file without contacting a provider. Set `--usage-snapshot PATH`, `BROUTE_USAGE_SNAPSHOT`, or `usage_snapshot_path` in JSON policy, in that order. The last fallback is the same XDG cache path used by the live commands.

```sh
./broute pick --role worker --lang python --usage-snapshot ./usage.json --json
./broute status --usage-snapshot ./usage.json --json
```

A schema 1 collector can include labels, notes, pace and run-out forecasts. The router only needs the account and window readings.

```json
{
  "schema": 1,
  "collected_at": "2027-01-01T10:00:00Z",
  "accounts": [{
    "id": "primary", "provider": "claude", "status": "ok",
    "reading_at": "2027-01-01T10:00:00Z", "stale": false,
    "windows": [
      {"kind": "session", "used_percent": 12, "resets_at": "2027-01-01T14:00:00Z"},
      {"kind": "week", "used_percent": 59, "resets_at": "2027-01-04T00:00:00Z"}
    ]
  }]
}
```

The largest active `used_percent` wins. A `model` window applies only when its model name occurs in the candidate ID, ignoring case, and never drags down sibling models on the same account. Exhaustion is checked unrounded (`used_percent >= 100.0`), so sub-0.01% positive remaining headroom (such as `99.996%` used) remains eligible. Account-wide `session`/`week` exhaustion is preserved in exported `--quota-json` reports and honored across all models on replay. Failed accounts, empty windows and expired readings fall back to local data. A reading stays usable until its reset. A strictly newer provider reading always takes priority. A snapshot wins on equal timestamps.

### Read the numbers

Compact picks, verbose candidates and offline quota rows include `quota_source` (`snapshot`, `provider`, `estimate`, `supplied`, `unknown` or `default`). The limiting window supplies `resets_at` and rounded `resets_in_min`. Both are null when unknown. Codex reports the active primary or secondary window with the highest usage. Its percentage overrides token estimates across the pool. A recent 429 can still block routing.

`accounts[]` holds each pool’s raw `tokens_5h` and `tokens_7d` once. Nested `models[]` holds each contribution. When model windows differ, the pool reports `per_model`. Inspect the individual readings. The `--merge-quota` and `--quota-json` readers also accept older flat reports.

`billed_5h` and `billed_7d` are local weighted estimates. Claude weights cache reads at 5% and cache creation at 25%. Codex counts cached input inside the input total and weights the cached portion at 4%. Both weight output at five times its raw count. `burn_tokens_per_min` uses raw tokens from the last 30 minutes. These figures do not establish a provider limit. Reports omit guessed soft caps, while computing burn-rate `eta_minutes` and `risk` when headroom and recent burn are known.

### Resolve accounts

Quota and pick read `providerInstances` in `~/.t3/userdata/settings.json` without changing it. A known directory uses its T3 ID for `instance_id`, `provider_instance_id` and the verbose `account_instance`. Unmapped directories keep synthetic IDs. Use `--instances` to supply explicit accounts or `--instance-map` to override labels by directory or synthetic ID. Both accept TOML and JSON. Explicit account IDs stay intact. Workers, subworkers and reviewers use enabled fenced launchers where available. Root, master and parent roles exclude them. A launcher without logs inherits the pressure of its pool. Launchers sharing the same physical transcript directory (via `shared_with`, duplicate paths, or symlinks) are deduplicated during scanning across `quota`, `learn`, `spin-check`, and `watch` so each file is counted once while propagating the pool's quota and 429 cooldown state to every launcher sharing that directory. Check IDs before sharing a report or combining machines.

Antigravity and Muse each share one pool across all launchers. Factory, Droid and custom sub-droids share the `factory` pool. Other providers drop the `-fenced` suffix and keep distinct accounts separate. To override this, map provider instance IDs to logical pools or snapshot account IDs in your JSON policy.

```json
{"usage_snapshot_path": "~/usage.json", "account_pools": {"claudeAgent": "primary", "claudeAgent_2": "secondary"}}
```

Snapshot matching checks the explicit mapping, instance ID and default pool ID first. Fenced launchers inherit their physical account mapping unless explicitly mapped. Next it tries the provider's only healthy account. With several Codex accounts, an instance ID containing `100` matches a plan with `100` in its ID. The primary `codex` instance prefers `codex-200`, then the first non-100 plan.

### Filter models

Models named by a qualification rule, allowlist, pin or fallback order survive automatic version filtering. Explicit deprecations still override qualification and allowlist entries. `filter_reasons` names the replacement and rule. Detailed reasons can increase the size of compact JSON.

`quota`, `pick`, `watch` and `learn` accept repeated `--exclude-model` flags. Use an exact ID or a prefix followed by `*`. Quote wildcards in the shell. The top-level `excluded_models` array replaces the default list. CLI patterns extend it. Exclusions take precedence over pins, allowlists and fallback rules. They hide models in quota and transcript statistics and prevent recommendations. Billed tokens still count toward the shared pool. Use `quota --include-excluded` to inspect hidden rows.

### Cache and remote reports

The first scan builds a private cache in `$XDG_CACHE_HOME/broute/quota-cache.json` or `~/.cache/broute/quota-cache.json`. Its transcript paths and timestamped usage stay in a mode `0600` file. Picks can read schemas 1 through 9. A scan rebuilds them as schema 10 with weighted Claude and Codex usage, cumulative cached input, both Codex reset times, raw 429 timestamps, `(dev, inode, mtime_ns, ctime_ns)` identity, rolling-window expiry bounds (`earliest_5h_epoch_s`, `earliest_7d_epoch_s`, `cooldown_until_epoch_s`), a full consumed-prefix hash over `[0 .. byte_offset]`, and up to 4096 message-ID dedup hashes with `dedup_capped` full-rescan fallback. A private `quota-cache.json.pick` projection lasts at most 30 minutes. Cold picks with live transcripts, source changes (including same-size `ctime` / `touch -r` edits, replacements, additions or deletions), account remapping, provider resets, rolling 5h/7d or burn expiry, and cooldown expiry invalidate it sooner and refresh live transcripts on `pick`. Later scans verify `ctime` and the full consumed prefix before reusing cached stats or reading appended bytes, and age recent usage even on cache hits. Use `quota --cache PATH` for another location or `--no-cache` to skip it.

`--merge-quota` alone reads files only. Each distinct `--remote HOST` adds a live source to the local scan and any supplied files. Requests run concurrently. Merging preserves newer snapshot readings over estimates and older readings. Equal-time snapshots for the same model use the lower headroom. Each request runs `bssh exec --timeout 5s HOST -- broute quota --json`. Set `BROUTE_BSSH_BIN` to override the executable. Unavailable hosts and invalid responses appear in `remote_errors`. Other sources still contribute. Byte-identical snapshots count once. Use the same ID for the same account across hosts and distinct IDs for siblings.

## Stuck agents

`broute spin-check` (and MCP `broute_spin_check`) looks through the last 48 hours of transcripts by default. Supplying a missing or unreadable `--session` path exits `2` in CLI (JSON error with `--json`) and returns JSON-RPC `-32602` in MCP; a non-empty `--session` file with zero valid JSON lines and malformed JSONL exits `1` in CLI and returns JSON-RPC `-32602` in MCP. Fallback recommendations (`escalate_model`) are filtered against enabled fleet instances and live/supplied quota eligibility so disabled or exhausted models are never suggested. Here a test session failed the same way five times (output trimmed):

```console
$ broute spin-check --session stuck.jsonl
s-f43291c3 [TEST_THRASH] pytest failed 5x consecutively with unchanged error signature (model=claude-sonnet-5-6, bucket=tight_fix) -> reroute to gpt-6.3-astra
```

| Alert | Spin mode | What the agent did |
|---|---|---|
| `REPEATED_TOOL_ERROR` | `failing_tool_loop` | failed the same tool with matching arguments or error class 3+ times in a row |
| `TEST_THRASH` | `failing_tool_loop` | ran the same test 3+ times in a row and got the same error |
| `EDIT_OSCILLATION` | `edit_oscillation` | edited the same file 4+ times without clean progress |
| `CONTEXT_THRASH` | `context_thrash` | hit context limits or compactions 3+ times in one session |
| `QUOTA_BACKOFF` | `quota_backoff` | hit 429 or rate-limit retries 3+ times in one session |
| `ZERO_EDIT_BURN` / `READ_LOOP` | `read_loop` | burned >=40k tokens or reread the same file 4+ times on an implementation task without edits |

Each alert emits a sanitized `signature`, a `spin_mode`, a concrete `recommended_action` (`pivot_diagnostic`, `escalate_model`, `switch_account`, `compact_context` or `pause_for_human`), and `recovery_detail` naming the next model or healthier pool. At three consecutive identical tool failures, `action` is `pivot_diagnostic`. At five it becomes `reroute` (`escalate_model`). Pass the same `--session` to pick to exclude that active model for this decision. A successful call or intervening edit resets the tool-error streak. `spin-check` reports historical peaks, while `watch` follows appended records and emits escalations. Alerts use session tags and omit prompts and arguments.

## Build

Run these commands from the checkout. The tests use `sqlite3` to create independent fixtures and check JSON. The release suite runs `torture.sh` beside the binary and clears `PATH` for the T3 sync checks.

```sh
blood check && blood lint  # Blood 0.0.30
blood build --release -o ./broute
blood test
./broute torture-check --all
```

## Use

```sh
./broute learn --days 14 --out stats.json                 # score each model on your own sessions
./broute pick --stats stats.json --task "Fix the export"  # suggest a model and its fallbacks
./broute spin-check --hours 48                            # look for stuck agents
```

`--json` works on all three, and on `quota`. `BROUTE_OFF=1` turns `pick` off.

Accounts without a provider or supplied reading have `status` set to `unknown` and null headroom. At equal score and tier, a known available sibling wins. `unknown_fallbacks` lists fallback models with unknown headroom. Zero headroom, active cooldowns and rate limits exclude candidates. Unavailable picks count cooldowns first and use unrounded headroom for exhaustion. A reviewer who declined with 0.004% remaining counts as declined even when the display shows 0%.

```sh
# A minimal --quota-json file can also supply a single model estimate
{"entries": [{"model": "claude-opus-5-6", "headroom_pct": 40, "recent_429": 0}]}

# --policy: your own list for a kind of job, in order of preference
{"rules": [{"bucket": "docs_lint", "qualified_models": ["claude-haiku-5-5", "gpt-6.2-sol"]}]}
```

The picker reports `docs` for the legacy `docs_lint` policy and transcript bucket. Both spellings work in policy rules. The kinds of job are `multi_file_impl`, `tight_fix`, `review_audit`, `blood_pkg`, `docs_lint` and `ops_debug`. The built-in lists are in [pick.blood](pick.blood).

## Local usage log

Each finished call appends one JSON line to `~/.cache/bloodtools/telemetry.jsonl` through [btelemetry](https://github.com/vilmerfrost/btelemetry): the subcommand, the repository folder name, duration, peak memory, stdout bytes and exit code. It never records arguments, task text, paths or output, and nothing leaves the machine. `watch` adds its line when it exits.

MCP mode records one line per tool call. Each line uses a fixed label such as `mcp-pick` and counts the complete framed reply. Timing excludes idle time between requests. Handshakes, notifications and server shutdown add no lines.

Set `BLOODTOOLS_TELEMETRY=0` or `BLOODTOOLS_NO_TELEMETRY=1` to turn it off, or `BLOODTOOLS_TELEMETRY_FILE=PATH` to move it. This log is separate from `sync-telemetry`, which reads agent run history.

[Design](DESIGN.md) · [Plan](PLAN.md) · [Status](STATUS.md)

## License

[MIT](LICENSE).
