# broute — Master Execution Plan (Slice 0 -> Slice 2)

> **Purpose:** Self-contained, agent-executable build plan for `broute` so any fresh session can pick up the next slice immediately.
>
> **Companion docs:** [DESIGN.md](DESIGN.md) · [STATUS.md](STATUS.md)

---

## Non-Negotiable Rules (Every Slice)
1. **Data-backed routing, never blind guesswork:** Every model score comes from measured historical transcript outcomes + explicit qualification rules.
2. **Qualification before quota:** Never route a high-risk/complex task to an unqualified model just because it has idle quota.
3. **100% read-only on transcripts:** Never modify local session files or leak private session text/secrets.
4. **Instant speed & tiny compute:** Target `>=500 MB/s` transcript learning and `<2 ms` routing decisions in `<30 MB` RAM.
5. **Public-repo hygiene:** Zero private client names, hostnames, secrets, or personal absolute paths committed to the repo.

---

## Slice 0 — Transcript Win-Rate Miner (`broute learn`) & Spin-Loop Detector (`broute spin-check`)
**Goal:** Build a streaming pure-Blood analyzer (`broute learn`) that mines real local Claude (`~/.claude/projects/**/*.jsonl`) and Codex (`~/.codex/sessions/**/*.jsonl`) sessions to build a real `(task_category × model)` win-rate/efficiency scorecard, plus `broute spin-check` to detect stuck/spinning sessions with zero false alarms.

### 0.1 Streaming Session Outcome & Task Classifier (`learn.blood`)
- Stream Claude and Codex JSONL transcripts read-only (reusable 256 KB buffer + zero-copy `std.json.Cursor`).
- Classify each session automatically from its initial prompt & tool footprint into clean task buckets:
  - `multi_file_impl` (4+ distinct files edited),
  - `tight_fix` (1–3 files edited),
  - `review_audit` (read/search/diff heavy, 0 edits),
  - `blood_pkg` (`.blood` / `package.blood` edits or `blood check`/`blood test` runs),
  - `docs_lint` (markdown/config/lint only),
  - `ops_debug` (shell/deploy/service debugging).
- Extract per-session metrics by exact model name:
  - sessions count, avg turns, avg input/output tokens, files edited,
  - clean-completion proxy (ended without unresolved final tool error, compaction, or spin),
  - `context_limit` / compaction rate, rate-limit/429 error count, and spin count.
- Persist the anonymized aggregate model scorecard to a compact local JSON/bsqlite stats file (`--out PATH`).

### 0.2 Spin-Loop Detector (`spin.blood`)
- `broute spin-check [--claude-dir PATH] [--codex-dir PATH] [--hours N] [--session PATH] [--json]`:
  - Detects 3 high-signal spin signatures:
    1. **`REPEATED_TOOL_ERROR`:** Pivot at three identical failures and reroute at five. A success or edit resets the streak.
    2. **`ZERO_EDIT_BURN`:** `>= 40,000` new output/tool tokens burned on an implementation session with `0` file edits.
    3. **`TEST_THRASH`:** Running the exact same failing test command `>= 3` times consecutively with identical error signature.
  - Emits crisp 1-line diagnosis + suggested qualified fallback model (never printing private prompts or secrets).

### 0.3 `<2 ms` Qualified Model Picker (`pick.blood`)
- `broute pick --stats PATH --task "..." [--files f1,f2] [--quota-json PATH] [--policy PATH] [--json]`:
  - Classifies task category in `<1 ms`, filters strictly to **qualified models** for that category, scores verified quality with a model prior and chooses the healthiest available account, and prints top pick + fallback chain + 1-line reason in `<2 ms`.

### 0.4 Verification & Live Run
- Thorough unit tests (`route_tests.blood`) with synthetic Claude + Codex transcripts covering all 6 task buckets, all 3 spin signatures (plus clean sessions -> 0 false spin alerts!), qualification-before-quota enforcement (proves a hard task NEVER routes to an unqualified model even at 0% quota!), `BROUTE_OFF=1`, and `--json` round-trips.
- Run `blood check`, `blood lint`, `blood test`, and `blood build --release -o ./broute`.
- Run `./broute learn --days 14 --out /tmp/broute-stats.json` and `./broute spin-check --hours 48` live read-only on this Mac and report the anonymized aggregate scorecard + scan speed in your reply (NEVER commit `/tmp/broute-stats.json` or private session IDs!).
- Update `STATUS.md` cleanly and commit on `main`.

---

## Slice 1 — Live Provider Quota Readers & Account Failover
- Ingest live quota/window snapshots across all configured providers/accounts to rank sibling accounts and skip active cooldowns.

---

## Slice 2 — `agent-fleet` / Dispatch Advisory Integration (`BROUTE_OFF=1`)
- Optional 1-line routing recommendation on worker dispatch + real-time spin alerts to coordinator inbox (never overriding explicit user model selection).
