# broute Status

- **Toolchain:** Blood `0.0.23`
- **Status:** Bootstrapped — ready for **Slice 0 (`broute learn` + `broute spin-check` + `<2 ms` `broute pick`)**

## Milestones

| Milestone | Status | Notes |
|---|---|---|
| Repo bootstrap & architecture | Done | Standalone Blood package + `DESIGN.md` / `PLAN.md` |
| **Slice 0:** `broute learn` (transcript win-rate miner) + `broute spin-check` (stuck-agent detector) + `broute pick` (`<2 ms` qualified router) | Next | Qualification-before-quota invariant + real 14-day model scorecard |
| **Slice 1:** Live multi-provider quota headroom readers & pre-emptive 429 shifting | Planned | Shift traffic before hitting rate-limit walls |
| **Slice 2:** `agent-fleet` advisory integration behind `BROUTE_OFF=1` | Planned | Never overrides explicit user model choice |
