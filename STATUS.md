# broute Status

- **Toolchain:** Blood `0.0.23`
- **Status:** **Slice 0 + Slice 1 complete** (`broute learn`, `broute spin-check`, `broute pick --live-quota`, `broute quota`, `broute watch`, `broute mcp`) — ready for **Slice 2 (`agent-fleet` / dispatch integration)**

## Milestones

| Milestone | Status | Notes |
|---|---|---|
| Repo bootstrap & architecture | Done | Standalone Blood package + `DESIGN.md` / `PLAN.md` |
| **Slice 0:** `broute learn` (transcript win-rate miner) + `broute spin-check` (stuck-agent detector) + `broute pick` (`<2 ms` qualified router) | Done | Pure-Blood streaming 256 KB buffer + zero-copy `std.json.Cursor` (`>500 MB/s`, `~11 MB` RSS), all 6 task buckets, 3 spin signatures with 0 false alarms, strict qualification-before-quota invariant, `BROUTE_OFF=1` |
| **Slice 1:** Live local quota estimator (`broute quota`), pre-emptive anti-429 shifting (`broute pick --live-quota`), incremental spin watcher (`broute watch`), and thin advisory stdio MCP server (`broute mcp`) | Done | Read-only 5h/7d quota & 429 cooldown scanner (`>800 MB/s`, `~9.6 MB` peak RSS), incremental `pread` byte-offset watcher (`<10 ms` delta detection, atomic 1-line alert JSON + JSONL events), stdio JSON-RPC 2.0 MCP server honoring `BROUTE_OFF=1` & explicit user model choices, 16 passing unit/integration tests, `0` lint findings |
| **Slice 2:** `agent-fleet` advisory integration behind `BROUTE_OFF=1` | Next | Never overrides explicit user model choice |

## Slice 0 Deliverables
- `types.blood`: Shared types, task buckets, spin kinds, JSON schemas, FNV-1a hashing, zero-alloc RFC 3339 timestamp parser, and zero-copy byte helpers.
- `learn.blood`: Read-only streaming Claude + Codex JSONL win-rate miner (`broute learn`) with 256 KB reusable buffer, zero-copy `std.json.Cursor`, Claude multi-block `message.id` usage deduplication, 6-bucket auto-classification, compaction/429/spin aggregation, and atomic JSON stats export.
- `spin.blood`: Real-time spin-loop detector (`broute spin-check`) catching `REPEATED_TOOL_ERROR`, `ZERO_EDIT_BURN`, and `TEST_THRASH` with anonymized session tags and qualified fallback recommendations.
- `pick.blood`: Sub-millisecond (`<20 µs` measured) qualification-before-quota picker (`broute pick`) honoring `BROUTE_OFF=1`, custom `--policy` rules, `--quota-json`, and `--live-quota` cooldown-aware shifting.
- `main.blood`: Unified CLI dispatcher (`learn`, `spin-check`, `pick`, `quota`, `watch`, `mcp`, `--version`, `--help`).
- `route_tests.blood`: Hermetic Slice 0 unit test suite covering all 6 task buckets, compaction/429/unclean completion, all 3 spin signatures + coordinator/review/clean zero-false-alarm checks, qualification-before-quota at 0% quota, `BROUTE_OFF=1`, and CLI `--json` round-trips.

## Slice 1 Deliverables
- `quota.blood`: Read-only streaming 5h/7d quota headroom & 429 cooldown estimator (`broute quota`) across local Claude & Codex transcripts (zero network calls, zero secret reads), incorporating token burn, active session count, 429/overloaded/context-limit timestamps, and Codex `rate_limits` telemetry.
- `watch.blood`: Real-time incremental spin watcher (`broute watch`) using `std.sys.Fs.read_at` (`pread`) byte-offset tracking so each polling cycle reads only newly appended bytes and atomically writes compact 1-line alert JSON + `events.jsonl` under `--alerts-dir` without leaking private prompts or secrets.
- `mcp.blood`: Thin advisory MCP server (`broute mcp`) over stdio JSON-RPC 2.0 exposing `broute_pick`, `broute_spin_check`, and `broute_quota`, honoring `BROUTE_OFF=1` and never overriding explicit user model choices.
- `watch_quota_tests.blood`: Hermetic Slice 1 test suite covering 5h/7d quota pressure + 429 pre-emptive shifting, qualification-before-quota under full 429 cooldown, incremental byte-offset `broute watch` (`<10 ms` delta detection without re-reading earlier bytes), clean active sessions (`0` false alerts), and end-to-end `broute mcp` JSON-RPC 2.0 + `BROUTE_OFF=1` round-trips.
