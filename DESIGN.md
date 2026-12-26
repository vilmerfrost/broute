# broute Architecture & Design

## Core Thesis

Squeeze **2×–3× more completed work** out of existing multi-provider AI subscriptions using **one `<2 ms` native Blood `0.0.23+` binary** that:
1. Mines real historical transcripts at `~1 GB/s` to learn actual **win-rate, turn efficiency, context-limit rate, and spin rate per (task category × model)**,
2. Routes each new task strictly among **qualified models** for that job class (never dumping hard architecture/auth/E2E tasks onto weak models just because quota is free!), balancing around live quota/rate-limit headroom,
3. Detects **spinning/stuck agents in real time** (repeated failing errors, high token burn with zero file edits) and recommends an immediate qualified fallback handoff.

---

## Core Safety & Quality Invariants

1. **Qualification before quota:** A task category ONLY considers models in its qualified tier (backed by historical win rates + explicit policy rules). Free quota alone never downgrades a critical task.
2. **Never overrides explicit user choice:** If the user specifies a model, `broute` is purely advisory.
3. **100% read-only on transcripts & repos:** Never mutates session logs, configs, or target workspaces.
4. **Instant kill switch:** `BROUTE_OFF=1` disables routing/advisories cleanly.
5. **Public-repo hygiene:** Zero private paths, account identifiers, secrets, or client names in committed files.
