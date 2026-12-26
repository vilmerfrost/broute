# broute Status

- **Toolchain:** Blood `0.0.23`
- **Status:** **Slice 0 complete** (`broute learn`, `broute spin-check`, `<2 ms` `broute pick`) — ready for **Slice 1 (live provider quota readers & pre-emptive 429 shifting)**

## Milestones

| Milestone | Status | Notes |
|---|---|---|
| Repo bootstrap & architecture | Done | Standalone Blood package + `DESIGN.md` / `PLAN.md` |
| **Slice 0:** `broute learn` (transcript win-rate miner) + `broute spin-check` (stuck-agent detector) + `broute pick` (`<2 ms` qualified router) | Done | Pure-Blood streaming 256 KB buffer + zero-copy `std.json.Cursor` (`>600 MB/s`, `~11 MB` RSS), all 6 task buckets, 3 spin signatures with 0 false alarms, strict qualification-before-quota invariant, `BROUTE_OFF=1`, 11 unit tests, `0` lint findings |
| **Slice 1:** Live multi-provider quota headroom readers & pre-emptive 429 shifting | Next | Shift traffic before hitting rate-limit walls |
| **Slice 2:** `agent-fleet` advisory integration behind `BROUTE_OFF=1` | Planned | Never overrides explicit user model choice |

## Slice 0 Deliverables
- `types.blood`: Shared types, task buckets, spin kinds, JSON schemas, FNV-1a hashing, and zero-copy byte helpers.
- `learn.blood`: Read-only streaming Claude + Codex JSONL win-rate miner (`broute learn`) with 256 KB reusable buffer, zero-copy `std.json.Cursor`, Claude multi-block `message.id` usage deduplication, 6-bucket auto-classification, compaction/429/spin aggregation, and atomic JSON stats export.
- `spin.blood`: Real-time spin-loop detector (`broute spin-check`) catching `REPEATED_TOOL_ERROR`, `ZERO_EDIT_BURN`, and `TEST_THRASH` with anonymized session tags and qualified fallback recommendations.
- `pick.blood`: Sub-millisecond (`<20 µs` measured) qualification-before-quota picker (`broute pick`) honoring `BROUTE_OFF=1`, custom `--policy` rules, and `--quota-json` headroom/429 penalties.
- `main.blood`: Unified CLI dispatcher (`learn`, `spin-check`, `pick`, `--version`, `--help`).
- `route_tests.blood`: Hermetic unit test suite covering all 6 task buckets, compaction/429/unclean completion, all 3 spin signatures + coordinator/review/clean zero-false-alarm checks, qualification-before-quota at 0% quota, `BROUTE_OFF=1`, and CLI `--json` round-trips.
