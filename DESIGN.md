# broute Architecture & Design

## Routing in 1.7.0

`policy.blood` compares numeric versions independently of the exact ID returned to a provider. The picker collects model evidence before it builds qualification tiers. Policy aliases and the role priors for security review, root, master and performance use the same family index. The performance prior favors Neon. A higher measured score takes precedence. `models.blood` lists the index and replaces only the selected JSON policy array through a private atomic file. It resolves symlinks and holds a lock on the policy directory from read to rename. Listing scans the compact quota cache for model keys instead of decoding it. The index keeps parsed versions, and the picker checks each distinct model once.

1. `learn` and `sync-telemetry` read terminal T3 runs and external outcomes. The private matrix records the database device and inode, sync time, half-life, normalized outcome fingerprint, greatest row ID and unfinished IDs. Warm syncs decay run sums and select new or unfinished rows. A different database, changed evidence or half-life, a lower maximum row ID or an unusable cursor triggers a full scan. This assumes terminal runs are immutable. Delete the cached matrix to rebuild after in-place history edits. One read-only `bsqlite` transaction pins the snapshot across prepared statements. The reader gets typed columns directly, decodes only the original T3 payload and retains language labels instead of workspace paths. It counts distinct native helpers and excludes them even when also marked as workers. A busy retry starts from verified evidence so a partial scan cannot double count. The snapshot stores normalized outcomes without review text. Both files use atomic private writes. CLI pick only builds a missing matrix. Matrix also refreshes stale data. They apply optional JSON exports in memory. T3 proxy counts stay separate from verified observations.
2. `skills_score.blood` accumulates exponentially decayed component sums for each role, language and model. The prior uses other buckets for that model and the policy order. A successful turn can inform reliability without supplying a gate result.
3. `pick` and `broute_pick` share the offline picker. Qualification, supersession, decline history and active session failures constrain eligibility. File extension counts select the primary code language. Prompt words supply missing evidence. Each model gets one quality score. Unknown headroom only breaks ties after score and tier. Availability determines whether it can run, then headroom orders sibling accounts. No cost or quota enters quality.
4. `spin-check` reports peak failure streaks. `watch` follows appends and emits threshold crossings. `pick --session` uses the current streak to avoid penalizing a recovered session.

## Quota data flow

Directory discovery resolves T3 instance IDs before scanning. The CLI lists independent roots in parallel and keeps a single cache writer. Each file retains recent usage timestamps and parser offsets. Local scans, cached picks and host merges apply one account pool to each visible model row. The router uses this pool for account health. Exclusions constrain the eligible model list. A private short-lived projection caches pooled rows by file identity, timestamps and fleet. The projection key includes the policy pool map. It expires at the next provider reset, burn or cooldown boundary. The schema 10 file cache stores both Codex windows, raw 429 timestamps, `(dev, inode, mtime_ns, ctime_ns)` identity, rolling-window expiry timestamps (`earliest_5h_epoch_s`, `earliest_7d_epoch_s`, `cooldown_until_epoch_s`), the full consumed-prefix hash over `[0 .. byte_offset]`, and up to 4096 message-ID dedup hashes with a `dedup_capped` full-rescan fallback. Cold `pick` also runs a live transcript scan when no cache exists yet and configured roots contain live transcript files. The newest provider percentage in a pool supersedes token estimates. `usage.blood` reads the optional local schema 1 file separately on each CLI invocation and evaluates model constraints after pooling. Role filtering runs before ranking and preserves physical scan roots. Only an explicit `quota --remote` starts bssh.

## Live quota collection

`quota --live` and each `watch --live` cycle call `refresh_live`. The process batch keeps an independent timeout and result for each optional CLI. The Codex reader checks the newest 12 recent files per instance, up to 512 KiB per tail. It compares event time with the Vitals measurement minus the reported age. Claude matching uses the local OAuth email only in memory.

`quota_endpoint.blood` constructs a numeric loopback socket directly from the validated authority. The HTTP/1.0 request uses an origin-form path and asks for connection close. The reader bounds the response to 1 MiB and accepts only status 200. No DNS, proxy or redirect handling is involved.

The collector reconstructs windows from allowed fields, removes expired readings and stages a private schema 1 replacement. It preserves observation times when falling back to an older reading. The report lists each attempt separately from the selected source. Picks retain their existing file-only quota input.

## Core Safety & Quality Invariants

1. **Qualification before quota:** A task category ONLY considers models in its qualified tier (backed by historical win rates + explicit policy rules). Free quota alone never downgrades a critical task.
2. **Never overrides explicit user choice:** If the user specifies a model, `broute` is purely advisory.
3. **100% read-only on transcripts & repos:** Never mutates session logs, configs, or target workspaces.
4. **Instant kill switch:** `BROUTE_OFF=1` disables picks and MCP advice. Standalone quota and spin checks remain available.
5. **Public-repo hygiene:** Zero private paths, account identifiers, secrets, or client names in committed files.
