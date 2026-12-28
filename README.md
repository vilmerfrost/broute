<picture>
  <source media="(prefers-color-scheme: dark)" srcset="logo/wordmark-dark.svg">
  <img src="logo/wordmark-light.svg" alt="broute" height="56">
</picture>

broute 1.1 recommends a model, account and effort for a task. It runs locally and only gives advice. Cost, subscription spend, estimated quota and historical rate limits have zero weight in the model score.

## Pick a model

```sh
./broute pick --task "Build a parser in Blood" --json
./broute pick --task "Security review of access control" --role audit --lang ts --live-quota
./broute pick --task "Fix the Python importer" --session active.jsonl --json
```

broute ranks qualified models by quality. It chooses the healthiest available account for the winner, then tries the next model only if every matching account is unavailable. Low estimated headroom alone cannot disqualify an account. If all qualified accounts are blocked, the model field is empty.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pick-dark.svg">
  <img src="docs/pick-light.svg" alt="Example with no learned outcomes. The auth refactor goes to Opus at 40% headroom. The README typo goes to Astra at 25%. Haiku has 100% headroom and wins neither task." width="760">
</picture>

Supply a task, role or language. Use `--role worker|reviewer|parent|audit|debug|docs` and `--lang python|blood|ts|vue|sql|shell|docs|c|bicep` to override inference from the task and files. Other domain labels also work. Coding defaults to `high`. Security, access-control and deep audits by reviewers or auditors default to `xhigh`. Use `--effort` to override the recommendation.

JSON includes `model`, `recommended_effort`, `account_instance`, `fallback_model`, `confidence`, `sample_n`, `quality_score`, `guardrails`, `reason` and `elapsed_ms`. The timer includes input loading and routing. Process startup and output formatting are separate. Ordinary picks read local files. Only an explicit live or session scan opens transcripts. The MCP tool `broute_pick` accepts `role`, `lang`, `effort` and `session` and preserves an explicit model choice. Start it with `broute mcp [--matrix PATH] [--policy PATH]`.

## Refresh the skill matrix

```sh
./broute sync-telemetry --outcomes-jsonl outcomes.jsonl
./broute sync-telemetry --t3-db runs.sqlite --policy policy.toml
./broute matrix --json
./broute learn --no-t3 --outcomes-jsonl - --out stats.json < outcomes.jsonl
```

Both sync and learn rebuild the matrix. Learn also scans provider transcripts and exports the legacy clean-session report. Use `--stats` to supply that proxy for buckets without verified outcomes. A clean transcript ends without an unresolved tool error, compaction or spin.

When present, `~/.t3/userdata/statev2.sqlite` is read by the local `sqlite3` CLI with `-readonly`, `mode=ro` and `immutable=1`. This reads checkpointed data and can lag a live WAL. Set `--t3-db PATH` or skip this step with `--no-t3`. Missing databases are skipped. The projection query separates delegated child threads from parents and excludes native helper threads. It keeps exact model IDs, observed efforts, durations and terminal status counts. Use `matrix --json` for terminal rates and the `by_effort` breakdown. Completions and speed inform the prior. Only exported outcomes count as verified samples.

Supply one JSON object per line, or use `-` for standard input.

```json
{"model":"gpt-6.3-astra","effort":"high","role":"worker","language":"python","host":"linux","true_done":true,"stop_reason":"done","times_compacted":0,"handoffs":0,"rework":false,"gate_passed":true,"p0_p1_findings":0,"retry_loops":0,"declines":0,"duration_s":900,"recorded_at":"2026-12-28T10:00:00Z"}
```

Each export replaces the cached snapshot. Subsequent syncs reuse it without duplicating samples. Optional `review_text` is checked for declines and stripped before caching. The snapshot and matrix are atomically staged and saved with mode `0600` under `$XDG_CACHE_HOME/broute` (default `~/.cache/broute`). On sync or learn, `--cache PATH` moves `outcomes-snapshot.jsonl`. Use `--matrix PATH` on writers and readers to move `skill-matrix.json`.

## Quality policy

Pass `--policy policy.toml` to sync, matrix and pick. Rerun sync after changing the half-life. The other weights apply to the cached sums on each pick.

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

The prior combines the policy order and the exact model's other buckets. The default order starts at 0.78 and steps down by 0.06. Sparse estimates stay within 0.025 of their policy prior so a few runs cannot reverse two sparse choices. Confidence is `prior` at zero verified samples, `low` below the minimum, `medium` from the minimum and `high` at twice the minimum. The scoreboard uses the default task category for each role and language. Specific tasks can have a different qualification order.

A model with a recorded review decline cannot be the sole reviewer for a protected domain. The `no_sole_security_review` guard identifies this filter. If no eligible reviewer remains, arrange dual review. A weighted `CODE_DONE` share of at least 20% adds `require_final_verification`.

## Account quota and burn rate

`broute quota` reads local transcripts. It contacts another machine only when you pass `--remote`. A regular `pick` discovers accounts and reads the default quota cache if present. Use `--live-quota` to refresh it or `--quota-json` to route from a saved report.

```sh
./broute quota --json
./broute pick --role worker --lang python --json
./broute pick --live-quota --task "Fix the export"
./broute quota --remote host-a --remote host-b --json
./broute quota --out laptop.json
./broute quota --merge-quota laptop.json,server.json
./broute quota --exclude-model 'example-*' --exclude-model other-model
```

### Read the numbers

Each row identifies a model and an account. `tokens_5h` and `tokens_7d` are the model's contribution. `account_tokens_5h`, `account_tokens_7d`, `account_headroom_pct` and `headroom_pct` describe the whole account. Read those fields once per `instance_id`. Every model on that account shares active cooldowns. Quota strips the effort suffixes `-minimal`, `-low`, `-medium`, `-high`, `-xhigh`, `-max` and `-ultra`. Skill scores keep exact model IDs.

The estimate uses the lowest observed soft caps on the account and respects tighter model or provider estimates. Both quota rows and the selected pick report `burn_tokens_per_min` from the last 30 minutes. `eta_to_5h_cap_min` divides remaining five-hour tokens by that rate. It is zero at the cap and JSON `null` when idle below the cap. The estimate assumes a constant rate and ignores future window resets.

### Resolve accounts

Quota and pick read `providerInstances` in `~/.t3/userdata/settings.json` without changing it. A known directory uses its T3 ID for `instance_id`, `provider_instance_id` and the selected `account_instance`. Unmapped directories keep synthetic IDs. Use `--instances` to supply explicit accounts or `--instance-map` to override labels by directory or synthetic ID. Both accept TOML and JSON. Explicit account IDs stay intact. Check IDs before sharing a report or combining machines.

### Filter models

`quota`, `pick`, `watch` and `learn` accept repeated `--exclude-model` flags. Use an exact ID or a prefix followed by `*`. Quote wildcards in the shell. The top-level `excluded_models` array replaces the default list. CLI patterns extend it. Exclusions take precedence over pins, allowlists and fallback rules. They hide models in quota and transcript statistics and prevent recommendations. Billed tokens still count toward the shared pool. Use `quota --include-excluded` to inspect hidden rows.

### Cache and remote reports

The first scan builds a private cache in `$XDG_CACHE_HOME/broute/quota-cache.json` or `~/.cache/broute/quota-cache.json`. Its transcript paths and timestamped usage stay in a mode `0600` file. Schema 2 rebuilds older caches once. Later scans read appended bytes and age recent usage even on cache hits. Use `quota --cache PATH` for another location or `--no-cache` to skip it.

`--merge-quota` alone reads files only. Each distinct `--remote HOST` adds a live source to the local scan and any supplied files. It runs `bssh exec --timeout 5s HOST -- broute quota --json`. Set `BROUTE_BSSH_BIN` to override the executable. Unavailable hosts and invalid responses appear in `remote_errors`. Other sources still contribute. Byte-identical snapshots count once. Use the same ID for the same account across hosts and distinct IDs for siblings.

## Stuck agents

`broute spin-check` looks through the last 48 hours of transcripts. Here a test session failed the same way five times (output trimmed):

```console
$ broute spin-check --session stuck.jsonl
s-f43291c3 [TEST_THRASH] pytest failed 5x consecutively with unchanged error signature (model=claude-sonnet-5-5, bucket=tight_fix) -> reroute to gpt-6.3-astra
```

| Alert | What the agent did |
|---|---|
| `REPEATED_TOOL_ERROR` | failed the same tool with matching arguments or error class 3 times in a row |
| `TEST_THRASH` | ran the same test 3 times in a row and got the same error |
| `ZERO_EDIT_BURN` | used about 40,000 tokens on a coding task without editing a file |

At three consecutive identical failures, `action` is `pivot_diagnostic`. Change the diagnostic approach. At five it becomes `reroute`. Pass the same `--session` to pick to exclude that active model for this decision. A successful call or intervening edit resets the streak. `spin-check` reports historical peaks, while `watch` follows appended records and emits escalations. Alerts use session tags and omit prompts and arguments.

## Build

```sh
blood check && blood lint && blood test  # Blood 0.0.25 and sqlite3 with JSON support
blood build --release -o ./broute
```

## Use

```sh
./broute learn --days 14 --out stats.json                 # score each model on your own sessions
./broute pick --stats stats.json --task "Fix the export"  # suggest a model and its fallbacks
./broute spin-check --hours 48                            # look for stuck agents
```

`--json` works on all three, and on `quota`. `BROUTE_OFF=1` turns `pick` off.

Accounts without cached, live or supplied quota data are assumed available. Set `cooldown_active` or `rate_limited` to true for an unavailable account. Use distinct `instance_id` values for siblings.

```sh
# A minimal --quota-json file can also supply a single model estimate
{"entries": [{"model": "claude-opus-5-6", "headroom_pct": 40, "recent_429": 0}]}

# --policy: your own list for a kind of job, in order of preference
{"rules": [{"bucket": "docs_lint", "qualified_models": ["claude-haiku-5-5", "gpt-6.1-sol"]}]}
```

The kinds of job are `multi_file_impl`, `tight_fix`, `review_audit`, `blood_pkg`, `docs_lint` and `ops_debug`. The built-in lists are in [pick.blood](pick.blood).

[Design](DESIGN.md) · [Plan](PLAN.md) · [Status](STATUS.md)

## License

[MIT](LICENSE).
