<picture>
  <source media="(prefers-color-scheme: dark)" srcset="logo/wordmark-dark.svg">
  <img src="logo/wordmark-light.svg" alt="broute" height="56">
</picture>

broute suggests which AI model should take a coding task, and spots agents that are stuck. It learns from the Claude Code and Codex transcripts already on your machine, and never changes them. It is a single native [Blood](https://blood-lang.org) binary.

Early work: it only prints advice. It can't switch models for you, and you have to give it your quota numbers yourself.

## The list comes before quota

Each kind of job has a list of models that may do it. broute only picks from that list, so a small model with plenty of quota left never gets the hard job.

<!-- picture -->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pick-dark.svg">
  <img src="docs/pick-light.svg" alt="Quota left: claude-haiku-5-5 100%, gpt-6.2-sol 90%, claude-sonnet-5-5 70%, gpt-6.1-sol 60%, claude-opus-5-6 40%, gpt-6.3-astra 25%, gemini-4-neon 15%, claude-opus-4-6 10%. For “Refactor the auth flow end-to-end”, the first four are not on the list and claude-opus-5-6 is picked. For “Fix a typo in the README”, only claude-opus-4-6 is not on the list and claude-haiku-5-5 is picked." width="760">
</picture>
<!-- end picture -->

The quota numbers are made up. The picks are what broute printed for them:

```console
$ broute pick --task "Refactor the auth flow end-to-end" --quota-json quota.json
pick: claude-opus-5-6 | bucket: multi_file_impl | latency: 29 us
fallbacks: gpt-6.3-astra, claude-opus-4-6, gemini-4-neon
reason: qualified for multi_file_impl (win=72.0%, n=0, quota=40.0%, 429=0)
```

`n=0` means broute had no past sessions to go on, so 72% is a starting guess and not a measurement. Run `broute learn` first and pass its file with `--stats` to use your own history. A session counts as a win if its last tool call worked, its context was never compacted and it never got stuck. That doesn't prove the work was right.

The whole command took a median of 2.2 to 2.5 ms in three sets of 300 runs on a busy Apple M5. Starting `/usr/bin/true` took 1.6 ms.

## Stuck agents

`broute spin-check` looks through the last 48 hours of transcripts. Here a test session failed the same way five times (output trimmed):

```console
$ broute spin-check --session stuck.jsonl
s-f43291c3 [TEST_THRASH] pytest failed 5x consecutively with unchanged error signature (model=claude-sonnet-5-5, bucket=tight_fix) -> switch to gpt-6.3-astra
```

| Alert | What the agent did |
|---|---|
| `REPEATED_TOOL_ERROR` | failed the same tool call 4 times in a row |
| `TEST_THRASH` | ran the same test 3 times in a row and got the same error |
| `ZERO_EDIT_BURN` | used about 40,000 tokens on a coding task without editing a file |

It checks once, when you run it. Alerts show a short tag in place of the file path, and never the prompt.

## Build

```sh
blood check && blood test          # needs Blood 0.0.23
blood build --release -o broute    # makes ./broute, about 750 KB
```

## Use

```sh
./broute learn --days 14 --out stats.json                 # score each model on your own sessions
./broute pick --stats stats.json --task "Fix the export"  # suggest a model and its fallbacks
./broute spin-check --hours 48                            # look for stuck agents
```

`--json` works on all three. `BROUTE_OFF=1` turns `pick` off.

Two optional files steer `pick`. Without a quota file, every model counts as having 80% left.

```sh
# --quota-json: how much each model has left, and its recent rate-limit errors
{"entries": [{"model": "claude-opus-5-6", "headroom_pct": 40, "recent_429": 0}]}

# --policy: your own list for a kind of job, in order of preference
{"rules": [{"bucket": "docs_lint", "qualified_models": ["claude-haiku-5-5", "gpt-6.1-sol"]}]}
```

The kinds of job are `multi_file_impl`, `tight_fix`, `review_audit`, `blood_pkg`, `docs_lint` and `ops_debug`. The built-in lists are in [pick.blood](pick.blood).

[Design](DESIGN.md) · [Plan](PLAN.md) · [Status](STATUS.md)

## License

[MIT](LICENSE).
