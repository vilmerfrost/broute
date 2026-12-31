#!/bin/sh
# Release binary checks. Keep every input, probe, cache and report in one disposable home.
set -eu
bin=$(pwd)/broute
root=$(mktemp -d /tmp/broute-torture.XXXXXXXX)
trap 'rm -rf "$root"' EXIT
trap 'exit 1' HUP INT TERM
cd "$root"
export HOME="$root" XDG_CONFIG_HOME="$root/config" XDG_CACHE_HOME="$root/cache"
export BLOODTOOLS_TELEMETRY=0 TMPDIR="$root"
unset BROUTE_OFF BROUTE_USAGE_SNAPSHOT BROUTE_BSSH_BIN
mkdir -p bin config/broute cache/broute .t3/userdata .claude/projects .codex/sessions
for name in vitals muse antigravity; do
    printf '#!/bin/sh\nexit 1\n' > "bin/$name"
    chmod 700 "bin/$name"
done
export PATH="$root/bin:/usr/bin:/bin:$PATH"
checks=0
check_sql() {
    result=$(sqlite3 -init /dev/null :memory: "SELECT ($1);")
    if [ "$result" != 1 ]; then
        printf 'Failed assertion %s\n' "$1" >&2
        exit 1
    fi
    checks=$((checks + 1))
}
expect_usage() {
    example=$1
    shift
    code=0
    "$bin" "$@" >out 2>err || code=$?
    [ "$code" = 2 ] || exit 1
    case "$(cat err)" in *"Try broute $example"*) ;; *) cat err >&2; exit 1 ;; esac
    checks=$((checks + 1))
}
"$bin" pick --task "--strict-blood fails" --files "" --json >out
check_sql "json_extract(readfile('out'),'$.role')='worker'"
"$bin" pick --task "fix Vue props binding" --json >out
check_sql "json_extract(readfile('out'),'$.bucket')='multi_file_impl'"
"$bin" pick --task "go fix retry loops" --json >out
check_sql "json_extract(readfile('out'),'$.language')='general' AND json_extract(readfile('out'),'$.bucket')='tight_fix'"
"$bin" pick --files App.tsx --task "update component" --json >out
check_sql "json_extract(readfile('out'),'$.bucket')='multi_file_impl'"
expect_usage pick pick --task --json
expect_usage pick pick --task "--bogus title" --files "" --files ""
for name in models quota sync-telemetry matrix watch spin-check learn mcp doctor plan; do
    expect_usage "$name" "$name" --bogus
done
printf 'CLI routing and diagnostics passed\n'

# A declined reviewer with positive headroom that displays as 0% must count once.
printf '%s\n' '{"rules":[{"bucket":"review_audit","qualified_models":["gpt-6.3-astra"]}]}' >config/broute/policy.json
printf '[{"model":"gpt-6.3-astra","role":"reviewer","language":"blood","true_done":true,"declines":1,"recorded_at":"%s"}]\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" >cache/broute/outcomes-snapshot.json
printf '%s\n' '{"entries":[{"model":"gpt-6.3-astra","headroom_pct":0.004,"quota_source":"provider"}]}' >tiny.json
"$bin" pick --role security_review --lang blood --quota-json tiny.json --json >cli
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"broute_pick","arguments":{"role":"security_review","lang":"blood","quota_json":"tiny.json"}}}' | "$bin" mcp >response
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('response'),'$.result.content[0].text');" >mcp
for result_file in cli mcp; do
    check_sql "json_extract(readfile('$result_file'),'$.status')='unavailable' AND instr(json_extract(readfile('$result_file'),'$.reason'),'(0 at 0%, 0 cooldown, 0 policy blocked, 1 declined)')>0"
done
rm config/broute/policy.json cache/broute/outcomes-snapshot.json
printf 'CLI and MCP rounded headroom counts passed\n'

sqlite3 -init /dev/null runs.db <<'SQL'
CREATE TABLE projection_projects(project_id,workspace_root);
CREATE TABLE orchestration_v2_projection_threads(thread_id,project_id);
CREATE TABLE orchestration_v2_projection_runs(thread_id,status,requested_at,completed_at,payload_json);
CREATE TABLE orchestration_v2_projection_subagents(child_thread_id,origin);
INSERT INTO orchestration_v2_projection_subagents VALUES(1,'app_owned'),(2,'provider_native');
WITH RECURSIVE seq(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM seq WHERE i<48882)
INSERT INTO orchestration_v2_projection_runs
SELECT 1,'completed','2026-01-01T10:00:00Z','2026-01-01T10:01:00Z','{"model":"gpt-6.3-astra","effort":"high"}' FROM seq;
INSERT INTO orchestration_v2_projection_runs VALUES
(2,'completed','2026-01-01T10:00:00Z',NULL,'{"model":"helper"}'),
(1,'running','2026-01-01T10:00:00Z',NULL,'{"model":"gpt-6.3-astra"}'),
(1,'failed','2026-01-01T10:00:00Z',NULL,'{"model":"auto"}');
SQL
PATH="" "$bin" sync-telemetry --t3-db runs.db --json >cold
check_sql "json_extract(readfile('cold'),'$.t3_runs')=48883 AND json_extract(readfile('cold'),'$.native_excluded')=1"
sqlite3 -init /dev/null runs.db "UPDATE orchestration_v2_projection_runs SET status='completed' WHERE status='running';"
PATH="" "$bin" sync-telemetry --t3-db runs.db --compact --json >warm
check_sql "json_extract(readfile('warm'),'$.t3_runs')=48884 AND json_array_length(readfile('warm'),'$.rows')=1 AND instr(CAST(readfile('warm') AS TEXT),'by_effort')=0"
PATH="" "$bin" sync-telemetry --t3-db runs.db --json >again
check_sql "json_extract(readfile('again'),'$.t3_runs')=48884 AND instr(CAST(readfile('again') AS TEXT),'by_effort')>0"
"$bin" matrix --compact --json >small
check_sql "json_array_length(readfile('small'))=1 AND instr(CAST(readfile('small') AS TEXT),'by_effort')=0"
printf '48,882 terminal runs, pending completion and compact output passed with empty PATH\n'

printf '%s\n' '{"usage_snapshot_path":"~/policy-usage.json"}' >config/broute/policy.json
"$bin" quota --live --json >out
check_sql "json_extract(readfile('policy-usage.json'),'$.schema')=1"
export BROUTE_USAGE_SNAPSHOT="$root/env-usage.json"
"$bin" watch --live --once --json >out
check_sql "json_extract(readfile('env-usage.json'),'$.schema')=1"
"$bin" quota --live --out explicit.json --json >out
check_sql "json_extract(readfile('explicit.json'),'$.schema')=1"
unset BROUTE_USAGE_SNAPSHOT
printf '{}\n' >config/broute/policy.json
"$bin" quota --live --json >out
check_sql "json_extract(readfile('cache/broute/usage-snapshot.json'),'$.schema')=1"
printf 'Live snapshot paths passed with offline probes\n'

cat >.t3/userdata/settings.json <<'JSON'
{"providerInstances":{"writer-fenced":{"driver":"claudeAgent","config":{"homePath":"~/.claude"}},"writer":{"driver":"claudeAgent","config":{"homePath":"~/.claude"}},"off":{"driver":"codex","enabled":false}}}
JSON
now=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
printf '{"type":"assistant","timestamp":"%s","message":{"id":"a","model":"claude-opus-5-6","usage":{"input_tokens":200},"content":[]}}\n' "$now" >.claude/projects/chat.jsonl
printf '{"schema":1,"collected_at":"%s","accounts":[{"id":"writer","provider":"claude","status":"ok","windows":[{"kind":"week","used_percent":22,"resets_at":"2099-01-01T00:00:00Z"}]},{"id":"other","provider":"claude","status":"ok","windows":[{"kind":"week","used_percent":99}]}]}\n' "$now" >cache/broute/usage-snapshot.json
printf '[{"model":"claude-opus-5-6","role":"worker","language":"vue","true_done":true,"recorded_at":"%s"}]\n' "$now" >cache/broute/outcomes-snapshot.json
"$bin" quota --json >out
"$bin" pick --role worker --lang vue --json >cli
check_sql "json_extract(readfile('cli'),'$.provider_instance_id')='writer-fenced' AND json_extract(readfile('cli'),'$.quota_headroom_pct')=78"
check_sql "json_extract(readfile('cache/broute/quota-cache.json.pick'),'$.expires_ns')-json_extract(readfile('cache/broute/quota-cache.json.pick'),'$.created_ns')>60000000000"
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"broute_pick","arguments":{"role":"worker","lang":"vue"}}}' | "$bin" mcp >response
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('response'),'$.result.content[0].text');" >mcp
for key in model provider_instance_id quota_headroom_pct status quota_source resets_at sample_n; do
    check_sql "json_extract(readfile('cli'),'$.$key')=json_extract(readfile('mcp'),'$.$key')"
done
check_sql "json_extract(readfile('mcp'),'$.sample_n')=1 AND json_extract(readfile('mcp'),'$.resets_in_min')>0 AND json_extract(readfile('mcp'),'$.quota_cache_age_s')>=0"
printf '%s\n' '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"broute_quota","arguments":{"compact":true}}}' | "$bin" mcp >response
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('response'),'$.result.content[0].text');" >compact
check_sql "json_extract(readfile('compact'),'$.cache_hits')=1 AND json_array_length(readfile('compact'),'$.accounts[0].models')=0"
printf 'CLI and MCP parity passed\n'
# A recent snapshot must not clear a newer provider block.
older=$(sqlite3 -init /dev/null :memory: "SELECT strftime('%Y-%m-%dT%H:%M:%SZ','now','-5 minutes')")
reset=$(($(date +%s) + 840))
printf '{"schema":1,"collected_at":"%s","accounts":[{"id":"only","provider":"codex","status":"ok","windows":[{"kind":"week","used_percent":10}]}]}\n' "$older" >cache/broute/usage-snapshot.json
printf '{"timestamp":"%s","type":"turn_context","payload":{"model":"gpt-6.3-astra"}}\n' "$now" >.codex/sessions/log.jsonl
printf '{"timestamp":"%s","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":100,"resets_at":%s}}}}\n' "$now" "$reset" >>.codex/sessions/log.jsonl
"$bin" pick --instance "only:codex:$root/.codex/sessions" --role worker --live-quota --json >blocked
check_sql "json_extract(readfile('blocked'),'$.model')='' AND instr(json_extract(readfile('blocked'),'$.reason'),'at 0%')>0 AND instr(json_extract(readfile('blocked'),'$.reason'),'next reset')>0"
rm cache/broute/usage-snapshot.json
for source in snapshot estimate; do
    printf '{"version":"1.6.0","window_hours":5,"weekly_days":7,"generated_at":"","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1.0,"entries":[{"model":"gpt-6.3-astra","instance_id":"one","provider":"codex","headroom_pct":40,"quota_source":"%s","reading_ns":10}]}\n' "$source" >"$source"
done
for order in estimate,snapshot snapshot,estimate; do
    "$bin" quota --merge-quota "$order" --json >merged
    check_sql "json_extract(readfile('merged'),'$.accounts[0].quota_source')='snapshot' AND json_extract(readfile('merged'),'$.accounts[0].headroom_pct')=40"
done

# SOTA release checks: doctor, pick --explain & --cross-audit-of, plan --with-qa,
# quota burn-rate risk/staleness, spin-check modes, matrix filters, and MCP tools.
"$bin" doctor --json >doc
check_sql "json_array_length(readfile('doc'),'$.checks')=7 AND json_array_length(readfile('doc'),'$.follow_ups')>=2"
# With only Claude enabled in settings.json, cross-audit of Claude must refuse Claude.
"$bin" pick --task "Audit auth rules" --cross-audit-of claude-opus-5-6 --explain --json >exp_refuse
check_sql "json_extract(readfile('exp_refuse'),'$.model')='' AND json_array_length(readfile('exp_refuse'),'$.runner_up_deltas')>=1"
# With both Claude and Codex enabled, cross-audit picks Codex and plan --with-qa pairs across families.
cat >.t3/userdata/settings.json <<'JSON'
{"providerInstances":{"writer-fenced":{"driver":"claudeAgent","config":{"homePath":"~/.claude"}},"codex-fenced":{"driver":"codex","config":{"homePath":"~/.codex"}}}}
JSON
rm -f .codex/sessions/log.jsonl cache/broute/quota-cache.json cache/broute/quota-cache.json.pick
"$bin" pick --task "Audit auth rules" --cross-audit-of claude-opus-5-6 --explain --json >exp
check_sql "json_extract(readfile('exp'),'$.model')!='' AND instr(json_extract(readfile('exp'),'$.model'),'claude')=0 AND json_array_length(readfile('exp'),'$.reasons')>=2 AND json_array_length(readfile('exp'),'$.runner_up_deltas')>=1 AND json_array_length(readfile('exp'),'$.follow_ups')>=3"
"$bin" plan --tasks "auth api|sql query|ui form" --with-qa --json >plan
check_sql "json_extract(readfile('plan'),'$.total_tasks')=3 AND json_extract(readfile('plan'),'$.with_qa')=1 AND json_extract(readfile('plan'),'$.assignments[0].qa.model')!=''"
"$bin" matrix --all --json >mat_all
"$bin" matrix --role worker --top 1 --json >mat_top
check_sql "json_array_length(readfile('mat_all'))>=1 AND json_array_length(readfile('mat_top'))<=1"
printf '%s\n' '{"jsonrpc":"2.0","id":10,"method":"tools/list"}' | "$bin" mcp >mcp_list
check_sql "instr(readfile('mcp_list'),'broute_plan')>0 AND instr(readfile('mcp_list'),'broute_doctor')>0"
printf '%s\n' '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"broute_doctor","arguments":{}}}' | "$bin" mcp >mcp_doc_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('mcp_doc_raw'),'$.result.content[0].text');" >mcp_doc
check_sql "json_array_length(readfile('mcp_doc'),'$.checks')=7"
printf '%s\n' '{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["fix parser","add tests"],"with_qa":true}}}' | "$bin" mcp >mcp_plan_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('mcp_plan_raw'),'$.result.content[0].text');" >mcp_plan
check_sql "json_extract(readfile('mcp_plan'),'$.total_tasks')=2 AND json_extract(readfile('mcp_plan'),'$.assignments[0].qa.model')!=''"

# Audit regression checks (all 7 blockers + 3 polish items).
# 1a. --max-per-pool strictly honored across builder + QA with loud warnings[].
"$bin" plan --tasks "a|b|c" --with-qa --max-per-pool 1 --json >plan_cap
check_sql "json_array_length(readfile('plan_cap'),'$.warnings')>=1 AND (SELECT MAX(json_extract(value,'$.assigned_builders')+json_extract(value,'$.assigned_qa')) FROM json_each(readfile('plan_cap'),'$.pools'))<=1"
# 1b. 12-task 5%/95%/70% Codex pools must not drain the 5% pool.
printf '{"entries":[{"instance_id":"cx-5","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":5},{"instance_id":"cx-95","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95},{"instance_id":"cx-70","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":70}]}\n' >q12.json
"$bin" plan --tasks "t1|t2|t3|t4|t5|t6|t7|t8|t9|t10|t11|t12" --quota-json q12.json --json >plan12
check_sql "COALESCE((SELECT json_extract(value,'$.assigned_builders') FROM json_each(readfile('plan12'),'$.pools') WHERE json_extract(value,'$.shared_pool')='cx-5'),0)=0"
# 2. Corrupt/invalid policy files fail doctor with [FAIL] / error / exit 1.
for badbody in "not valid JSON" "" "[" "[]" "null"; do
    printf '%s' "$badbody" >bad_pol.json
    code=0; "$bin" doctor --policy bad_pol.json --json >doc_bad || code=$?
    [ "$code" -ne 0 ] || exit 1
    check_sql "json_extract(readfile('doc_bad'),'$.status')='error'"
done
code=0; "$bin" doctor --policy bad_pol.json >doc_bad_txt || code=$?
[ "$code" -ne 0 ] || exit 1
case "$(cat doc_bad_txt)" in *"[FAIL]"*) ;; *) cat doc_bad_txt >&2; exit 1 ;; esac
checks=$((checks + 1))
# 3. 6 distinct edits + passing pytest -> 0 spin alerts; custom tool name sanitized.
rm -f healthy_6.jsonl custom_spin.jsonl
printf '{"type":"user","message":{"role":"user","content":"Implement 6 features"}}\n' >healthy_6.jsonl
for idx in 1 2 3 4 5 6; do
    printf '{"type":"assistant","message":{"id":"h_%s","model":"claude-opus-5-6","usage":{"input_tokens":200,"output_tokens":50},"content":[{"type":"tool_use","id":"e_%s","name":"Edit","input":{"file_path":"src/app.py","old_string":"a%s","new_string":"b%s"}},{"type":"tool_use","id":"p_%s","name":"Bash","input":{"command":"pytest -k test_%s"}}]}}\n' "$idx" "$idx" "$idx" "$idx" "$idx" "$idx" >>healthy_6.jsonl
    printf '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"e_%s","is_error":false,"content":"ok"},{"type":"tool_result","tool_use_id":"p_%s","is_error":false,"content":"1 passed"}]}}\n' "$idx" "$idx" >>healthy_6.jsonl
done
"$bin" spin-check --session healthy_6.jsonl --json >spin_ok
check_sql "json_array_length(readfile('spin_ok'),'$.alerts')=0"
# 3b. Batch-edit -> batch-verify: 6 distinct edits in a row followed by 6 passing pytest runs -> 0 spin alerts.
rm -f healthy_batch_6.jsonl
printf '{"type":"user","message":{"role":"user","content":"Implement 6 features in batch"}}\n' >healthy_batch_6.jsonl
for idx in 1 2 3 4 5 6; do
    printf '{"type":"assistant","message":{"id":"be_%s","model":"claude-opus-5-6","usage":{"input_tokens":200,"output_tokens":50},"content":[{"type":"tool_use","id":"bed_%s","name":"Edit","input":{"file_path":"src/app.py","old_string":"a%s","new_string":"b%s"}}]}}\n' "$idx" "$idx" "$idx" "$idx" >>healthy_batch_6.jsonl
    printf '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"bed_%s","is_error":false,"content":"ok"}]}}\n' "$idx" >>healthy_batch_6.jsonl
done
for idx in 1 2 3 4 5 6; do
    printf '{"type":"assistant","message":{"id":"bt_%s","model":"claude-opus-5-6","usage":{"input_tokens":200,"output_tokens":50},"content":[{"type":"tool_use","id":"bpt_%s","name":"Bash","input":{"command":"pytest -k test_%s"}}]}}\n' "$idx" "$idx" "$idx" >>healthy_batch_6.jsonl
    printf '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"bpt_%s","is_error":false,"content":"1 passed"}]}}\n' "$idx" >>healthy_batch_6.jsonl
done
"$bin" spin-check --session healthy_batch_6.jsonl --json >spin_batch_ok
check_sql "json_array_length(readfile('spin_batch_ok'),'$.alerts')=0"
printf '{"type":"user","message":{"role":"user","content":"Run custom check"}}\n' >custom_spin.jsonl
for idx in 1 2 3 4; do
    printf '{"type":"assistant","message":{"id":"c_%s","model":"gpt-6.3-astra","usage":{"input_tokens":100,"output_tokens":20},"content":[{"type":"tool_use","id":"cu_%s","name":"private_secret_token_tool","input":{"x":1}}]}}\n' "$idx" "$idx" >>custom_spin.jsonl
    printf '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"cu_%s","is_error":true,"content":"fail"}]}}\n' "$idx" >>custom_spin.jsonl
done
"$bin" spin-check --session custom_spin.jsonl --json >spin_ct
check_sql "json_extract(readfile('spin_ct'),'$.alerts[0].tool')='custom_tool' AND instr(CAST(readfile('spin_ct') AS TEXT),'private_secret_token')=0"
# 4. Private HOME path redacted in stderr on invalid CLI/instance input.
code=0; "$bin" doctor --instances "$HOME/missing.json" --json >out 2>err_home || code=$?
[ "$code" -ne 0 ] || exit 1
case "$(cat err_home)" in *"$HOME"*) cat err_home >&2; exit 1 ;; *"[HOME]/missing.json"*) ;; *) cat err_home >&2; exit 1 ;; esac
code=0; "$bin" doctor --instance "bad:$HOME" >out 2>err_home2 || code=$?
[ "$code" -ne 0 ] || exit 1
case "$(cat err_home2)" in *"$HOME"*) cat err_home2 >&2; exit 1 ;; *"bad:[HOME]"*) ;; *) cat err_home2 >&2; exit 1 ;; esac
checks=$((checks + 2))
# 5. Malformed & empty JSON task inputs rejected with exit 2.
for badtask in '[{"task":""}]' '["one",42]' '["unfinished",'; do
    code=0; printf '%s' "$badtask" | "$bin" plan --stdin --json >out 2>err || code=$?
    [ "$code" = 2 ] || exit 1
    checks=$((checks + 1))
done
# 6. MCP preserves id & returns -32602 on invalid broute_plan params.
printf '%s\n' '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["a"],"max_per_pool":-1}}}' | "$bin" mcp >mcp_bad1
check_sql "json_extract(readfile('mcp_bad1'),'$.id')=9 AND json_extract(readfile('mcp_bad1'),'$.error.code')=-32602"
printf '%s\n' '{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["a",42]}}}' | "$bin" mcp >mcp_bad2
check_sql "json_extract(readfile('mcp_bad2'),'$.id')=13 AND json_extract(readfile('mcp_bad2'),'$.error.code')=-32602"
# 7. --qa-for preserved and follow-up commands shell-quoted & runnable.
"$bin" pick --role reviewer --qa-for gpt-6.3-astra --explain --json >exp_qa
check_sql "instr(CAST(readfile('exp_qa') AS TEXT),'--cross-audit-of gpt-6.3-astra')>0"
"$bin" pick --role "code reviewer" --lang "visual basic" --explain --json >exp_sp
fu_cmd=$(sqlite3 -init /dev/null :memory: "SELECT value FROM json_each(readfile('exp_sp'),'$.follow_ups') WHERE value LIKE 'broute pick %' LIMIT 1;")
PATH="$(dirname "$bin"):$PATH" /bin/sh -c "$fu_cmd" >fu_out
check_sql "json_extract(readfile('fu_out'),'$.role')='code reviewer' AND json_extract(readfile('fu_out'),'$.language')='visual basic'"
# 8a. Fresh (0m old) merged per_model pool with 90% Opus + unknown Sonnet emits WARN + broute quota --live purely for unknown model (NOT stale).
now_ns=$(($(date +%s) * 1000000000))
printf '{"version":"1.7.0","window_hours":5,"weekly_days":7,"generated_at":"%s","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1.0,"entries":[{"model":"claude-opus-5-6","instance_id":"pm-1","provider":"claude","headroom_pct":90,"quota_source":"snapshot","reading_ns":%s},{"model":"claude-sonnet-5-6","instance_id":"pm-1","provider":"claude","headroom_pct":100,"quota_source":"unknown","reading_ns":%s}]}\n' "$now" "$now_ns" "$now_ns" >pm_q.json
"$bin" quota --merge-quota pm_q.json --compact >pm_out
case "$(cat pm_out)" in *"WARN:"*"1 unknown model row(s)"*"broute quota --live"*) ;; *) cat pm_out >&2; exit 1 ;; esac
case "$(cat pm_out)" in *"stale"*) cat pm_out >&2; exit 1 ;; esac
"$bin" quota --merge-quota pm_q.json --json >pm_json
check_sql "json_extract(readfile('pm_json'),'$.snapshot_stale')=0 AND json_extract(readfile('pm_json'),'$.accounts[0].status')='per_model' AND (SELECT COUNT(*) FROM json_each(readfile('pm_json'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='claude-sonnet-5-6' AND json_extract(value,'$.status')='unknown' AND json_extract(value,'$.headroom_pct') IS NULL)=1"
checks=$((checks + 1))
# 8c. matrix --top 1 returns highest-quality row (worker above reviewer).
printf '{"rows":[{"role":"reviewer","language":"python","model":"gpt-6.3-astra","sample_n":20,"mass":20.0,"done":6.0,"gate":6.0,"clean":6.0,"steady":6.0,"speed":6.0,"runs":20,"completed":11},{"role":"worker","language":"python","model":"claude-opus-5-6","sample_n":20,"mass":20.0,"done":19.0,"gate":19.0,"clean":19.0,"steady":19.0,"speed":19.0,"runs":20,"completed":18}]}\n' >top_mat.json
"$bin" matrix --matrix top_mat.json --top 1 --json >top1_out
check_sql "json_array_length(readfile('top1_out'))=1 AND json_extract(readfile('top1_out'),'\$[0].role')='worker'"

# Stress-polish 9.5+/10 checks (Fixes 1-4):
# P1. Read-only / write-protected (0555 dir + 0444 files) SQLite WAL DB passes doctor & sync-telemetry with 0 mutations.
mkdir -p ro_wal_src ro_wal_dir
sqlite3 -init /dev/null ro_wal_src/statev2.sqlite >/dev/null <<'SQL'
PRAGMA journal_mode=WAL;
PRAGMA wal_autocheckpoint=0;
CREATE TABLE projection_projects(project_id,workspace_root);
CREATE TABLE orchestration_v2_projection_threads(thread_id,project_id);
CREATE TABLE orchestration_v2_projection_runs(thread_id,status,requested_at,completed_at,payload_json);
CREATE TABLE orchestration_v2_projection_subagents(child_thread_id,origin);
INSERT INTO orchestration_v2_projection_runs VALUES
('t1','completed','2026-12-30T10:00:00Z','2026-12-30T10:01:00Z','{"model":"gpt-6.3-astra","effort":"high"}'),
('t1','completed','2026-12-30T10:02:00Z','2026-12-30T10:03:00Z','{"model":"claude-opus-5-6","effort":"high"}');
SQL
# Keep an open read/write WAL connection long enough to copy live WAL+SHM sidecars if needed.
cp ro_wal_src/statev2.sqlite ro_wal_dir/statev2.sqlite
if [ -f ro_wal_src/statev2.sqlite-wal ]; then cp ro_wal_src/statev2.sqlite-wal ro_wal_dir/statev2.sqlite-wal; fi
if [ -f ro_wal_src/statev2.sqlite-shm ]; then cp ro_wal_src/statev2.sqlite-shm ro_wal_dir/statev2.sqlite-shm; fi
# Also verify with an explicit non-empty WAL + SHM sidecar held open by a background sqlite3 process.
sqlite3 -init /dev/null ro_wal_src/live.sqlite "PRAGMA journal_mode=WAL; CREATE TABLE projection_projects(project_id,workspace_root); CREATE TABLE orchestration_v2_projection_threads(thread_id,project_id); CREATE TABLE orchestration_v2_projection_runs(thread_id,status,requested_at,completed_at,payload_json); CREATE TABLE orchestration_v2_projection_subagents(child_thread_id,origin);" >/dev/null
(
    printf "PRAGMA wal_autocheckpoint=0;\nINSERT INTO orchestration_v2_projection_runs VALUES ('t1','completed','2026-12-30T10:00:00Z','2026-12-30T10:01:00Z','{\"model\":\"gpt-6.3-astra\"}');\nINSERT INTO orchestration_v2_projection_runs VALUES ('t1','completed','2026-12-30T10:02:00Z','2026-12-30T10:03:00Z','{\"model\":\"claude-opus-5-6\"}');\nSELECT 'ready';\n"
    sleep 2
) | sqlite3 -init /dev/null ro_wal_src/live.sqlite >ro_wal_ready &
w_pid=$!
tries=0
while [ ! -s ro_wal_ready ] && [ "$tries" -lt 50 ]; do
    sleep 0.05
    tries=$((tries + 1))
done
cp ro_wal_src/live.sqlite ro_wal_dir/live.sqlite
cp ro_wal_src/live.sqlite-wal ro_wal_dir/live.sqlite-wal
if [ -f ro_wal_src/live.sqlite-shm ]; then cp ro_wal_src/live.sqlite-shm ro_wal_dir/live.sqlite-shm; fi
kill "$w_pid" 2>/dev/null || true
wait "$w_pid" 2>/dev/null || true
cp ro_wal_dir/live.sqlite ro_live_before.db
cp ro_wal_dir/live.sqlite-wal ro_live_before.wal
chmod 0444 ro_wal_dir/live.sqlite ro_wal_dir/live.sqlite-wal
if [ -f ro_wal_dir/live.sqlite-shm ]; then chmod 0444 ro_wal_dir/live.sqlite-shm; fi
chmod 0555 ro_wal_dir
"$bin" doctor --t3-db ro_wal_dir/live.sqlite --json >doc_ro
check_sql "(SELECT json_extract(value,'$.status') FROM json_each(readfile('doc_ro'),'$.checks') WHERE json_extract(value,'$.name')='t3_db')='ok' AND instr((SELECT json_extract(value,'$.summary') FROM json_each(readfile('doc_ro'),'$.checks') WHERE json_extract(value,'$.name')='t3_db'),'2 run rows')>0"
cmp -s ro_live_before.db ro_wal_dir/live.sqlite || exit 1
cmp -s ro_live_before.wal ro_wal_dir/live.sqlite-wal || exit 1
checks=$((checks + 1))
chmod 0755 ro_wal_dir
chmod 0644 ro_wal_dir/live.sqlite ro_wal_dir/live.sqlite-wal
if [ -f ro_wal_dir/live.sqlite-shm ]; then chmod 0644 ro_wal_dir/live.sqlite-shm; fi

# P2. pick --explain preserves --task "..." and re-running suggested follow-up reproduces EXACT same bucket & winner.
"$bin" pick --task "debug complex multi-file Python race condition" --explain --json >exp_task
check_sql "json_extract(readfile('exp_task'),'$.bucket')='multi_file_impl' AND json_extract(readfile('exp_task'),'$.model')='claude-opus-5-6'"
fu_task_cmd=$(sqlite3 -init /dev/null :memory: "SELECT value FROM json_each(readfile('exp_task'),'$.follow_ups') WHERE value LIKE 'broute pick %' LIMIT 1;")
case "$fu_task_cmd" in *"--task 'debug complex multi-file Python race condition'"*) ;; *) printf 'Missing --task in follow-up: %s\n' "$fu_task_cmd" >&2; exit 1 ;; esac
PATH="$(dirname "$bin"):$PATH" /bin/sh -c "$fu_task_cmd" >fu_task_out
check_sql "json_extract(readfile('fu_task_out'),'$.bucket')=json_extract(readfile('exp_task'),'$.bucket') AND json_extract(readfile('fu_task_out'),'$.model')=json_extract(readfile('exp_task'),'$.model')"

# P3. Default broute plan (without --live-quota) inherits cached burn-rate/risk matching broute quota & avoids red pool.
mkdir -p burn_hot burn_cool
printf '{"timestamp":"%s","type":"token_usage_record","payload":{"model":"gpt-6.3-astra","usage":{"input_tokens":14000000,"cached_input_tokens":0,"output_tokens":1000000}}}\n' "$now" >burn_hot/rollout.jsonl
printf '{"schema":1,"collected_at":"%s","accounts":[{"id":"burn-hot","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":70}]},{"id":"burn-cool","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":20}]}]}\n' "$now" >burn_usage.json
"$bin" quota --instance "burn-hot:codex:$root/burn_hot" --instance "burn-cool:codex:$root/burn_cool" --usage-snapshot burn_usage.json --json >q_burn
check_sql "(SELECT json_extract(value,'$.risk') FROM json_each(readfile('q_burn'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='burn-hot')='red'"
"$bin" plan --tasks "fix a.py" --instance "burn-hot:codex:$root/burn_hot" --usage-snapshot burn_usage.json --json >p_burn_hot
check_sql "json_extract(readfile('p_burn_hot'),'$.pools[0].risk')='red' AND json_extract(readfile('p_burn_hot'),'$.pools[0].burn_tokens_per_min')>100000 AND json_extract(readfile('p_burn_hot'),'$.pools[0].eta_minutes')<=30"
"$bin" plan --tasks "fix a.py|fix b.py|fix c.py" --instance "burn-hot:codex:$root/burn_hot" --instance "burn-cool:codex:$root/burn_cool" --usage-snapshot burn_usage.json --json >p_burn_both
check_sql "(SELECT COUNT(*) FROM json_each(readfile('p_burn_both'),'$.assignments') WHERE json_extract(value,'$.builder.shared_pool')='burn-cool')=3"

# P4. Unknown model in --cross-audit-of / --qa-for warns loudly in JSON warnings[] AND on stderr.
"$bin" pick --task "review auth" --cross-audit-of unknown-typo-model --json >ca_warn_out 2>ca_warn_err
check_sql "json_array_length(readfile('ca_warn_out'),'$.warnings')=1 AND instr(json_extract(readfile('ca_warn_out'),'$.warnings[0]'),'unknown-typo-model')>0"
case "$(cat ca_warn_err)" in *"WARN: unknown --cross-audit-of model 'unknown-typo-model'"*) ;; *) cat ca_warn_err >&2; exit 1 ;; esac
checks=$((checks + 1))
"$bin" pick --task "review auth" --cross-audit-of claude-opus-5-6 --json >ca_ok_out 2>ca_ok_err
check_sql "json_extract(readfile('ca_ok_out'),'$.warnings') IS NULL"
[ ! -s ca_ok_err ] || { cat ca_ok_err >&2; exit 1; }
checks=$((checks + 1))

# Stress Test #2 Final 2 Fixes:
# S2-1. pick --explain preserves ALL active routing flags (--exclude-model, --allow-model, --files, --effort, etc.)
# and executing the emitted follow-up reproduces the EXACT same winner, bucket, effort, and candidate set.
assert_explain_replay() {
    "$bin" pick "$@" --explain --json >s2_exp
    fu_s2=$(sqlite3 -init /dev/null :memory: "SELECT value FROM json_each(readfile('s2_exp'),'$.follow_ups') WHERE value LIKE 'broute pick %' LIMIT 1;")
    [ -n "$fu_s2" ] || { printf 'Missing pick follow-up for args: %s\n' "$*" >&2; exit 1; }
    PATH="$(dirname "$bin"):$PATH" /bin/sh -c "$fu_s2" >s2_replay
    check_sql "json_extract(readfile('s2_replay'),'$.model')=json_extract(readfile('s2_exp'),'$.model') AND json_extract(readfile('s2_replay'),'$.bucket')=json_extract(readfile('s2_exp'),'$.bucket') AND json_extract(readfile('s2_replay'),'$.recommended_effort')=json_extract(readfile('s2_exp'),'$.recommended_effort')"
}
# Exact Astra repro: exclude Astra -> Opus wins, replay MUST keep Opus!
assert_explain_replay --task 'fix parser' --exclude-model gpt-6.3-astra
check_sql "json_extract(readfile('s2_exp'),'$.model')='claude-opus-5-6' AND json_extract(readfile('s2_replay'),'$.model')='claude-opus-5-6'"
assert_explain_replay --task 'fix parser' --exclude-model gpt-6.3-astra --exclude-model 'claude-*'
assert_explain_replay --task 'fix parser' --allow-model claude-fable-4 --pin-model claude-fable-4 --no-supersede
assert_explain_replay --task 'update component' --files App.tsx --effort low
check_sql "json_extract(readfile('s2_replay'),'$.bucket')='multi_file_impl' AND json_extract(readfile('s2_replay'),'$.recommended_effort')='low'"
assert_explain_replay --task 'fix parser' --files 'src/a.py,src/b.ts' --effort medium --exclude-model gpt-6.3-astra
assert_explain_replay --role reviewer --qa-for claude-opus-5-6 --exclude-model gpt-6.3-astra --effort xhigh
printf '%s\n' '{"rules":[{"bucket":"tight_fix","qualified_models":["claude-sonnet-5-6","gpt-6.3-astra"]}]}' >s2_pol.json
assert_explain_replay --task 'fix parser' --policy "$root/s2_pol.json" --exclude-model gpt-6.3-astra

# S2-2. doctor --t3-db rejects unrelated SQLite DBs missing `orchestration_v2_projection_runs` with [FAIL] & exit 1,
# while accepting valid empty T3 DBs (0 rows) with [OK] and zero disk writes.
sqlite3 -init /dev/null irrelevant.db 'CREATE TABLE unrelated(k TEXT);'
cp irrelevant.db irrelevant_before.db
code=0; "$bin" doctor --t3-db irrelevant.db --json >doc_irrel_json || code=$?
[ "$code" -ne 0 ] || { printf 'Expected non-zero exit for unrelated SQLite DB\n' >&2; exit 1; }
check_sql "json_extract(readfile('doc_irrel_json'),'$.status')='error' AND (SELECT json_extract(value,'$.status') FROM json_each(readfile('doc_irrel_json'),'$.checks') WHERE json_extract(value,'$.name')='t3_db')='error' AND instr((SELECT json_extract(value,'$.summary') FROM json_each(readfile('doc_irrel_json'),'$.checks') WHERE json_extract(value,'$.name')='t3_db'),'orchestration_v2_projection_runs')>0"
code=0; "$bin" doctor --t3-db irrelevant.db >doc_irrel_txt || code=$?
[ "$code" -ne 0 ] || exit 1
case "$(cat doc_irrel_txt)" in *"[FAIL]"*"t3_db"*"orchestration_v2_projection_runs"*) ;; *) cat doc_irrel_txt >&2; exit 1 ;; esac
cmp -s irrelevant_before.db irrelevant.db || exit 1
[ ! -f irrelevant.db-wal ] && [ ! -f irrelevant.db-shm ] || exit 1
checks=$((checks + 2))
sqlite3 -init /dev/null valid_empty_t3.db 'CREATE TABLE projection_projects(project_id,workspace_root); CREATE TABLE orchestration_v2_projection_threads(thread_id,project_id); CREATE TABLE orchestration_v2_projection_runs(thread_id,status,requested_at,completed_at,payload_json); CREATE TABLE orchestration_v2_projection_subagents(child_thread_id,origin);'
cp valid_empty_t3.db valid_empty_t3_before.db
"$bin" doctor --t3-db valid_empty_t3.db --json >doc_empty_t3
check_sql "(SELECT json_extract(value,'$.status') FROM json_each(readfile('doc_empty_t3'),'$.checks') WHERE json_extract(value,'$.name')='t3_db')='ok' AND instr((SELECT json_extract(value,'$.summary') FROM json_each(readfile('doc_empty_t3'),'$.checks') WHERE json_extract(value,'$.name')='t3_db'),'0 run rows')>0"
"$bin" sync-telemetry --t3-db valid_empty_t3.db --json >sync_empty_t3
check_sql "json_extract(readfile('sync_empty_t3'),'$.t3_runs')=0"
cmp -s valid_empty_t3_before.db valid_empty_t3.db || exit 1
checks=$((checks + 2))

# Stress Test #3 Final 2 Fixes:
# S3-1. Conflicting --qa-for / --cross-audit-of aliases fail closed (CLI exit 2 + valid JSON error when --json; MCP -32602),
# while identical normalized values are accepted cleanly.
code=0; "$bin" pick --task review --qa-for gpt-6.3-astra --cross-audit-of claude-opus-5-6 --json >s3_conf_json 2>s3_conf_err || code=$?
[ "$code" = 2 ] || { printf 'Expected exit 2 for conflicting --qa-for / --cross-audit-of, got %s\n' "$code" >&2; exit 1; }
check_sql "json_extract(readfile('s3_conf_json'),'$.code')=2 AND instr(json_extract(readfile('s3_conf_json'),'$.error'),'conflicting --qa-for / --cross-audit-of')>0"
case "$(cat s3_conf_err)" in *"conflicting --qa-for / --cross-audit-of"*) ;; *) cat s3_conf_err >&2; exit 1 ;; esac
code=0; "$bin" pick --task review --cross-audit-of claude-opus-5-6 --qa-for gpt-6.3-astra >s3_conf_txt 2>s3_conf_txt_err || code=$?
[ "$code" = 2 ] || exit 1
[ ! -s s3_conf_txt ] || exit 1
case "$(cat s3_conf_txt_err)" in *"conflicting --qa-for / --cross-audit-of"*) ;; *) cat s3_conf_txt_err >&2; exit 1 ;; esac
code=0; "$bin" pick --task review --qa-for gpt-6.3-astra --qa-for claude-opus-5-6 --json >s3_rep_json 2>s3_rep_err || code=$?
[ "$code" = 2 ] || exit 1
check_sql "json_extract(readfile('s3_rep_json'),'$.code')=2 AND instr(json_extract(readfile('s3_rep_json'),'$.error'),'conflicting --qa-for / --cross-audit-of')>0"
"$bin" pick --task review --qa-for '  GPT-6.3-Astra ' --cross-audit-of gpt-6.3-astra --json >s3_same_json
check_sql "json_extract(readfile('s3_same_json'),'$.model')!='' AND json_extract(readfile('s3_same_json'),'$.model') NOT LIKE 'gpt-%'"
printf '%s\n%s\n' \
    '{"jsonrpc":"2.0","id":409,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"review","qa_for":"gpt-6.3-astra","cross_audit_of":"claude-opus-5-6"}}}' \
    '{"jsonrpc":"2.0","id":410,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"review","qa_for":" GPT-6.3-Astra ","cross_audit_of":"gpt-6.3-astra"}}}' \
    | "$bin" mcp >s3_mcp_out
sed -n '1p' s3_mcp_out >s3_mcp_1
sed -n '2p' s3_mcp_out >s3_mcp_2
check_sql "json_extract(readfile('s3_mcp_1'),'$.id')=409 AND json_extract(readfile('s3_mcp_1'),'$.error.code')=-32602 AND instr(json_extract(readfile('s3_mcp_1'),'$.error.message'),'conflicting')>0"
check_sql "json_extract(readfile('s3_mcp_2'),'$.id')=410 AND json_extract(json_extract(readfile('s3_mcp_2'),'$.result.content[0].text'),'$.model') NOT LIKE 'gpt-%'"
checks=$((checks + 2))

# S3-2. partial.db with missing projection columns fails BOTH doctor --t3-db (exit 1 naming columns) AND sync-telemetry (exit 1), zero writes.
sqlite3 -init /dev/null partial.db 'CREATE TABLE orchestration_v2_projection_runs(dummy INT);'
cp partial.db partial_before.db
code=0; "$bin" doctor --t3-db partial.db --json >doc_partial_json || code=$?
[ "$code" = 1 ] || { printf 'Expected exit 1 for partial.db doctor --json, got %s\n' "$code" >&2; exit 1; }
check_sql "json_extract(readfile('doc_partial_json'),'$.status')='error' AND (SELECT json_extract(value,'$.status') FROM json_each(readfile('doc_partial_json'),'$.checks') WHERE json_extract(value,'$.name')='t3_db')='error' AND instr((SELECT json_extract(value,'$.summary') FROM json_each(readfile('doc_partial_json'),'$.checks') WHERE json_extract(value,'$.name')='t3_db'),'orchestration_v2_projection_runs.thread_id')>0 AND instr((SELECT json_extract(value,'$.summary') FROM json_each(readfile('doc_partial_json'),'$.checks') WHERE json_extract(value,'$.name')='t3_db'),'orchestration_v2_projection_runs.payload_json')>0"
code=0; "$bin" doctor --t3-db partial.db >doc_partial_txt || code=$?
[ "$code" = 1 ] || exit 1
case "$(cat doc_partial_txt)" in *"[FAIL]"*"t3_db"*"orchestration_v2_projection_runs.thread_id"*) ;; *) cat doc_partial_txt >&2; exit 1 ;; esac
code=0; "$bin" sync-telemetry --t3-db partial.db --json >sync_partial_out 2>sync_partial_err || code=$?
[ "$code" = 1 ] || { printf 'Expected exit 1 for partial.db sync-telemetry, got %s\n' "$code" >&2; exit 1; }
cmp -s partial_before.db partial.db || exit 1
[ ! -f partial.db-wal ] && [ ! -f partial.db-shm ] || exit 1
checks=$((checks + 2))

# QA-1. Shared-pool mixed headroom (10%+95%, 0%+95%, unknown/missing+10%, --with-qa, healthy control)
# uses identical effective pool headroom for selection, pool summary, assignment risk, warnings, and text/JSON parity.
cat >qa_mixed.json <<'EOF'
{"entries":[
{"instance_id":"healthy","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70},
{"instance_id":"low","provider":"codex","model":"gpt-6.1-sol","quota_source":"snapshot","headroom_pct":10},
{"instance_id":"low","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95}
]}
EOF
"$bin" plan --tasks 'fix a.py|fix b.py' --quota-json qa_mixed.json --max-per-pool 1 --json >qa_mixed_json
check_sql "json_extract(readfile('qa_mixed_json'),'$.assignments[0].builder.shared_pool')='healthy' AND json_extract(readfile('qa_mixed_json'),'$.assignments[0].builder.risk')='green' AND json_extract(readfile('qa_mixed_json'),'$.assignments[0].builder.headroom_pct')=70"
check_sql "json_extract(readfile('qa_mixed_json'),'$.assignments[1].builder.shared_pool')='low' AND json_extract(readfile('qa_mixed_json'),'$.assignments[1].builder.risk')='red' AND json_extract(readfile('qa_mixed_json'),'$.assignments[1].builder.headroom_pct')=10"
check_sql "(SELECT json_extract(value,'$.risk') FROM json_each(readfile('qa_mixed_json'),'$.pools') WHERE json_extract(value,'$.shared_pool')='low')='red' AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa_mixed_json'),'$.pools') WHERE json_extract(value,'$.shared_pool')='low')=10 AND (SELECT json_extract(value,'$.projected_headroom_pct') FROM json_each(readfile('qa_mixed_json'),'$.pools') WHERE json_extract(value,'$.shared_pool')='low')=0"
check_sql "json_array_length(readfile('qa_mixed_json'),'$.warnings')=1 AND instr(json_extract(readfile('qa_mixed_json'),'$.warnings[0]'),'red-risk pool ''low''')>0"
"$bin" plan --tasks 'fix a.py|fix b.py' --quota-json qa_mixed.json --max-per-pool 1 >qa_mixed_txt
case "$(cat qa_mixed_txt)" in *"red (10.0%)"*"headroom=10.0% -> ~0.0%"*"risk=red"*"WARNINGS:"*"WARN: task #2 builder assigned to red-risk pool 'low'"*) ;; *) cat qa_mixed_txt >&2; exit 1 ;; esac
"$bin" plan --tasks 'fix a.py|fix b.py' --quota-json qa_mixed.json --max-per-pool 1 --compact >qa_mixed_compact
case "$(cat qa_mixed_compact)" in *"WARNINGS:"*"WARN: task #2 builder assigned to red-risk pool 'low'"*) ;; *) cat qa_mixed_compact >&2; exit 1 ;; esac
checks=$((checks + 2))

# QA-1b. Per-model 0% non-cooldown (cooldown_active:false) keeps healthy sibling at 95% green, while cooldown_active:true blocks the whole pool.
cat >qa_zero.json <<'EOF'
{"entries":[
{"instance_id":"healthy","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70},
{"instance_id":"low","provider":"codex","model":"gpt-6.1-sol","quota_source":"snapshot","headroom_pct":0},
{"instance_id":"low","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95}
]}
EOF
"$bin" plan --tasks 'fix a.py|fix b.py' --quota-json qa_zero.json --max-per-pool 1 --json >qa_zero_json
check_sql "json_extract(readfile('qa_zero_json'),'$.assignments[0].builder.shared_pool')='low' AND json_extract(readfile('qa_zero_json'),'$.assignments[0].builder.model')='gpt-6.3-astra' AND json_extract(readfile('qa_zero_json'),'$.assignments[0].builder.risk')='green' AND json_extract(readfile('qa_zero_json'),'$.assignments[0].builder.headroom_pct')=95 AND json_array_length(readfile('qa_zero_json'),'$.warnings')=0"
cat >qa_zero_cd.json <<'EOF'
{"entries":[
{"instance_id":"healthy","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70},
{"instance_id":"low","provider":"codex","model":"gpt-6.1-sol","quota_source":"snapshot","headroom_pct":0,"cooldown_active":true},
{"instance_id":"low","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95}
]}
EOF
"$bin" plan --tasks 'fix a.py|fix b.py' --quota-json qa_zero_cd.json --max-per-pool 1 --json >qa_zero_cd_json
check_sql "json_extract(readfile('qa_zero_cd_json'),'$.assignments[0].builder.shared_pool')='healthy' AND json_extract(readfile('qa_zero_cd_json'),'$.assignments[1].builder.model')='' AND json_extract(readfile('qa_zero_cd_json'),'$.assignments[1].builder.status')='capacity_exceeded'"

# QA-1c. Unknown/missing headroom + 10% sibling still triggers red-risk overflow (10%).
cat >qa_unk.json <<'EOF'
{"entries":[
{"instance_id":"healthy","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70},
{"instance_id":"low","provider":"codex","model":"gpt-6.1-sol","quota_source":"snapshot","headroom_pct":10},
{"instance_id":"low","provider":"codex","model":"gpt-6.3-astra","quota_source":"unknown"}
]}
EOF
"$bin" plan --tasks 'fix a.py|fix b.py' --quota-json qa_unk.json --max-per-pool 1 --json >qa_unk_json
check_sql "json_extract(readfile('qa_unk_json'),'$.assignments[1].builder.shared_pool')='low' AND json_extract(readfile('qa_unk_json'),'$.assignments[1].builder.risk')='red' AND json_extract(readfile('qa_unk_json'),'$.assignments[1].builder.headroom_pct')=10 AND json_array_length(readfile('qa_unk_json'),'$.warnings')=1"

# QA-1d. Cross-model QA (--with-qa) overflow into mixed-headroom pool reports red risk + 10% in JSON and text.
"$bin" plan --tasks 'fix a.py' --with-qa --quota-json qa_mixed.json --max-per-pool 1 --json >qa_withqa_json
check_sql "json_extract(readfile('qa_withqa_json'),'$.assignments[0].qa.shared_pool')='low' AND json_extract(readfile('qa_withqa_json'),'$.assignments[0].qa.risk')='red' AND json_extract(readfile('qa_withqa_json'),'$.assignments[0].qa.headroom_pct')=10 AND json_array_length(readfile('qa_withqa_json'),'$.warnings')=1 AND instr(json_extract(readfile('qa_withqa_json'),'$.warnings[0]'),'QA assigned to red-risk pool ''low''')>0"
"$bin" plan --tasks 'fix a.py' --with-qa --quota-json qa_mixed.json --max-per-pool 1 >qa_withqa_txt
case "$(cat qa_withqa_txt)" in *"green (70.0%) | qa:red (10.0%)"*"WARN: task #1 QA assigned to red-risk pool 'low'"*) ;; *) cat qa_withqa_txt >&2; exit 1 ;; esac
checks=$((checks + 1))

# QA-1e. Healthy control (60% + 95% shared pool) reports green risk, 60% pool headroom, and zero warnings.
cat >qa_healthy.json <<'EOF'
{"entries":[
{"instance_id":"healthy-a","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70},
{"instance_id":"healthy-b","provider":"codex","model":"gpt-6.1-sol","quota_source":"snapshot","headroom_pct":60},
{"instance_id":"healthy-b","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95}
]}
EOF
"$bin" plan --tasks 'fix a.py|fix b.py' --quota-json qa_healthy.json --max-per-pool 1 --json >qa_healthy_json
check_sql "json_array_length(readfile('qa_healthy_json'),'$.warnings')=0 AND (SELECT json_extract(value,'$.risk') FROM json_each(readfile('qa_healthy_json'),'$.pools') WHERE json_extract(value,'$.shared_pool')='healthy-b')='green' AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa_healthy_json'),'$.pools') WHERE json_extract(value,'$.shared_pool')='healthy-b')=60"
"$bin" plan --tasks 'fix a.py|fix b.py' --quota-json qa_healthy.json --max-per-pool 1 >qa_healthy_txt
case "$(cat qa_healthy_txt)" in *"WARNINGS:"*) cat qa_healthy_txt >&2; exit 1 ;; *"green (60.0%)"*) ;; *) cat qa_healthy_txt >&2; exit 1 ;; esac
checks=$((checks + 1))

# QA-2a. Synthesizing instances from --quota-json preserves account_pool (Astra Re-Check #1 share.json repro).
cat >qa_share.json <<'EOF'
{"entries":[
{"instance_id":"a","provider":"codex","model":"gpt-6.1-sol","account_pool":"p","quota_source":"snapshot","headroom_pct":10},
{"instance_id":"b","provider":"codex","model":"gpt-6.3-astra","account_pool":"p","quota_source":"snapshot","headroom_pct":95}
]}
EOF
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_share.json --json >qa_share_json
check_sql "json_array_length(readfile('qa_share_json'),'$.pools')=1 AND json_extract(readfile('qa_share_json'),'$.pools[0].shared_pool')='p' AND json_extract(readfile('qa_share_json'),'$.pools[0].risk')='red' AND json_extract(readfile('qa_share_json'),'$.pools[0].headroom_pct')=10 AND json_extract(readfile('qa_share_json'),'$.pools[0].projected_headroom_pct')=0"
check_sql "json_extract(readfile('qa_share_json'),'$.assignments[0].builder.shared_pool')='p' AND json_extract(readfile('qa_share_json'),'$.assignments[0].builder.risk')='red' AND json_extract(readfile('qa_share_json'),'$.assignments[0].builder.headroom_pct')=10 AND json_extract(readfile('qa_share_json'),'$.assignments[1].builder.status')='capacity_exceeded' AND json_array_length(readfile('qa_share_json'),'$.warnings')=2"
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_share.json >qa_share_txt
case "$(cat qa_share_txt)" in *"across 1 pool(s)"*"red (10.0%)"*"(capacity_exceeded)"*"WARN: task #1 builder assigned to red-risk pool 'p'"*"WARN: task #2 builder unassigned (capacity_exceeded)"*) ;; *) cat qa_share_txt >&2; exit 1 ;; esac
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_share.json --compact >qa_share_compact
case "$(cat qa_share_compact)" in *"@p "*"(capacity_exceeded)"*"WARN: task #1 builder assigned to red-risk pool 'p'"*"WARN: task #2 builder unassigned (capacity_exceeded)"*) ;; *) cat qa_share_compact >&2; exit 1 ;; esac
checks=$((checks + 2))

# QA-2b. Canonical pool-key namespace is isolated from raw instance_ids (Astra Re-Check #1 alias.json repro).
cat >qa_alias.json <<'EOF'
{"entries":[
{"instance_id":"bad","provider_instance_id":"good","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70},
{"instance_id":"other","provider_instance_id":"bad","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":10}
]}
EOF
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_alias.json --json >qa_alias_json
check_sql "json_extract(readfile('qa_alias_json'),'$.assignments[0].builder.shared_pool')='good' AND json_extract(readfile('qa_alias_json'),'$.assignments[0].builder.risk')='green' AND json_extract(readfile('qa_alias_json'),'$.assignments[0].builder.headroom_pct')=70"
check_sql "json_extract(readfile('qa_alias_json'),'$.assignments[1].builder.shared_pool')='bad' AND json_extract(readfile('qa_alias_json'),'$.assignments[1].builder.risk')='red' AND json_extract(readfile('qa_alias_json'),'$.assignments[1].builder.headroom_pct')=10 AND json_array_length(readfile('qa_alias_json'),'$.warnings')=1 AND instr(json_extract(readfile('qa_alias_json'),'$.warnings[0]'),'red-risk pool ''bad''')>0"
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_alias.json >qa_alias_txt
case "$(cat qa_alias_txt)" in *"task #1 builder assigned to red-risk pool"*) cat qa_alias_txt >&2; exit 1 ;; *"green (70.0%)"*"red (10.0%)"*"WARN: task #2 builder assigned to red-risk pool 'bad'"*) ;; *) cat qa_alias_txt >&2; exit 1 ;; esac
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_alias.json --compact >qa_alias_compact
case "$(cat qa_alias_compact)" in *"task #1 builder assigned to red-risk pool"*) cat qa_alias_compact >&2; exit 1 ;; *"@good "*"@bad "*"WARN: task #2 builder assigned to red-risk pool 'bad'"*) ;; *) cat qa_alias_compact >&2; exit 1 ;; esac
checks=$((checks + 2))

# QA-2c. Reverse collision control: account_pool="foo" vs instance_id="foo" with account_pool="bar" (zero cross-contamination).
cat >qa_rev_collision.json <<'EOF'
{"entries":[
{"instance_id":"foo","account_pool":"bar","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70},
{"instance_id":"other","account_pool":"foo","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":10}
]}
EOF
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_rev_collision.json --json >qa_rev_json
check_sql "json_extract(readfile('qa_rev_json'),'$.assignments[0].builder.shared_pool')='bar' AND json_extract(readfile('qa_rev_json'),'$.assignments[0].builder.risk')='green' AND json_extract(readfile('qa_rev_json'),'$.assignments[0].builder.headroom_pct')=70"
check_sql "json_extract(readfile('qa_rev_json'),'$.assignments[1].builder.shared_pool')='foo' AND json_extract(readfile('qa_rev_json'),'$.assignments[1].builder.risk')='red' AND json_extract(readfile('qa_rev_json'),'$.assignments[1].builder.headroom_pct')=10 AND json_array_length(readfile('qa_rev_json'),'$.warnings')=1 AND instr(json_extract(readfile('qa_rev_json'),'$.warnings[0]'),'red-risk pool ''foo''')>0"
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_rev_collision.json >qa_rev_txt
case "$(cat qa_rev_txt)" in *"task #1 builder assigned to red-risk pool"*) cat qa_rev_txt >&2; exit 1 ;; *"green (70.0%)"*"red (10.0%)"*"WARN: task #2 builder assigned to red-risk pool 'foo'"*) ;; *) cat qa_rev_txt >&2; exit 1 ;; esac
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_rev_collision.json --compact >qa_rev_compact
case "$(cat qa_rev_compact)" in *"task #1 builder assigned to red-risk pool"*) cat qa_rev_compact >&2; exit 1 ;; *"@bar "*"@foo "*"WARN: task #2 builder assigned to red-risk pool 'foo'"*) ;; *) cat qa_rev_compact >&2; exit 1 ;; esac
checks=$((checks + 2))

# QA-3a. Astra Re-Check #2 Repro A (partial metadata on synthesized instances + burn/429 isolation).
cat >qa_partial.json <<'EOF'
{"entries":[
{"instance_id":"a","model":"gpt-6.1-sol","quota_source":"snapshot","headroom_pct":10,"burn_tokens_per_min":250000,"recent_429":3},
{"instance_id":"a","model":"gpt-6.3-astra","account_pool":"p","quota_source":"snapshot","headroom_pct":95},
{"instance_id":"b","model":"gpt-6.3-astra","account_pool":"a","quota_source":"snapshot","headroom_pct":70}
]}
EOF
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_partial.json --json >qa_partial_json
check_sql "json_array_length(readfile('qa_partial_json'),'$.pools')=2 AND json_extract(readfile('qa_partial_json'),'$.assignments[0].builder.shared_pool')='a' AND json_extract(readfile('qa_partial_json'),'$.assignments[0].builder.risk')='green' AND json_extract(readfile('qa_partial_json'),'$.assignments[0].builder.headroom_pct')=70"
check_sql "json_extract(readfile('qa_partial_json'),'$.assignments[1].builder.shared_pool')='p' AND json_extract(readfile('qa_partial_json'),'$.assignments[1].builder.risk')='red' AND json_extract(readfile('qa_partial_json'),'$.assignments[1].builder.headroom_pct')=10 AND json_array_length(readfile('qa_partial_json'),'$.warnings')=1 AND instr(json_extract(readfile('qa_partial_json'),'$.warnings[0]'),'task #2 builder assigned to red-risk pool ''p''')>0"
check_sql "(SELECT json_extract(value,'$.burn_tokens_per_min') FROM json_each(readfile('qa_partial_json'),'$.pools') WHERE json_extract(value,'$.shared_pool')='a')=0 AND (SELECT json_extract(value,'$.burn_tokens_per_min') FROM json_each(readfile('qa_partial_json'),'$.pools') WHERE json_extract(value,'$.shared_pool')='p')>=250000"
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_partial.json >qa_partial_txt
case "$(cat qa_partial_txt)" in *"task #1 builder assigned to red-risk pool"*) cat qa_partial_txt >&2; exit 1 ;; *"green (70.0%)"*"red (10.0%)"*"WARN: task #2 builder assigned to red-risk pool 'p'"*) ;; *) cat qa_partial_txt >&2; exit 1 ;; esac
"$bin" plan --tasks 'fix a.py|fix b.py' --max-per-pool 1 --quota-json qa_partial.json --compact >qa_partial_compact
case "$(cat qa_partial_compact)" in *"task #1 builder assigned to red-risk pool"*) cat qa_partial_compact >&2; exit 1 ;; *"@a "*"@p "*"WARN: task #2 builder assigned to red-risk pool 'p'"*) ;; *) cat qa_partial_compact >&2; exit 1 ;; esac
cat >qa_partial_report.json <<'EOF'
{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-01-01T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1.0,"entries":[
{"instance_id":"a","model":"gpt-6.1-sol","quota_source":"snapshot","headroom_pct":10,"burn_tokens_per_min":250000,"recent_429":3},
{"instance_id":"a","model":"gpt-6.3-astra","account_pool":"p","quota_source":"snapshot","headroom_pct":95},
{"instance_id":"b","model":"gpt-6.3-astra","account_pool":"a","quota_source":"snapshot","headroom_pct":70}
]}
EOF
"$bin" quota --no-supersede --merge-quota qa_partial_report.json --json >qa_partial_quota_json
check_sql "json_array_length(readfile('qa_partial_quota_json'),'$.accounts')=2 AND (SELECT json_extract(value,'$.risk') FROM json_each(readfile('qa_partial_quota_json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='a')='green' AND (SELECT json_extract(value,'$.burn_tokens_per_min') FROM json_each(readfile('qa_partial_quota_json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='a')=0 AND (SELECT json_extract(value,'$.risk') FROM json_each(readfile('qa_partial_quota_json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='p')='red'"
checks=$((checks + 2))

# QA-3b. Astra Re-Check #2 Repro B (explicit --instances mapping + raw --quota-json).
cat >qa_instances.json <<'EOF'
{"instances":[{"id":"a","provider":"codex","dir":"a","account_pool":"p"},{"id":"b","provider":"codex","dir":"b","account_pool":"a"}]}
EOF
cat >qa_raw.json <<'EOF'
{"entries":[{"instance_id":"a","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":10},{"instance_id":"b","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":70}]}
EOF
"$bin" plan --instances qa_instances.json --quota-json qa_raw.json --tasks 'fix a.py|fix b.py' --max-per-pool 1 --json >qa_raw_json
check_sql "json_array_length(readfile('qa_raw_json'),'$.pools')=2 AND json_extract(readfile('qa_raw_json'),'$.assignments[0].builder.shared_pool')='a' AND json_extract(readfile('qa_raw_json'),'$.assignments[0].builder.risk')='green' AND json_extract(readfile('qa_raw_json'),'$.assignments[0].builder.headroom_pct')=70"
check_sql "json_extract(readfile('qa_raw_json'),'$.assignments[1].builder.shared_pool')='p' AND json_extract(readfile('qa_raw_json'),'$.assignments[1].builder.risk')='red' AND json_extract(readfile('qa_raw_json'),'$.assignments[1].builder.headroom_pct')=10 AND json_array_length(readfile('qa_raw_json'),'$.warnings')=1 AND instr(json_extract(readfile('qa_raw_json'),'$.warnings[0]'),'task #2 builder assigned to red-risk pool ''p''')>0"
"$bin" plan --instances qa_instances.json --quota-json qa_raw.json --tasks 'fix a.py|fix b.py' --max-per-pool 1 >qa_raw_txt
case "$(cat qa_raw_txt)" in *"task #1 builder assigned to red-risk pool"*) cat qa_raw_txt >&2; exit 1 ;; *"green (70.0%)"*"red (10.0%)"*"WARN: task #2 builder assigned to red-risk pool 'p'"*) ;; *) cat qa_raw_txt >&2; exit 1 ;; esac
"$bin" plan --instances qa_instances.json --quota-json qa_raw.json --tasks 'fix a.py|fix b.py' --max-per-pool 1 --compact >qa_raw_compact
case "$(cat qa_raw_compact)" in *"task #1 builder assigned to red-risk pool"*) cat qa_raw_compact >&2; exit 1 ;; *"@a "*"@p "*"WARN: task #2 builder assigned to red-risk pool 'p'"*) ;; *) cat qa_raw_compact >&2; exit 1 ;; esac
"$bin" pick --instances qa_instances.json --quota-json qa_raw.json --task 'fix a.py' --json >qa_raw_pick_json
check_sql "json_extract(readfile('qa_raw_pick_json'),'$.instance_id')='b' AND json_extract(readfile('qa_raw_pick_json'),'$.shared_pool')='a' AND json_extract(readfile('qa_raw_pick_json'),'$.quota_headroom_pct')=70"
cat >qa_raw_report.json <<'EOF'
{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-01-01T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1.0,"entries":[{"instance_id":"a","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":10},{"instance_id":"b","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":70}]}
EOF
"$bin" quota --instances qa_instances.json --merge-quota qa_raw_report.json --json >qa_raw_quota_json
check_sql "json_array_length(readfile('qa_raw_quota_json'),'$.accounts')=2 AND (SELECT json_extract(value,'$.risk') FROM json_each(readfile('qa_raw_quota_json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='a')='green' AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa_raw_quota_json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='a')=70 AND (SELECT json_extract(value,'$.risk') FROM json_each(readfile('qa_raw_quota_json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='p')='red' AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa_raw_quota_json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='p')=10"
checks=$((checks + 2))

# QA-4a. Astra Re-Check #3 Finding 1: unified pool_map precedence over per-row policy fallback (CLI plan, CLI quota, MCP).
printf '%s\n' '{"account_pools":{"launcher":"p","a":"q"}}' >qa4_pol.json
printf '%s\n' '{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-01-01T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1,"entries":[{"instance_id":"a","model":"gpt-6.1-sol","quota_source":"snapshot","headroom_pct":10},{"instance_id":"a","provider_instance_id":"launcher","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95}]}' >qa4_mixed.json
"$bin" plan --tasks fix --quota-json qa4_mixed.json --policy qa4_pol.json --json >qa4_plan_json
check_sql "json_array_length(readfile('qa4_plan_json'),'$.pools')=1 AND json_extract(readfile('qa4_plan_json'),'$.pools[0].shared_pool')='p' AND json_extract(readfile('qa4_plan_json'),'$.pools[0].risk')='red' AND json_extract(readfile('qa4_plan_json'),'$.pools[0].headroom_pct')=10 AND json_extract(readfile('qa4_plan_json'),'$.assignments[0].builder.shared_pool')='p' AND json_array_length(readfile('qa4_plan_json'),'$.warnings')=1 AND instr(json_extract(readfile('qa4_plan_json'),'$.warnings[0]'),'red-risk pool ''p''')>0"
"$bin" quota --no-supersede --merge-quota qa4_mixed.json --policy qa4_pol.json --json >qa4_quota_json
check_sql "json_array_length(readfile('qa4_quota_json'),'$.accounts')=1 AND json_extract(readfile('qa4_quota_json'),'$.accounts[0].shared_pool')='p' AND json_extract(readfile('qa4_quota_json'),'$.accounts[0].risk')='red' AND json_array_length(readfile('qa4_quota_json'),'$.accounts[0].models')=2"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":401,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"fix\"],\"quota_json\":\"$root/qa4_mixed.json\"}}}" | "$bin" mcp --policy qa4_pol.json >qa4_mcp_plan_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa4_mcp_plan_raw'),'$.result.content[0].text');" >qa4_mcp_plan
check_sql "json_array_length(readfile('qa4_mcp_plan'),'$.pools')=1 AND json_extract(readfile('qa4_mcp_plan'),'$.pools[0].shared_pool')='p' AND json_extract(readfile('qa4_mcp_plan'),'$.pools[0].risk')='red' AND json_extract(readfile('qa4_mcp_plan'),'$.pools[0].headroom_pct')=10 AND json_array_length(readfile('qa4_mcp_plan'),'$.warnings')=1"
checks=$((checks + 3))

# QA-4b. Astra Re-Check #3 Finding 2: pool-level rate_limited blocks ALL models on that pool (CLI pick, CLI plan, MCP).
printf '%s\n' '{"entries":[{"instance_id":"a","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":70,"rate_limited":true}]}' >qa4_limited.json
"$bin" pick --task fix --quota-json qa4_limited.json --json >qa4_pick_lim
check_sql "json_extract(readfile('qa4_pick_lim'),'$.status')='unavailable' AND json_extract(readfile('qa4_pick_lim'),'$.model')='' AND json_extract(readfile('qa4_pick_lim'),'$.instance_id')=''"
"$bin" plan --tasks fix --quota-json qa4_limited.json --compact >qa4_plan_lim
case "$(cat qa4_plan_lim)" in *"gpt-6.2-sol"*) cat qa4_plan_lim >&2; exit 1 ;; *"(unassigned)"*) ;; *) cat qa4_plan_lim >&2; exit 1 ;; esac
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":402,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"quota_json\":\"$root/qa4_limited.json\"}}}" | "$bin" mcp >qa4_mcp_pick_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa4_mcp_pick_raw'),'$.result.content[0].text');" >qa4_mcp_pick
check_sql "json_extract(readfile('qa4_mcp_pick'),'$.status')='unavailable' AND json_extract(readfile('qa4_mcp_pick'),'$.model')='' AND json_extract(readfile('qa4_mcp_pick'),'$.recommended_model')=''"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":403,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"fix\"],\"quota_json\":\"$root/qa4_limited.json\"}}}" | "$bin" mcp >qa4_mcp_plan_lim_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa4_mcp_plan_lim_raw'),'$.result.content[0].text');" >qa4_mcp_plan_lim
check_sql "json_extract(readfile('qa4_mcp_plan_lim'),'$.assignments[0].builder.model')='' AND json_extract(readfile('qa4_mcp_plan_lim'),'$.assignments[0].builder.status')='unassigned'"
checks=$((checks + 4))

# QA-4c. Astra Re-Check #3 Finding 3: spin-check excludes failing pool 'p' (single-account + 2-account healthy control, CLI + MCP).
mkdir -p qa4_logs
printf '{"type":"user","message":{"role":"user","content":"Run suite"}}\n' >qa4_logs/s.jsonl
for idx in 1 2 3; do
    printf '{"type":"assistant","isApiErrorMessage":true,"error":"rate_limit_error 429","message":{"id":"qa4_%s","model":"claude-opus-5-6","usage":{"input_tokens":200,"output_tokens":20},"content":[]}}\n' "$idx" >>qa4_logs/s.jsonl
done
printf '%s\n' '{"schema":1,"accounts":[{"id":"p","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":10}]}]}' >qa4_u_only_p.json
BROUTE_USAGE_SNAPSHOT="$root/qa4_u_only_p.json" "$bin" spin-check --instance "p:claude:$root/qa4_logs" --json >qa4_spin_only_p
check_sql "json_array_length(readfile('qa4_spin_only_p'),'$.alerts')=1 AND json_extract(readfile('qa4_spin_only_p'),'$.alerts[0].recommended_action')='pause_for_human' AND json_extract(readfile('qa4_spin_only_p'),'$.alerts[0].suggested_fallback')='' AND instr(json_extract(readfile('qa4_spin_only_p'),'$.alerts[0].recovery_detail'),'-> p')=0 AND instr(json_extract(readfile('qa4_spin_only_p'),'$.alerts[0].recovery_detail'),'90.0% headroom')=0"
printf '%s\n' '{"jsonrpc":"2.0","id":404,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{"hours":24}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa4_u_only_p.json" "$bin" mcp --instance "p:claude:$root/qa4_logs" >qa4_mcp_spin_p_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa4_mcp_spin_p_raw'),'$.result.content[0].text');" >qa4_mcp_spin_p
check_sql "json_array_length(readfile('qa4_mcp_spin_p'),'$.alerts')=1 AND instr(json_extract(readfile('qa4_mcp_spin_p'),'$.alerts[0].recovery_detail'),'-> p')=0 AND instr(json_extract(readfile('qa4_mcp_spin_p'),'$.alerts[0].recovery_detail'),'90.0% headroom')=0"
printf '%s\n' '{"schema":1,"accounts":[{"id":"p","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":10}]},{"id":"r","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":100}]},{"id":"q","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":35}]}]}' >qa4_u_two.json
BROUTE_USAGE_SNAPSHOT="$root/qa4_u_two.json" "$bin" spin-check --instance "p:claude:$root/qa4_logs" --json >qa4_spin_two
check_sql "json_array_length(readfile('qa4_spin_two'),'$.alerts')=1 AND json_extract(readfile('qa4_spin_two'),'$.alerts[0].recovery_detail')='switch_account -> q (65.0% headroom)'"
printf '%s\n' '{"jsonrpc":"2.0","id":405,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{"hours":24}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa4_u_two.json" "$bin" mcp --instance "p:claude:$root/qa4_logs" >qa4_mcp_spin_two_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa4_mcp_spin_two_raw'),'$.result.content[0].text');" >qa4_mcp_spin_two
check_sql "json_array_length(readfile('qa4_mcp_spin_two'),'$.alerts')=1 AND json_extract(readfile('qa4_mcp_spin_two'),'$.alerts[0].recovery_detail')='switch_account -> q (65.0% headroom)'"
checks=$((checks + 4))

# QA-5a. Astra Re-Check #4 Defect 1: shared_with launcher/pool unification (CLI pick/plan/quota/spin-check + MCP).
mkdir -p qa5_d1_logs
printf '{"type":"user","message":{"role":"user","content":"Run tests"}}\n' >qa5_d1_logs/s.jsonl
for idx in 1 2 3; do
    printf '{"type":"assistant","isApiErrorMessage":true,"error":"rate_limit_error 429","message":{"id":"qa5d1_%s","model":"gpt-6.3-astra","usage":{"input_tokens":200,"output_tokens":20},"content":[]}}\n' "$idx" >>qa5_d1_logs/s.jsonl
done
printf '%s\n' "{\"instances\":[{\"id\":\"a\",\"provider\":\"codex\",\"dir\":\"$root/qa5_d1_logs\",\"provider_instance_id\":\"launcher\",\"account_pool\":\"p\"},{\"id\":\"b\",\"provider\":\"codex\",\"dir\":\"\",\"shared_with\":\"a\"}]}" >qa5_d1_insts.json
printf '%s\n' '{"account_pools":{"launcher":"p","a":"alias"}}' >qa5_d1_pol.json
printf '%s\n' '{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-12-31T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1,"entries":[{"instance_id":"a","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":70,"rate_limited":true},{"instance_id":"b","provider":"codex","model":"gpt-6.2-sol","quota_source":"snapshot","headroom_pct":95}]}' >qa5_d1_quota.json
printf '%s\n' '{"schema":1,"accounts":[{"id":"b","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":1}]}]}' >qa5_d1_usage.json
"$bin" pick --task fix --instances qa5_d1_insts.json --policy qa5_d1_pol.json --quota-json qa5_d1_quota.json --json >qa5_d1_pick
check_sql "json_extract(readfile('qa5_d1_pick'),'$.status')='unavailable' AND json_extract(readfile('qa5_d1_pick'),'$.model')=''"
"$bin" plan --tasks fix --instances qa5_d1_insts.json --policy qa5_d1_pol.json --quota-json qa5_d1_quota.json --json >qa5_d1_plan
check_sql "json_extract(readfile('qa5_d1_plan'),'$.assignments[0].builder.model')='' AND json_extract(readfile('qa5_d1_plan'),'$.assignments[0].builder.status')='unassigned'"
"$bin" quota --no-supersede --instances qa5_d1_insts.json --policy qa5_d1_pol.json --merge-quota qa5_d1_quota.json --json >qa5_d1_q
check_sql "json_array_length(readfile('qa5_d1_q'),'$.accounts')=1 AND json_extract(readfile('qa5_d1_q'),'$.accounts[0].shared_pool')='p' AND json_extract(readfile('qa5_d1_q'),'$.accounts[0].risk')='red'"
BROUTE_USAGE_SNAPSHOT="$root/qa5_d1_usage.json" "$bin" spin-check --instances qa5_d1_insts.json --policy qa5_d1_pol.json --json >qa5_d1_spin
check_sql "json_array_length(readfile('qa5_d1_spin'),'$.alerts')=1 AND instr(json_extract(readfile('qa5_d1_spin'),'$.alerts[0].recovery_detail'),'alias')=0 AND instr(json_extract(readfile('qa5_d1_spin'),'$.alerts[0].recovery_detail'),'99.0% headroom')=0"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":501,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"quota_json\":\"$root/qa5_d1_quota.json\"}}}" | "$bin" mcp --instances qa5_d1_insts.json --policy qa5_d1_pol.json >qa5_d1_mcp_pick_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa5_d1_mcp_pick_raw'),'$.result.content[0].text');" >qa5_d1_mcp_pick
check_sql "json_extract(readfile('qa5_d1_mcp_pick'),'$.status')='unavailable' AND json_extract(readfile('qa5_d1_mcp_pick'),'$.model')=''"
printf '%s\n' '{"jsonrpc":"2.0","id":502,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{"hours":24}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa5_d1_usage.json" "$bin" mcp --instances qa5_d1_insts.json --policy qa5_d1_pol.json >qa5_d1_mcp_spin_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa5_d1_mcp_spin_raw'),'$.result.content[0].text');" >qa5_d1_mcp_spin
check_sql "json_array_length(readfile('qa5_d1_mcp_spin'),'$.alerts')=1 AND instr(json_extract(readfile('qa5_d1_mcp_spin'),'$.alerts[0].recovery_detail'),'alias')=0 AND instr(json_extract(readfile('qa5_d1_mcp_spin'),'$.alerts[0].recovery_detail'),'99.0% headroom')=0"
checks=$((checks + 6))

# QA-5b. Astra Re-Check #4 Defect 2: active cooldown_active:true at 0% headroom blocks Sol at 95% (CLI + MCP).
printf '%s\n' '{"entries":[{"instance_id":"a","account_pool":"p","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":0,"cooldown_active":true,"resets_at":"2099-01-01T00:00:00Z"},{"instance_id":"a","account_pool":"p","provider":"codex","model":"gpt-6.2-sol","quota_source":"snapshot","headroom_pct":95}]}' >qa5_d2_cd0.json
"$bin" pick --task fix --quota-json qa5_d2_cd0.json --json >qa5_d2_pick
check_sql "json_extract(readfile('qa5_d2_pick'),'$.status')='unavailable' AND json_extract(readfile('qa5_d2_pick'),'$.model')=''"
"$bin" plan --tasks fix --quota-json qa5_d2_cd0.json --json >qa5_d2_plan
check_sql "json_extract(readfile('qa5_d2_plan'),'$.assignments[0].builder.model')='' AND json_extract(readfile('qa5_d2_plan'),'$.assignments[0].builder.status')='unassigned'"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":503,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"quota_json\":\"$root/qa5_d2_cd0.json\"}}}" | "$bin" mcp >qa5_d2_mcp_pick_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa5_d2_mcp_pick_raw'),'$.result.content[0].text');" >qa5_d2_mcp_pick
check_sql "json_extract(readfile('qa5_d2_mcp_pick'),'$.status')='unavailable' AND json_extract(readfile('qa5_d2_mcp_pick'),'$.model')=''"
printf '%s\n' '{"entries":[{"instance_id":"a","account_pool":"p","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":0,"resets_at":"2099-01-01T00:00:00Z"},{"instance_id":"a","account_pool":"p","provider":"codex","model":"gpt-6.2-sol","quota_source":"snapshot","headroom_pct":95}]}' >qa5_d2_ctrl.json
"$bin" pick --task fix --quota-json qa5_d2_ctrl.json --json >qa5_d2_ctrl_pick
check_sql "json_extract(readfile('qa5_d2_ctrl_pick'),'$.status')='ok' AND json_extract(readfile('qa5_d2_ctrl_pick'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa5_d2_ctrl_pick'),'$.quota_headroom_pct')=95"
checks=$((checks + 4))

# QA-5c. Astra Re-Check #4 Defect 3: expired rate_limited (resets_at 2020) does NOT propagate onto sibling b@p (CLI + MCP).
printf '%s\n' '{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-12-31T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1,"entries":[{"instance_id":"a","account_pool":"p","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":70,"rate_limited":true,"resets_at":"2020-01-01T00:00:00Z"},{"instance_id":"b","account_pool":"p","provider":"codex","model":"gpt-6.2-sol","quota_source":"snapshot","headroom_pct":95}]}' >qa5_d3_exp.json
"$bin" pick --task fix --quota-json qa5_d3_exp.json --json >qa5_d3_pick
check_sql "json_extract(readfile('qa5_d3_pick'),'$.status')!='unavailable' AND json_extract(readfile('qa5_d3_pick'),'$.model')!=''"
"$bin" plan --tasks fix --quota-json qa5_d3_exp.json --json >qa5_d3_plan
check_sql "json_extract(readfile('qa5_d3_plan'),'$.assignments[0].builder.model')!='' AND json_extract(readfile('qa5_d3_plan'),'$.assignments[0].builder.risk')='green' AND json_extract(readfile('qa5_d3_plan'),'$.assignments[0].builder.headroom_pct')=95"
"$bin" quota --no-supersede --merge-quota qa5_d3_exp.json --json >qa5_d3_q
check_sql "json_array_length(readfile('qa5_d3_q'),'$.accounts')=1 AND json_extract(readfile('qa5_d3_q'),'$.accounts[0].risk')='green'"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":504,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"quota_json\":\"$root/qa5_d3_exp.json\"}}}" | "$bin" mcp >qa5_d3_mcp_pick_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa5_d3_mcp_pick_raw'),'$.result.content[0].text');" >qa5_d3_mcp_pick
check_sql "json_extract(readfile('qa5_d3_mcp_pick'),'$.status')!='unavailable' AND json_extract(readfile('qa5_d3_mcp_pick'),'$.model')!=''"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":505,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"fix\"],\"quota_json\":\"$root/qa5_d3_exp.json\"}}}" | "$bin" mcp >qa5_d3_mcp_plan_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa5_d3_mcp_plan_raw'),'$.result.content[0].text');" >qa5_d3_mcp_plan
check_sql "json_extract(readfile('qa5_d3_mcp_plan'),'$.assignments[0].builder.model')!='' AND json_extract(readfile('qa5_d3_mcp_plan'),'$.assignments[0].builder.risk')='green'"
checks=$((checks + 5))

# QA-5d. Astra Re-Check #4 Defect 4: cross-provider bare instance_id "a" isolation in BOTH row orders (CLI + MCP).
printf '%s\n' '{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-12-31T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1,"entries":[{"instance_id":"a","account_pool":"p","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70,"rate_limited":true},{"instance_id":"a","account_pool":"q","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95}]}' >qa5_d4_ord1.json
printf '%s\n' '{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-12-31T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1,"entries":[{"instance_id":"a","account_pool":"q","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95},{"instance_id":"a","account_pool":"p","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70,"rate_limited":true}]}' >qa5_d4_ord2.json
for ord in ord1 ord2; do
    qf="qa5_d4_${ord}.json"
    "$bin" pick --task 'build multi-file auth architecture' --quota-json "$qf" --json >"qa5_d4_pick_${ord}"
    check_sql "json_extract(readfile('qa5_d4_pick_${ord}'),'$.status')='ok' AND json_extract(readfile('qa5_d4_pick_${ord}'),'$.provider')='codex' AND json_extract(readfile('qa5_d4_pick_${ord}'),'$.shared_pool')='q' AND json_extract(readfile('qa5_d4_pick_${ord}'),'$.model')='gpt-6.3-astra'"
    "$bin" plan --tasks 'build multi-file auth architecture' --quota-json "$qf" --json >"qa5_d4_plan_${ord}"
    check_sql "json_extract(readfile('qa5_d4_plan_${ord}'),'$.assignments[0].builder.provider')='codex' AND json_extract(readfile('qa5_d4_plan_${ord}'),'$.assignments[0].builder.shared_pool')='q' AND json_extract(readfile('qa5_d4_plan_${ord}'),'$.assignments[0].builder.risk')='green'"
    "$bin" quota --no-supersede --merge-quota "$qf" --json >"qa5_d4_q_${ord}"
    check_sql "json_array_length(readfile('qa5_d4_q_${ord}'),'$.accounts')=2 AND (SELECT json_extract(value,'$.risk') FROM json_each(readfile('qa5_d4_q_${ord}'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='p')='red' AND (SELECT json_extract(value,'$.risk') FROM json_each(readfile('qa5_d4_q_${ord}'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='q')='green'"
    printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":506,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"build multi-file auth architecture\",\"quota_json\":\"$root/$qf\"}}}" | "$bin" mcp >"qa5_d4_mcp_${ord}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa5_d4_mcp_${ord}_raw'),'$.result.content[0].text');" >"qa5_d4_mcp_${ord}"
    check_sql "json_extract(readfile('qa5_d4_mcp_${ord}'),'$.status')='ok' AND json_extract(readfile('qa5_d4_mcp_${ord}'),'$.provider')='codex' AND json_extract(readfile('qa5_d4_mcp_${ord}'),'$.model')='gpt-6.3-astra'"
done
checks=$((checks + 8))

# QA-5e. Astra Re-Check #4 Defect 5: spin-check ignores expired quota windows (CLI + MCP).
printf '%s\n' '{"schema":1,"accounts":[{"id":"p","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":10}]},{"id":"stale_hi","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":2,"resets_at":"2020-01-01T00:00:00Z"}]},{"id":"q","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":35,"resets_at":"2099-01-01T00:00:00Z"}]}]}' >qa5_d5a.json
BROUTE_USAGE_SNAPSHOT="$root/qa5_d5a.json" "$bin" spin-check --instance "p:claude:$root/qa4_logs" --json >qa5_d5a_spin
check_sql "json_array_length(readfile('qa5_d5a_spin'),'$.alerts')=1 AND json_extract(readfile('qa5_d5a_spin'),'$.alerts[0].recovery_detail')='switch_account -> q (65.0% headroom)'"
printf '%s\n' '{"jsonrpc":"2.0","id":507,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{"hours":24}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa5_d5a.json" "$bin" mcp --instance "p:claude:$root/qa4_logs" >qa5_d5a_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa5_d5a_mcp_raw'),'$.result.content[0].text');" >qa5_d5a_mcp
check_sql "json_array_length(readfile('qa5_d5a_mcp'),'$.alerts')=1 AND json_extract(readfile('qa5_d5a_mcp'),'$.alerts[0].recovery_detail')='switch_account -> q (65.0% headroom)'"
printf '%s\n' '{"schema":1,"accounts":[{"id":"p","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":10}]},{"id":"q","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":100,"resets_at":"2020-01-01T00:00:00Z"},{"kind":"week","used_percent":35,"resets_at":"2099-01-01T00:00:00Z"}]}]}' >qa5_d5b.json
BROUTE_USAGE_SNAPSHOT="$root/qa5_d5b.json" "$bin" spin-check --instance "p:claude:$root/qa4_logs" --json >qa5_d5b_spin
check_sql "json_array_length(readfile('qa5_d5b_spin'),'$.alerts')=1 AND json_extract(readfile('qa5_d5b_spin'),'$.alerts[0].recovery_detail')='switch_account -> q (65.0% headroom)'"
printf '%s\n' '{"jsonrpc":"2.0","id":508,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{"hours":24}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa5_d5b.json" "$bin" mcp --instance "p:claude:$root/qa4_logs" >qa5_d5b_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa5_d5b_mcp_raw'),'$.result.content[0].text');" >qa5_d5b_mcp
check_sql "json_array_length(readfile('qa5_d5b_mcp'),'$.alerts')=1 AND json_extract(readfile('qa5_d5b_mcp'),'$.alerts[0].recovery_detail')='switch_account -> q (65.0% headroom)'"
checks=$((checks + 4))

# QA-6a. Astra Re-Check #5 Bug 1: mixed-headroom pool (Astra 0% without cooldown, Sol 95%) round-trip via CLI & MCP quota -> pick/plan keeps Sol selectable at 95%, while explicit cooldown_active:true at 0% still blocks Sol.
mkdir -p qa6_mixed_logs
now_qa6=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"timestamp":"%s","type":"token_usage_record","payload":{"model":"gpt-6.3-astra","usage":{"input_tokens":500}}}\n' "$now_qa6" >qa6_mixed_logs/s.jsonl
printf '{"timestamp":"%s","type":"token_usage_record","payload":{"model":"gpt-6.2-sol","usage":{"input_tokens":500}}}\n' "$now_qa6" >>qa6_mixed_logs/s.jsonl
printf '%s\n' '{"schema":1,"collected_at":"2026-12-31T00:00:00Z","accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":5,"resets_at":"2099-01-01T00:00:00Z"},{"kind":"model","model":"gpt-6.3-astra","used_percent":100,"resets_at":"2099-01-01T00:00:00Z"}]}]}' >qa6_mixed_usage.json
"$bin" quota --no-supersede --no-cache --instance "a:codex:$root/qa6_mixed_logs" --usage-snapshot qa6_mixed_usage.json --json >qa6_cli_q.json
check_sql "json_array_length(readfile('qa6_cli_q.json'),'$.accounts')=1 AND json_extract(readfile('qa6_cli_q.json'),'$.accounts[0].status')='per_model' AND (SELECT json_extract(value,'$.cooldown_active') FROM json_each(readfile('qa6_cli_q.json'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='gpt-6.3-astra')=0 AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa6_cli_q.json'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='gpt-6.2-sol')=95"
printf '%s\n' '{"jsonrpc":"2.0","id":601,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa6_mixed_usage.json" "$bin" mcp --instance "a:codex:$root/qa6_mixed_logs" >qa6_mcp_q_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa6_mcp_q_raw'),'$.result.content[0].text');" >qa6_mcp_q.json
check_sql "json_array_length(readfile('qa6_mcp_q.json'),'$.accounts')=1 AND json_extract(readfile('qa6_mcp_q.json'),'$.accounts[0].status')='per_model' AND (SELECT json_extract(value,'$.cooldown_active') FROM json_each(readfile('qa6_mcp_q.json'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='gpt-6.3-astra')=0"
for qrt in qa6_cli_q.json qa6_mcp_q.json; do
    "$bin" pick --task fix --quota-json "$qrt" --json >"qa6_pick_${qrt}"
    check_sql "json_extract(readfile('qa6_pick_${qrt}'),'$.status')='ok' AND json_extract(readfile('qa6_pick_${qrt}'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa6_pick_${qrt}'),'$.quota_headroom_pct')=95"
    "$bin" plan --tasks fix --quota-json "$qrt" --json >"qa6_plan_${qrt}"
    check_sql "json_extract(readfile('qa6_plan_${qrt}'),'$.assignments[0].builder.model')='gpt-6.2-sol' AND COALESCE(json_extract(readfile('qa6_plan_${qrt}'),'$.assignments[0].builder.status'),'')!='unassigned' AND json_extract(readfile('qa6_plan_${qrt}'),'$.assignments[0].builder.headroom_pct')=95 AND json_extract(readfile('qa6_plan_${qrt}'),'$.assignments[0].builder.risk')='green' AND json_array_length(readfile('qa6_plan_${qrt}'),'$.warnings')=0"
    printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":602,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"quota_json\":\"$root/$qrt\"}}}" | "$bin" mcp >"qa6_mcp_pick_${qrt}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa6_mcp_pick_${qrt}_raw'),'$.result.content[0].text');" >"qa6_mcp_pick_${qrt}"
    check_sql "json_extract(readfile('qa6_mcp_pick_${qrt}'),'$.status')='ok' AND json_extract(readfile('qa6_mcp_pick_${qrt}'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa6_mcp_pick_${qrt}'),'$.quota_headroom_pct')=95"
    printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":603,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"fix\"],\"quota_json\":\"$root/$qrt\"}}}" | "$bin" mcp >"qa6_mcp_plan_${qrt}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa6_mcp_plan_${qrt}_raw'),'$.result.content[0].text');" >"qa6_mcp_plan_${qrt}"
    check_sql "json_extract(readfile('qa6_mcp_plan_${qrt}'),'$.assignments[0].builder.model')='gpt-6.2-sol' AND COALESCE(json_extract(readfile('qa6_mcp_plan_${qrt}'),'$.assignments[0].builder.status'),'')!='unassigned' AND json_extract(readfile('qa6_mcp_plan_${qrt}'),'$.assignments[0].builder.headroom_pct')=95 AND json_extract(readfile('qa6_mcp_plan_${qrt}'),'$.assignments[0].builder.risk')='green' AND json_array_length(readfile('qa6_mcp_plan_${qrt}'),'$.warnings')=0"
done
printf '%s\n' '{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-12-31T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1,"entries":[{"instance_id":"a","account_pool":"p","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":0,"cooldown_active":true,"resets_at":"2099-01-01T00:00:00Z"},{"instance_id":"a","account_pool":"p","provider":"codex","model":"gpt-6.2-sol","quota_source":"snapshot","headroom_pct":95}]}' >qa6_cd0_in.json
"$bin" quota --no-supersede --merge-quota qa6_cd0_in.json --usage-snapshot qa6_mixed_usage.json --json >qa6_cd0_out.json
"$bin" pick --task fix --quota-json qa6_cd0_out.json --json >qa6_cd0_pick
check_sql "json_extract(readfile('qa6_cd0_pick'),'$.status')='unavailable' AND json_extract(readfile('qa6_cd0_pick'),'$.model')=''"
"$bin" plan --tasks fix --quota-json qa6_cd0_out.json --json >qa6_cd0_plan
check_sql "json_extract(readfile('qa6_cd0_plan'),'$.assignments[0].builder.model')='' AND json_extract(readfile('qa6_cd0_plan'),'$.assignments[0].builder.status')='unassigned'"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":604,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"quota_json\":\"$root/qa6_cd0_out.json\"}}}" | "$bin" mcp >qa6_cd0_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa6_cd0_mcp_raw'),'$.result.content[0].text');" >qa6_cd0_mcp
check_sql "json_extract(readfile('qa6_cd0_mcp'),'$.status')='unavailable' AND json_extract(readfile('qa6_cd0_mcp'),'$.model')=''"
checks=$((checks + 13))

# QA-6b. Astra Re-Check #5 Bug 2: expired 98% quota entry (reset in 2020) merged with empty schema-1 usage snapshot stays unknown (never resurrected at 100%) so live q at 65% wins in quota/pick/plan/MCP.
printf '%s\n' '{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-12-31T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1,"entries":[{"instance_id":"stale_hi","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":98,"resets_at":"2020-01-01T00:00:00Z"},{"instance_id":"q","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":65,"resets_at":"2099-01-01T00:00:00Z"}]}' >qa6_exp98_in.json
printf '%s\n' '{"schema":1,"accounts":[]}' >qa6_empty_u.json
"$bin" quota --no-supersede --merge-quota qa6_exp98_in.json --usage-snapshot qa6_empty_u.json --json >qa6_exp98_q.json
check_sql "json_array_length(readfile('qa6_exp98_q.json'),'$.accounts')=2 AND (SELECT json_extract(value,'$.status') FROM json_each(readfile('qa6_exp98_q.json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='stale_hi')='unknown' AND (SELECT json_type(value,'$.headroom_pct') FROM json_each(readfile('qa6_exp98_q.json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='stale_hi')='null' AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa6_exp98_q.json'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='q')=65"
"$bin" pick --task 'build multi-file auth architecture' --quota-json qa6_exp98_q.json --usage-snapshot qa6_empty_u.json --json >qa6_exp98_pick
check_sql "json_extract(readfile('qa6_exp98_pick'),'$.status')='ok' AND json_extract(readfile('qa6_exp98_pick'),'$.instance_id')='q' AND json_extract(readfile('qa6_exp98_pick'),'$.quota_headroom_pct')=65"
"$bin" plan --tasks 'build multi-file auth architecture' --quota-json qa6_exp98_q.json --usage-snapshot qa6_empty_u.json --json >qa6_exp98_plan
check_sql "json_extract(readfile('qa6_exp98_plan'),'$.assignments[0].builder.shared_pool')='q' AND json_extract(readfile('qa6_exp98_plan'),'$.assignments[0].builder.headroom_pct')=65 AND json_extract(readfile('qa6_exp98_plan'),'$.assignments[0].builder.risk')='green'"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":605,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"build multi-file auth architecture\",\"quota_json\":\"$root/qa6_exp98_q.json\"}}}" | BROUTE_USAGE_SNAPSHOT="$root/qa6_empty_u.json" "$bin" mcp >qa6_exp98_mcp_pick_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa6_exp98_mcp_pick_raw'),'$.result.content[0].text');" >qa6_exp98_mcp_pick
check_sql "json_extract(readfile('qa6_exp98_mcp_pick'),'$.status')='ok' AND json_extract(readfile('qa6_exp98_mcp_pick'),'$.instance_id')='q' AND json_extract(readfile('qa6_exp98_mcp_pick'),'$.quota_headroom_pct')=65"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":606,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"build multi-file auth architecture\"],\"quota_json\":\"$root/qa6_exp98_q.json\"}}}" | BROUTE_USAGE_SNAPSHOT="$root/qa6_empty_u.json" "$bin" mcp >qa6_exp98_mcp_plan_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa6_exp98_mcp_plan_raw'),'$.result.content[0].text');" >qa6_exp98_mcp_plan
check_sql "json_extract(readfile('qa6_exp98_mcp_plan'),'$.assignments[0].builder.shared_pool')='q' AND json_extract(readfile('qa6_exp98_mcp_plan'),'$.assignments[0].builder.headroom_pct')=65 AND json_extract(readfile('qa6_exp98_mcp_plan'),'$.assignments[0].builder.risk')='green'"
checks=$((checks + 5))

# QA-7a. Astra Stress #2 Finding 1: cross-provider implicit pool isolation (no account_pool) in BOTH row orders across CLI pick/plan/quota & MCP.
printf '%s\n' '{"entries":[{"instance_id":"a","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70,"rate_limited":true},{"instance_id":"a","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95}]}' >qa7_f1_ord1.json
printf '%s\n' '{"entries":[{"instance_id":"a","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95},{"instance_id":"a","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70,"rate_limited":true}]}' >qa7_f1_ord2.json
printf '%s\n' '{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-12-31T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1,"entries":[{"instance_id":"a","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70,"rate_limited":true},{"instance_id":"a","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95}]}' >qa7_f1_rep_ord1.json
printf '%s\n' '{"version":"0.8.0","window_hours":5,"weekly_days":7,"generated_at":"2026-12-31T00:00:00Z","files_scanned":1,"bytes_scanned":1,"elapsed_ms":1,"entries":[{"instance_id":"a","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":95},{"instance_id":"a","provider":"claude","model":"claude-opus-5-6","quota_source":"snapshot","headroom_pct":70,"rate_limited":true}]}' >qa7_f1_rep_ord2.json
for ord in ord1 ord2; do
    qf="qa7_f1_${ord}.json"
    qrf="qa7_f1_rep_${ord}.json"
    "$bin" pick --task fix --quota-json "$qf" --json >"qa7_f1_pick_${ord}"
    check_sql "json_extract(readfile('qa7_f1_pick_${ord}'),'$.status')='ok' AND json_extract(readfile('qa7_f1_pick_${ord}'),'$.provider')='codex' AND json_extract(readfile('qa7_f1_pick_${ord}'),'$.instance_id')='a' AND json_extract(readfile('qa7_f1_pick_${ord}'),'$.shared_pool')='codex:a' AND json_extract(readfile('qa7_f1_pick_${ord}'),'$.model')='gpt-6.3-astra' AND json_extract(readfile('qa7_f1_pick_${ord}'),'$.quota_headroom_pct')=95"
    "$bin" plan --tasks fix --quota-json "$qf" --json >"qa7_f1_plan_${ord}"
    check_sql "json_extract(readfile('qa7_f1_plan_${ord}'),'$.assignments[0].builder.provider')='codex' AND json_extract(readfile('qa7_f1_plan_${ord}'),'$.assignments[0].builder.shared_pool')='codex:a' AND json_extract(readfile('qa7_f1_plan_${ord}'),'$.assignments[0].builder.model')='gpt-6.3-astra' AND json_extract(readfile('qa7_f1_plan_${ord}'),'$.assignments[0].builder.headroom_pct')=95 AND json_extract(readfile('qa7_f1_plan_${ord}'),'$.assignments[0].builder.risk')='green'"
    "$bin" quota --no-supersede --merge-quota "$qrf" --json >"qa7_f1_q_${ord}"
    check_sql "json_array_length(readfile('qa7_f1_q_${ord}'),'$.accounts')=2 AND (SELECT json_extract(value,'$.risk') FROM json_each(readfile('qa7_f1_q_${ord}'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='claude:a')='red' AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa7_f1_q_${ord}'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='codex:a')=95"
    printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":701,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"quota_json\":\"$root/$qf\"}}}" | "$bin" mcp >"qa7_f1_mcp_pick_${ord}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa7_f1_mcp_pick_${ord}_raw'),'$.result.content[0].text');" >"qa7_f1_mcp_pick_${ord}"
    check_sql "json_extract(readfile('qa7_f1_mcp_pick_${ord}'),'$.status')='ok' AND json_extract(readfile('qa7_f1_mcp_pick_${ord}'),'$.provider')='codex' AND json_extract(readfile('qa7_f1_mcp_pick_${ord}'),'$.model')='gpt-6.3-astra' AND json_extract(readfile('qa7_f1_mcp_pick_${ord}'),'$.quota_headroom_pct')=95"
    printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":702,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"fix\"],\"quota_json\":\"$root/$qf\"}}}" | "$bin" mcp >"qa7_f1_mcp_plan_${ord}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa7_f1_mcp_plan_${ord}_raw'),'$.result.content[0].text');" >"qa7_f1_mcp_plan_${ord}"
    check_sql "json_extract(readfile('qa7_f1_mcp_plan_${ord}'),'$.assignments[0].builder.provider')='codex' AND json_extract(readfile('qa7_f1_mcp_plan_${ord}'),'$.assignments[0].builder.shared_pool')='codex:a' AND json_extract(readfile('qa7_f1_mcp_plan_${ord}'),'$.assignments[0].builder.model')='gpt-6.3-astra' AND json_extract(readfile('qa7_f1_mcp_plan_${ord}'),'$.assignments[0].builder.headroom_pct')=95"
done
checks=$((checks + 10))

# QA-7b. Astra Stress #2 Findings 2 & 3: relative --session p/s.jsonl resolves owner p (recommends q at 92%, never p at 99%),
# and cold-cache spin-check with recent 429 in q/q.jsonl excludes q and recommends r at 54% on the VERY FIRST call (CLI + MCP).
mkdir -p qa7_spin/p qa7_spin/q qa7_spin/r qa7_empty_cache
now_qa7=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"type":"user","message":{"role":"user","content":"Run tests"}}\n' >qa7_spin/p/s.jsonl
for idx in 1 2 3; do
    printf '{"timestamp":"%s","type":"assistant","isApiErrorMessage":true,"error":"rate_limit_error 429","message":{"id":"qa7p_%s","model":"claude-opus-5-6","usage":{"input_tokens":200,"output_tokens":20},"content":[]}}\n' "$now_qa7" "$idx" >>qa7_spin/p/s.jsonl
done
printf '%s\n' '{"schema":1,"accounts":[{"id":"p","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":1}]},{"id":"q","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":8}]},{"id":"r","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":46}]}]}' >qa7_spin_usage.json
(
    cd qa7_spin
    XDG_CACHE_HOME="$root/qa7_empty_cache" BROUTE_USAGE_SNAPSHOT="$root/qa7_spin_usage.json" "$bin" spin-check --instance "p:claude:$PWD/p" --instance "q:claude:$PWD/q" --instance "r:claude:$PWD/r" --session p/s.jsonl --json >"$root/qa7_f2_cli"
    printf '%s\n' '{"jsonrpc":"2.0","id":703,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{"session":"p/s.jsonl"}}}' | XDG_CACHE_HOME="$root/qa7_empty_cache" BROUTE_USAGE_SNAPSHOT="$root/qa7_spin_usage.json" "$bin" mcp --instance "p:claude:$PWD/p" --instance "q:claude:$PWD/q" --instance "r:claude:$PWD/r" >"$root/qa7_f2_mcp_raw"
)
check_sql "json_array_length(readfile('qa7_f2_cli'),'$.alerts')=1 AND json_extract(readfile('qa7_f2_cli'),'$.alerts[0].instance_id')='p' AND json_extract(readfile('qa7_f2_cli'),'$.alerts[0].recovery_detail')='switch_account -> q (92.0% headroom)'"
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa7_f2_mcp_raw'),'$.result.content[0].text');" >qa7_f2_mcp
check_sql "json_array_length(readfile('qa7_f2_mcp'),'$.alerts')=1 AND json_extract(readfile('qa7_f2_mcp'),'$.alerts[0].instance_id')='p' AND json_extract(readfile('qa7_f2_mcp'),'$.alerts[0].recovery_detail')='switch_account -> q (92.0% headroom)'"
# Now add a recent 429 in q/q.jsonl on a completely cold XDG_CACHE_HOME and verify r (54.0%) is picked on the VERY FIRST call!
printf '{"timestamp":"%s","type":"assistant","isApiErrorMessage":true,"error":"rate_limit_error 429","message":{"id":"qa7q_1","model":"claude-opus-5-6","usage":{"input_tokens":100,"output_tokens":10},"content":[]}}\n' "$now_qa7" >qa7_spin/q/q.jsonl
(
    cd qa7_spin
    XDG_CACHE_HOME="$root/qa7_empty_cache" BROUTE_USAGE_SNAPSHOT="$root/qa7_spin_usage.json" "$bin" spin-check --instance "p:claude:$PWD/p" --instance "q:claude:$PWD/q" --instance "r:claude:$PWD/r" --session p/s.jsonl --json >"$root/qa7_f3_cli"
    printf '%s\n' '{"jsonrpc":"2.0","id":704,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{"session":"p/s.jsonl"}}}' | XDG_CACHE_HOME="$root/qa7_empty_cache" BROUTE_USAGE_SNAPSHOT="$root/qa7_spin_usage.json" "$bin" mcp --instance "p:claude:$PWD/p" --instance "q:claude:$PWD/q" --instance "r:claude:$PWD/r" >"$root/qa7_f3_mcp_raw"
)
check_sql "json_array_length(readfile('qa7_f3_cli'),'$.alerts')=1 AND json_extract(readfile('qa7_f3_cli'),'$.alerts[0].instance_id')='p' AND json_extract(readfile('qa7_f3_cli'),'$.alerts[0].recovery_detail')='switch_account -> r (54.0% headroom)'"
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa7_f3_mcp_raw'),'$.result.content[0].text');" >qa7_f3_mcp
check_sql "json_array_length(readfile('qa7_f3_mcp'),'$.alerts')=1 AND json_extract(readfile('qa7_f3_mcp'),'$.alerts[0].instance_id')='p' AND json_extract(readfile('qa7_f3_mcp'),'$.alerts[0].recovery_detail')='switch_account -> r (54.0% headroom)'"
checks=$((checks + 4))

# QA-7c. Astra Stress #2 Finding 4: missing/unreadable --session exits 2 with JSON error in CLI and JSON-RPC -32602 in MCP.
rc_f4=0
"$bin" spin-check --session nonexistent.jsonl --json >qa7_f4_cli 2>qa7_f4_err || rc_f4=$?
[ "$rc_f4" -eq 2 ] || { printf 'FAIL: missing --session exited %s (expected 2)\n' "$rc_f4" >&2; exit 1; }
check_sql "json_extract(readfile('qa7_f4_cli'),'$.code')=2 AND instr(json_extract(readfile('qa7_f4_cli'),'$.error'),'nonexistent.jsonl')>0"
printf '%s\n' '{"jsonrpc":"2.0","id":705,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{"session":"nonexistent.jsonl"}}}' | "$bin" mcp >qa7_f4_mcp
check_sql "json_extract(readfile('qa7_f4_mcp'),'$.error.code')=-32602 AND instr(json_extract(readfile('qa7_f4_mcp'),'$.error.message'),'nonexistent.jsonl')>0"
if [ "$(id -u)" -ne 0 ]; then
    printf '%s\n' '{"type":"user"}' >qa7_unreadable.jsonl
    chmod 000 qa7_unreadable.jsonl
    rc_f4u=0
    "$bin" spin-check --session qa7_unreadable.jsonl --json >qa7_f4u_cli 2>qa7_f4u_err || rc_f4u=$?
    printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":706,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_spin_check\",\"arguments\":{\"session\":\"$root/qa7_unreadable.jsonl\"}}}" | "$bin" mcp >qa7_f4u_mcp
    chmod 600 qa7_unreadable.jsonl
    [ "$rc_f4u" -eq 2 ] || { printf 'FAIL: unreadable --session exited %s (expected 2)\n' "$rc_f4u" >&2; exit 1; }
    check_sql "json_extract(readfile('qa7_f4u_cli'),'$.code')=2"
    check_sql "json_extract(readfile('qa7_f4u_mcp'),'$.error.code')=-32602"
fi
checks=$((checks + 2))

# QA-7d. Astra Stress #2 Finding 5: CLI and MCP default spin window aligned to 48h (36-hour-old session gives identical alerts).
mkdir -p qa7_w36
cp qa7_spin/p/s.jsonl qa7_w36/old36.jsonl
TZ=UTC touch -t "$(TZ=UTC date -v-36H +%Y%m%d%H%M.%S 2>/dev/null || TZ=UTC date -d '36 hours ago' +%Y%m%d%H%M.%S)" qa7_w36/old36.jsonl
"$bin" spin-check --instance "w36:claude:$root/qa7_w36" --json >qa7_f5_cli
check_sql "json_extract(readfile('qa7_f5_cli'),'$.hours')=48 AND json_extract(readfile('qa7_f5_cli'),'$.files_scanned')=1 AND json_array_length(readfile('qa7_f5_cli'),'$.alerts')=1"
printf '%s\n' '{"jsonrpc":"2.0","id":707,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{}}}' | "$bin" mcp --instance "w36:claude:$root/qa7_w36" >qa7_f5_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa7_f5_mcp_raw'),'$.result.content[0].text');" >qa7_f5_mcp
check_sql "json_extract(readfile('qa7_f5_mcp'),'$.hours')=48 AND json_extract(readfile('qa7_f5_mcp'),'$.files_scanned')=1 AND json_array_length(readfile('qa7_f5_mcp'),'$.alerts')=1"
checks=$((checks + 2))

# QA-8a. Astra 6.3 QA Audit Finding 1: per-model 0% non-cooldown in plan (Astra 0%, Sol 95% -> Sol 95% green) & spin (Sonnet 0%, Opus 95% on q -> q 95% over r 54%).
printf '%s\n' '{"entries":[{"instance_id":"a","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":0,"cooldown_active":false,"resets_at":"2099-01-01T00:00:00Z"},{"instance_id":"a","provider":"codex","model":"gpt-6.2-sol","quota_source":"snapshot","headroom_pct":95,"resets_at":"2099-01-01T00:00:00Z"}]}' >qa8_f1_plan.json
"$bin" plan --tasks fix --quota-json qa8_f1_plan.json --json >qa8_f1_plan_out
check_sql "json_extract(readfile('qa8_f1_plan_out'),'$.assignments[0].builder.model')='gpt-6.2-sol' AND json_extract(readfile('qa8_f1_plan_out'),'$.assignments[0].builder.headroom_pct')=95 AND json_extract(readfile('qa8_f1_plan_out'),'$.assignments[0].builder.risk')='green' AND json_array_length(readfile('qa8_f1_plan_out'),'$.warnings')=0"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":801,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"fix\"],\"quota_json\":\"$root/qa8_f1_plan.json\"}}}" | "$bin" mcp >qa8_f1_mcp_plan_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa8_f1_mcp_plan_raw'),'$.result.content[0].text');" >qa8_f1_mcp_plan
check_sql "json_extract(readfile('qa8_f1_mcp_plan'),'$.assignments[0].builder.model')='gpt-6.2-sol' AND json_extract(readfile('qa8_f1_mcp_plan'),'$.assignments[0].builder.headroom_pct')=95 AND json_extract(readfile('qa8_f1_mcp_plan'),'$.assignments[0].builder.risk')='green'"
mkdir -p qa8_spin/p qa8_spin/q qa8_spin/r qa8_spin_cache
now_qa8=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"type":"user","message":{"role":"user","content":"Run"}}\n' >qa8_spin/p/s.jsonl
for idx in 1 2 3; do
    printf '{"timestamp":"%s","type":"assistant","isApiErrorMessage":true,"error":"rate_limit_error 429","message":{"id":"qa8p_%s","model":"claude-opus-5-6","usage":{"input_tokens":200,"output_tokens":20},"content":[]}}\n' "$now_qa8" "$idx" >>qa8_spin/p/s.jsonl
done
printf '{"timestamp":"%s","type":"assistant","message":{"id":"qa8q","model":"claude-opus-5-6","usage":{"input_tokens":100,"output_tokens":10},"content":[]}}\n' "$now_qa8" >qa8_spin/q/s.jsonl
printf '{"timestamp":"%s","type":"assistant","message":{"id":"qa8r","model":"claude-opus-5-6","usage":{"input_tokens":100,"output_tokens":10},"content":[]}}\n' "$now_qa8" >qa8_spin/r/s.jsonl
printf '%s\n' '{"schema":1,"accounts":[{"id":"p","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":1}]},{"id":"q","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":5,"resets_at":"2099-01-01T00:00:00Z"},{"kind":"model","model":"claude-sonnet-5-6","used_percent":100,"resets_at":"2099-01-01T00:00:00Z"}]},{"id":"r","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":46,"resets_at":"2099-01-01T00:00:00Z"}]}]}' >qa8_spin_usage.json
XDG_CACHE_HOME="$root/qa8_spin_cache" BROUTE_USAGE_SNAPSHOT="$root/qa8_spin_usage.json" "$bin" spin-check --instance "p:claude:$root/qa8_spin/p" --instance "q:claude:$root/qa8_spin/q" --instance "r:claude:$root/qa8_spin/r" --session "$root/qa8_spin/p/s.jsonl" --json >qa8_f1_spin_cli
check_sql "json_array_length(readfile('qa8_f1_spin_cli'),'$.alerts')=1 AND json_extract(readfile('qa8_f1_spin_cli'),'$.alerts[0].recovery_detail')='switch_account -> q (95.0% headroom)'"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":802,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_spin_check\",\"arguments\":{\"session\":\"$root/qa8_spin/p/s.jsonl\"}}}" | XDG_CACHE_HOME="$root/qa8_spin_cache" BROUTE_USAGE_SNAPSHOT="$root/qa8_spin_usage.json" "$bin" mcp --instance "p:claude:$root/qa8_spin/p" --instance "q:claude:$root/qa8_spin/q" --instance "r:claude:$root/qa8_spin/r" >qa8_f1_spin_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa8_f1_spin_mcp_raw'),'$.result.content[0].text');" >qa8_f1_spin_mcp
check_sql "json_array_length(readfile('qa8_f1_spin_mcp'),'$.alerts')=1 AND json_extract(readfile('qa8_f1_spin_mcp'),'$.alerts[0].recovery_detail')='switch_account -> q (95.0% headroom)'"
checks=$((checks + 4))

# QA-8b. Astra 6.3 QA Audit Finding 2: cross-provider partial transcript coverage (Claude a with transcripts + Codex a empty dir, both with usage readings) keeps claude:a and codex:a isolated across quota/pick/plan/spin/MCP in BOTH instance orders.
mkdir -p qa8_f2/claude_a qa8_f2/codex_a
cp qa8_spin/p/s.jsonl qa8_f2/claude_a/s.jsonl
printf '%s\n' '{"schema":1,"collected_at":"2026-12-31T00:00:00Z","accounts":[{"id":"a","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":30,"resets_at":"2099-01-01T00:00:00Z"}]},{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":5,"resets_at":"2099-01-01T00:00:00Z"}]}]}' >qa8_f2_usage.json
for ord in cf xf; do
    mkdir -p "qa8_f2_cache_${ord}"
    if [ "$ord" = "cf" ]; then
        i1="a:claude:$root/qa8_f2/claude_a"
        i2="a:codex:$root/qa8_f2/codex_a"
    else
        i1="a:codex:$root/qa8_f2/codex_a"
        i2="a:claude:$root/qa8_f2/claude_a"
    fi
    XDG_CACHE_HOME="$root/qa8_f2_cache_${ord}" "$bin" quota --instance "$i1" --instance "$i2" --usage-snapshot qa8_f2_usage.json --json >"qa8_f2_q_${ord}"
    check_sql "json_array_length(readfile('qa8_f2_q_${ord}'),'$.accounts')=2 AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa8_f2_q_${ord}'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='codex:a')=95 AND (SELECT count(*) FROM json_each(readfile('qa8_f2_q_${ord}'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='claude:a')=1"
    XDG_CACHE_HOME="$root/qa8_f2_cache_${ord}" "$bin" pick --task fix --instance "$i1" --instance "$i2" --usage-snapshot qa8_f2_usage.json --json >"qa8_f2_pick_${ord}"
    check_sql "json_extract(readfile('qa8_f2_pick_${ord}'),'$.status')='ok' AND json_extract(readfile('qa8_f2_pick_${ord}'),'$.provider')='codex' AND json_extract(readfile('qa8_f2_pick_${ord}'),'$.shared_pool')='codex:a' AND json_extract(readfile('qa8_f2_pick_${ord}'),'$.quota_headroom_pct')=95"
    XDG_CACHE_HOME="$root/qa8_f2_cache_${ord}" "$bin" plan --tasks fix --instance "$i1" --instance "$i2" --usage-snapshot qa8_f2_usage.json --json >"qa8_f2_plan_${ord}"
    check_sql "json_extract(readfile('qa8_f2_plan_${ord}'),'$.assignments[0].builder.provider')='codex' AND json_extract(readfile('qa8_f2_plan_${ord}'),'$.assignments[0].builder.shared_pool')='codex:a' AND json_extract(readfile('qa8_f2_plan_${ord}'),'$.assignments[0].builder.headroom_pct')=95"
    XDG_CACHE_HOME="$root/qa8_f2_cache_${ord}" BROUTE_USAGE_SNAPSHOT="$root/qa8_f2_usage.json" "$bin" spin-check --instance "$i1" --instance "$i2" --json >"qa8_f2_spin_${ord}"
    check_sql "json_array_length(readfile('qa8_f2_spin_${ord}'),'$.alerts')=1 AND json_extract(readfile('qa8_f2_spin_${ord}'),'$.alerts[0].recovery_detail')='switch_account -> codex:a (95.0% headroom)'"
done
checks=$((checks + 8))

# QA-8c. Astra 6.3 QA Audit Finding 3: directory symlink & dangling symlink rejected by --session (CLI exit 2 + JSON error, MCP -32602), while file symlink works.
ln -s "$root/qa8_spin/p" "$root/qa8_dir_link"
ln -s "$root/qa8_missing_target.jsonl" "$root/qa8_dangling_link"
ln -s "$root/qa8_spin/p/s.jsonl" "$root/qa8_file_link.jsonl"
rc_dlink=0
"$bin" spin-check --session "$root/qa8_dir_link" --json >qa8_dlink_cli 2>qa8_dlink_err || rc_dlink=$?
[ "$rc_dlink" -eq 2 ] || { printf 'FAIL: dir symlink --session exited %s (expected 2)\n' "$rc_dlink" >&2; exit 1; }
check_sql "json_extract(readfile('qa8_dlink_cli'),'$.code')=2 AND instr(json_extract(readfile('qa8_dlink_cli'),'$.error'),'directory')>0"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":803,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_spin_check\",\"arguments\":{\"session\":\"$root/qa8_dir_link\"}}}" | "$bin" mcp >qa8_dlink_mcp
check_sql "json_extract(readfile('qa8_dlink_mcp'),'$.error.code')=-32602"
rc_dang=0
"$bin" spin-check --session "$root/qa8_dangling_link" --json >qa8_dang_cli 2>qa8_dang_err || rc_dang=$?
[ "$rc_dang" -eq 2 ] || { printf 'FAIL: dangling symlink --session exited %s (expected 2)\n' "$rc_dang" >&2; exit 1; }
check_sql "json_extract(readfile('qa8_dang_cli'),'$.code')=2"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":804,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_spin_check\",\"arguments\":{\"session\":\"$root/qa8_dangling_link\"}}}" | "$bin" mcp >qa8_dang_mcp
check_sql "json_extract(readfile('qa8_dang_mcp'),'$.error.code')=-32602"
"$bin" spin-check --instance "p:claude:$root/qa8_spin/p" --session "$root/qa8_file_link.jsonl" --json >qa8_flink_cli
check_sql "json_extract(readfile('qa8_flink_cli'),'$.files_scanned')=1 AND json_array_length(readfile('qa8_flink_cli'),'$.alerts')=1 AND json_extract(readfile('qa8_flink_cli'),'$.alerts[0].instance_id')='p'"
checks=$((checks + 5))

# QA-8d. Astra 6.3 QA Audit Finding 4: schema-4 cache missing last_any_429_ns cleanly rescans on upgrade so rate-limited q (92%) is excluded in favor of r (54%).
mkdir -p qa8_f4/p qa8_f4/q qa8_f4/r qa8_f4_cache/broute
cp qa8_spin/p/s.jsonl qa8_f4/p/s.jsonl
printf '{"timestamp":"%s","type":"system","subtype":"api_error","error":"429 rate_limit_error"}\n' "$now_qa8" >qa8_f4/q/q.jsonl
printf '{"timestamp":"%s","type":"assistant","message":{"id":"qa8f4_r","model":"claude-opus-5-6","usage":{"input_tokens":100,"output_tokens":10},"content":[]}}\n' "$now_qa8" >qa8_f4/r/r.jsonl
printf '%s\n' '{"schema":1,"accounts":[{"id":"p","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":1}]},{"id":"q","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":8}]},{"id":"r","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":46}]}]}' >qa8_f4_usage.json
q_mtime_s4=$(stat -f '%m' "$root/qa8_f4/q/q.jsonl" 2>/dev/null || stat -c '%Y' "$root/qa8_f4/q/q.jsonl")
q_size_s4=$(wc -c < "$root/qa8_f4/q/q.jsonl" | tr -d ' ')
now_ns_s4="${q_mtime_s4}000000000"
printf '{"schema_version":4,"window_hours":5,"weekly_days":7,"saved_at_ns":%s,"files":[{"path":"%s/qa8_f4/q/q.jsonl","instance_id":"q","provider":"claude","mtime_sec":%s,"size_bytes":%s,"byte_offset":%s,"last_ts_ns":%s,"codex_has_turn_records":false,"codex_cum_in":0,"codex_cum_cached":0,"codex_cum_out":0,"saw_any_usage":false}]}\n' "$now_ns_s4" "$root" "$q_mtime_s4" "$q_size_s4" "$q_size_s4" "$now_ns_s4" >qa8_f4_cache/broute/quota-cache.json
XDG_CACHE_HOME="$root/qa8_f4_cache" BROUTE_USAGE_SNAPSHOT="$root/qa8_f4_usage.json" "$bin" spin-check --instance "p:claude:$root/qa8_f4/p" --instance "q:claude:$root/qa8_f4/q" --instance "r:claude:$root/qa8_f4/r" --session "$root/qa8_f4/p/s.jsonl" --json >qa8_f4_cli
check_sql "json_array_length(readfile('qa8_f4_cli'),'$.alerts')=1 AND json_extract(readfile('qa8_f4_cli'),'$.alerts[0].recovery_detail')='switch_account -> r (54.0% headroom)'"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":805,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_spin_check\",\"arguments\":{\"session\":\"$root/qa8_f4/p/s.jsonl\"}}}" | XDG_CACHE_HOME="$root/qa8_f4_cache" BROUTE_USAGE_SNAPSHOT="$root/qa8_f4_usage.json" "$bin" mcp --instance "p:claude:$root/qa8_f4/p" --instance "q:claude:$root/qa8_f4/q" --instance "r:claude:$root/qa8_f4/r" >qa8_f4_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa8_f4_mcp_raw'),'$.result.content[0].text');" >qa8_f4_mcp
check_sql "json_array_length(readfile('qa8_f4_mcp'),'$.alerts')=1 AND json_extract(readfile('qa8_f4_mcp'),'$.alerts[0].recovery_detail')='switch_account -> r (54.0% headroom)'"
checks=$((checks + 2))

# QA-9. Cold Astra 6.3 Stress Test #3: all 5 routing/spin fixes + all 6 CLI exit-code/validation alignments.
now_qa9=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# QA-9a. Fix 1: shared launcher per-model exhaustion (account_pool, shared_with, policy account_pools) in pick/plan/MCP.
printf '%s\n' '{"entries":[{"instance_id":"a","account_pool":"p","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":0,"cooldown_active":false,"resets_at":"2099-01-01T00:00:00Z"},{"instance_id":"b","account_pool":"p","provider":"codex","model":"gpt-6.2-sol","quota_source":"snapshot","headroom_pct":95,"resets_at":"2099-01-01T00:00:00Z"}]}' >qa9_p.json
"$bin" pick --task fix --quota-json qa9_p.json --json >qa9_f1_pick
check_sql "json_extract(readfile('qa9_f1_pick'),'$.status')='ok' AND json_extract(readfile('qa9_f1_pick'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa9_f1_pick'),'$.shared_pool')='p' AND json_extract(readfile('qa9_f1_pick'),'$.quota_headroom_pct')=95"
"$bin" plan --tasks fix --quota-json qa9_p.json --json >qa9_f1_plan
check_sql "json_extract(readfile('qa9_f1_plan'),'$.assignments[0].builder.model')='gpt-6.2-sol' AND json_extract(readfile('qa9_f1_plan'),'$.assignments[0].builder.headroom_pct')=95"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":901,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"quota_json\":\"$root/qa9_p.json\"}}}" | "$bin" mcp >qa9_f1_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa9_f1_mcp_raw'),'$.result.content[0].text');" >qa9_f1_mcp
check_sql "json_extract(readfile('qa9_f1_mcp'),'$.status')='ok' AND json_extract(readfile('qa9_f1_mcp'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa9_f1_mcp'),'$.quota_headroom_pct')=95"
printf '%s\n' '{"entries":[{"instance_id":"a","provider":"codex","model":"gpt-6.3-astra","quota_source":"snapshot","headroom_pct":0,"cooldown_active":false,"resets_at":"2099-01-01T00:00:00Z"},{"instance_id":"b","provider":"codex","model":"gpt-6.2-sol","quota_source":"snapshot","headroom_pct":95,"resets_at":"2099-01-01T00:00:00Z"}]}' >qa9_p_bare.json
printf '%s\n' "{\"instances\":[{\"id\":\"a\",\"provider\":\"codex\",\"dir\":\"$root/qa9_a_dir\"},{\"id\":\"b\",\"provider\":\"codex\",\"dir\":\"\",\"shared_with\":\"a\"}]}" >qa9_sw_insts.json
printf '%s\n' '{"account_pools":{"a":"p","b":"p"}}' >qa9_pol_pool.json
"$bin" pick --task fix --instances qa9_sw_insts.json --quota-json qa9_p_bare.json --json >qa9_f1_sw
check_sql "json_extract(readfile('qa9_f1_sw'),'$.status')='ok' AND json_extract(readfile('qa9_f1_sw'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa9_f1_sw'),'$.quota_headroom_pct')=95"
"$bin" pick --task fix --policy qa9_pol_pool.json --quota-json qa9_p_bare.json --json >qa9_f1_pol
check_sql "json_extract(readfile('qa9_f1_pol'),'$.status')='ok' AND json_extract(readfile('qa9_f1_pol'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa9_f1_pol'),'$.quota_headroom_pct')=95"
checks=$((checks + 5))

# QA-9b. Fix 2: quota export preserves exhausted Astra model window when transcript only has Sol, and replay picks Sol at 95%.
mkdir -p qa9_f2/a
printf '{"timestamp":"%s","type":"token_usage_record","payload":{"model":"gpt-6.2-sol","usage":{"input_tokens":400}}}\n' "$now_qa9" >qa9_f2/a/s.jsonl
printf '%s\n' '{"schema":1,"collected_at":"2026-12-31T00:00:00Z","accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"model","model":"gpt-6.3-astra","used_percent":100,"resets_at":"2099-01-01T00:00:00Z"},{"kind":"model","model":"gpt-6.2-sol","used_percent":5,"resets_at":"2099-01-01T00:00:00Z"}]}]}' >qa9_f2_m.json
"$bin" quota --no-cache --instance "a:codex:$root/qa9_f2/a" --usage-snapshot qa9_f2_m.json --json >qa9_f2_exp.json
check_sql "json_array_length(readfile('qa9_f2_exp.json'),'$.accounts')=1 AND json_array_length(readfile('qa9_f2_exp.json'),'$.accounts[0].models')=2 AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa9_f2_exp.json'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='gpt-6.3-astra')=0 AND (SELECT json_extract(value,'$.headroom_pct') FROM json_each(readfile('qa9_f2_exp.json'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='gpt-6.2-sol')=95"
"$bin" pick --task fix --quota-json qa9_f2_exp.json --json >qa9_f2_replay_pick
check_sql "json_extract(readfile('qa9_f2_replay_pick'),'$.status')='ok' AND json_extract(readfile('qa9_f2_replay_pick'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa9_f2_replay_pick'),'$.quota_headroom_pct')=95"
checks=$((checks + 2))

# QA-9c. Fix 3: model-less 429 updates total_recent_429 and blocks q in quota, pick --live-quota, and plan --live-quota.
mkdir -p qa9_f3/q qa9_f3/r
printf '{"timestamp":"%s","type":"system","subtype":"api_error","error":"429 rate_limit_error"}\n' "$now_qa9" >qa9_f3/q/x.jsonl
printf '{"timestamp":"%s","type":"assistant","message":{"id":"qa9r1","model":"claude-opus-5-6","usage":{"input_tokens":100,"output_tokens":20},"content":[]}}\n' "$now_qa9" >qa9_f3/r/y.jsonl
printf '%s\n' '{"schema":1,"collected_at":"2026-12-31T00:00:00Z","accounts":[{"id":"q","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":8,"resets_at":"2099-01-01T00:00:00Z"}]},{"id":"r","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":46,"resets_at":"2099-01-01T00:00:00Z"}]}]}' >qa9_f3_u.json
"$bin" quota --no-cache --instance "q:claude:$root/qa9_f3/q" --instance "r:claude:$root/qa9_f3/r" --usage-snapshot qa9_f3_u.json --json >qa9_f3_q
check_sql "json_extract(readfile('qa9_f3_q'),'$.total_recent_429')=1 AND (SELECT json_extract(value,'$.status') FROM json_each(readfile('qa9_f3_q'),'$.accounts') WHERE json_extract(value,'$.shared_pool')='q')='blocked'"
"$bin" pick --task 'build multi-file auth architecture' --live-quota --instance "q:claude:$root/qa9_f3/q" --instance "r:claude:$root/qa9_f3/r" --usage-snapshot qa9_f3_u.json --json >qa9_f3_pick
check_sql "json_extract(readfile('qa9_f3_pick'),'$.status')='ok' AND json_extract(readfile('qa9_f3_pick'),'$.instance_id')='r' AND json_extract(readfile('qa9_f3_pick'),'$.quota_headroom_pct')=54"
"$bin" plan --tasks 'build multi-file auth architecture' --live-quota --instance "q:claude:$root/qa9_f3/q" --instance "r:claude:$root/qa9_f3/r" --usage-snapshot qa9_f3_u.json --json >qa9_f3_plan
check_sql "json_extract(readfile('qa9_f3_plan'),'$.assignments[0].builder.instance_id')='r' AND json_extract(readfile('qa9_f3_plan'),'$.assignments[0].builder.headroom_pct')=54"
checks=$((checks + 3))

# QA-9d. Fix 4 & Fix 5: disabled launcher excluded from spin-check (CLI+MCP), and 2x vs 3x 429 counted exactly once per event.
mkdir -p qa9_f45/p qa9_f45/q qa9_f45/r
printf '{"timestamp":"%s","type":"system","subtype":"api_error","error":"429 rate_limit_error"}\n' "$now_qa9" >qa9_f45/two.jsonl
printf '{"timestamp":"%s","type":"system","subtype":"api_error","error":"429 rate_limit_error"}\n' "$now_qa9" >>qa9_f45/two.jsonl
cp qa9_f45/two.jsonl qa9_f45/p/s.jsonl
printf '{"timestamp":"%s","type":"system","subtype":"api_error","error":"429 rate_limit_error"}\n' "$now_qa9" >>qa9_f45/p/s.jsonl
printf '%s\n' "{\"instances\":[{\"id\":\"p\",\"provider\":\"claude\",\"dir\":\"$root/qa9_f45/p\",\"enabled\":true},{\"id\":\"q\",\"provider\":\"claude\",\"dir\":\"$root/qa9_f45/q\",\"enabled\":false},{\"id\":\"r\",\"provider\":\"claude\",\"dir\":\"$root/qa9_f45/r\",\"enabled\":true}]}" >qa9_f45_i.json
printf '%s\n' '{"schema":1,"accounts":[{"id":"p","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":1}]},{"id":"q","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":8}]},{"id":"ghost","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":2}]},{"id":"r","provider":"claude","status":"ok","windows":[{"kind":"session","used_percent":46}]}]}' >qa9_f45_u.json
"$bin" spin-check --session qa9_f45/two.jsonl --json >qa9_f5_two
check_sql "json_array_length(readfile('qa9_f5_two'),'$.alerts')=0"
BROUTE_USAGE_SNAPSHOT="$root/qa9_f45_u.json" "$bin" spin-check --instances qa9_f45_i.json --session qa9_f45/p/s.jsonl --json >qa9_f4_cli
check_sql "json_array_length(readfile('qa9_f4_cli'),'$.alerts')=1 AND json_extract(readfile('qa9_f4_cli'),'$.alerts[0].metric')=3 AND json_extract(readfile('qa9_f4_cli'),'$.alerts[0].signature')='quota:3x_429' AND json_extract(readfile('qa9_f4_cli'),'$.alerts[0].recovery_detail')='switch_account -> r (54.0% headroom)'"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":904,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_spin_check\",\"arguments\":{\"session\":\"$root/qa9_f45/p/s.jsonl\"}}}" | BROUTE_USAGE_SNAPSHOT="$root/qa9_f45_u.json" "$bin" mcp --instances qa9_f45_i.json >qa9_f4_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa9_f4_mcp_raw'),'$.result.content[0].text');" >qa9_f4_mcp
check_sql "json_array_length(readfile('qa9_f4_mcp'),'$.alerts')=1 AND json_extract(readfile('qa9_f4_mcp'),'$.alerts[0].metric')=3 AND json_extract(readfile('qa9_f4_mcp'),'$.alerts[0].recovery_detail')='switch_account -> r (54.0% headroom)'"
checks=$((checks + 3))

# QA-9e. Fix 6: all 6 CLI exit-code/validation alignments.
printf '%s\n' '{not valid json' >qa9_bad.json
assert_exit() {
    want="$1"; shift
    got=0; "$@" >qa9_cmd_out 2>qa9_cmd_err || got=$?
    [ "$got" -eq "$want" ] || { printf 'FAIL: expected exit %s, got %s for: %s\n' "$want" "$got" "$*" >&2; cat qa9_cmd_err >&2; exit 1; }
}
assert_exit 1 "$bin" plan --file qa9_bad.json --json
assert_exit 1 "$bin" pick --task fix --session qa9_bad.json --json
assert_exit 2 "$bin" quota --instance z --json
assert_exit 2 "$bin" pick --task fix --live-quota --quota-json qa9_p.json --json
assert_exit 2 "$bin" plan --tasks fix --live-quota --quota-json qa9_p.json --json
assert_exit 1 "$bin" pick --task fix --usage-snapshot qa9_bad.json --json
assert_exit 1 "$bin" plan --tasks fix --usage-snapshot qa9_bad.json --json
assert_exit 1 "$bin" quota --no-cache --usage-snapshot qa9_bad.json --json
checks=$((checks + 8))

# QA-10. Astra 6.3 QA Audit P1 (malformed snapshot window isolation) & P2 (JSONL full-line validation).
mkdir -p qa10_p1/a_logs
printf '{"timestamp":"%s","type":"token_usage_record","payload":{"model":"gpt-6.2-sol","usage":{"input_tokens":400}}}\n' "$now_qa9" >qa10_p1/a_logs/s.jsonl
printf '%s\n' '{"schema":1,"collected_at":"2026-12-31T00:00:00Z","accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"model","model":"gpt-6.3-astra","used_percent":100,"resets_at":"2099-01-01T00:00:00Z"},{"kind":"model","model":"gpt-6.2-sol","used_percent":5,"resets_at":"2099-01-01T00:00:00Z"},{"window":"extra","used_percent":"oops"}]}]}' >qa10_p1/u.json

"$bin" quota --no-cache --instance "a:codex:$root/qa10_p1/a_logs" --usage-snapshot qa10_p1/u.json --json >qa10_p1_quota
check_sql "json_array_length(readfile('qa10_p1_quota'),'$.accounts[0].models')=2 AND (SELECT count(*) FROM json_each(readfile('qa10_p1_quota'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='gpt-6.3-astra' AND json_extract(value,'$.headroom_pct')=0 AND json_extract(value,'$.status')='blocked')=1 AND (SELECT count(*) FROM json_each(readfile('qa10_p1_quota'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='gpt-6.2-sol' AND json_extract(value,'$.headroom_pct')=95 AND json_extract(value,'$.status')='ok')=1"
"$bin" pick --task "fix bug" --live-quota --instance "a:codex:$root/qa10_p1/a_logs" --usage-snapshot qa10_p1/u.json --json >qa10_p1_pick
check_sql "json_extract(readfile('qa10_p1_pick'),'$.status')='ok' AND json_extract(readfile('qa10_p1_pick'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa10_p1_pick'),'$.quota_headroom_pct')=95"
"$bin" plan --tasks "fix bug" --live-quota --instance "a:codex:$root/qa10_p1/a_logs" --usage-snapshot qa10_p1/u.json --json >qa10_p1_plan
check_sql "json_extract(readfile('qa10_p1_plan'),'$.assignments[0].builder.model')='gpt-6.2-sol' AND json_extract(readfile('qa10_p1_plan'),'$.assignments[0].builder.headroom_pct')=95"

printf '%s\n' '{"jsonrpc":"2.0","id":1001,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa10_p1/u.json" "$bin" mcp --instance "a:codex:$root/qa10_p1/a_logs" >qa10_p1_mcp_q_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa10_p1_mcp_q_raw'),'$.result.content[0].text');" >qa10_p1_mcp_q
check_sql "json_array_length(readfile('qa10_p1_mcp_q'),'$.accounts[0].models')=2 AND (SELECT count(*) FROM json_each(readfile('qa10_p1_mcp_q'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='gpt-6.3-astra' AND json_extract(value,'$.headroom_pct')=0 AND json_extract(value,'$.status')='blocked')=1 AND (SELECT count(*) FROM json_each(readfile('qa10_p1_mcp_q'),'$.accounts[0].models') WHERE json_extract(value,'$.model')='gpt-6.2-sol' AND json_extract(value,'$.headroom_pct')=95 AND json_extract(value,'$.status')='ok')=1"
printf '%s\n' '{"jsonrpc":"2.0","id":1002,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug","live_quota":true}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa10_p1/u.json" "$bin" mcp --instance "a:codex:$root/qa10_p1/a_logs" >qa10_p1_mcp_p_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa10_p1_mcp_p_raw'),'$.result.content[0].text');" >qa10_p1_mcp_p
check_sql "json_extract(readfile('qa10_p1_mcp_p'),'$.status')='ok' AND json_extract(readfile('qa10_p1_mcp_p'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa10_p1_mcp_p'),'$.quota_headroom_pct')=95"
printf '%s\n' '{"jsonrpc":"2.0","id":1003,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["fix bug"],"live_quota":true}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa10_p1/u.json" "$bin" mcp --instance "a:codex:$root/qa10_p1/a_logs" >qa10_p1_mcp_pl_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa10_p1_mcp_pl_raw'),'$.result.content[0].text');" >qa10_p1_mcp_pl
check_sql "json_extract(readfile('qa10_p1_mcp_pl'),'$.assignments[0].builder.model')='gpt-6.2-sol' AND json_extract(readfile('qa10_p1_mcp_pl'),'$.assignments[0].builder.headroom_pct')=95"

mkdir -p qa10_p2
printf '%s\n' '{"type":"custom-title"' >qa10_p2/trunc.jsonl
printf '%s\n' '{"type":"assistant"} trailing junk' >qa10_p2/junk.jsonl
printf '{"type":"custom-title","title":"ok"}\n{"type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","content":[]}}\n' >qa10_p2/valid.jsonl
assert_exit 1 "$bin" pick --task fix --session qa10_p2/trunc.jsonl --json
assert_exit 1 "$bin" pick --task fix --session qa10_p2/junk.jsonl --json
assert_exit 0 "$bin" pick --task fix --session qa10_p2/valid.jsonl --json
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1011,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"session\":\"$root/qa10_p2/trunc.jsonl\"}}}" | "$bin" mcp >qa10_p2_mcp_trunc
check_sql "json_extract(readfile('qa10_p2_mcp_trunc'),'$.error.code')=-32602"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1012,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"session\":\"$root/qa10_p2/junk.jsonl\"}}}" | "$bin" mcp >qa10_p2_mcp_junk
check_sql "json_extract(readfile('qa10_p2_mcp_junk'),'$.error.code')=-32602"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1013,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix\",\"session\":\"$root/qa10_p2/valid.jsonl\"}}}" | "$bin" mcp >qa10_p2_mcp_valid
check_sql "json_extract(readfile('qa10_p2_mcp_valid'),'$.error') IS NULL AND json_extract(readfile('qa10_p2_mcp_valid'),'$.result.isError')=0"
checks=$((checks + 12))

# QA-11. Cold Astra 6.3 Stress Test #4 (all 4 P1s + 3 P2s across CLI & live stdio MCP).
# P1 #1: exporting and replaying --quota-json preserves account-wide session exhaustion while isolating model-specific exhaustion.
mkdir -p qa11_p1/a_logs
printf '%s\n' '{"schema":1,"accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":100}]}]}' >qa11_p1/u_acct.json
printf '%s\n' '{"schema":1,"accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":5},{"kind":"model","model":"gpt-6.3-astra","used_percent":100}]}]}' >qa11_p1/u_model.json

"$bin" quota --no-cache --instance "a:codex:$root/qa11_p1/a_logs" --usage-snapshot qa11_p1/u_acct.json --out qa11_p1/q_acct.json --json >qa11_p1_q_acct
"$bin" pick --task "fix bug" --quota-json qa11_p1/q_acct.json --json >qa11_p1_pick_acct
"$bin" plan --tasks "fix bug" --quota-json qa11_p1/q_acct.json --json >qa11_p1_plan_acct
check_sql "json_extract(readfile('qa11_p1_q_acct'),'$.accounts[0].account_exhausted')=1 AND json_extract(readfile('qa11_p1_pick_acct'),'$.status')='unavailable' AND json_extract(readfile('qa11_p1_pick_acct'),'$.model')='' AND json_extract(readfile('qa11_p1_plan_acct'),'$.assignments[0].builder.model')=''"
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1101,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix bug\",\"quota_json\":\"$root/qa11_p1/q_acct.json\"}}}" | "$bin" mcp >qa11_p1_mcp_p_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa11_p1_mcp_p_raw'),'$.result.content[0].text');" >qa11_p1_mcp_p
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1102,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"fix bug\"],\"quota_json\":\"$root/qa11_p1/q_acct.json\"}}}" | "$bin" mcp >qa11_p1_mcp_pl_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa11_p1_mcp_pl_raw'),'$.result.content[0].text');" >qa11_p1_mcp_pl
check_sql "json_extract(readfile('qa11_p1_mcp_p'),'$.status')='unavailable' AND json_extract(readfile('qa11_p1_mcp_p'),'$.model')='' AND json_extract(readfile('qa11_p1_mcp_pl'),'$.assignments[0].builder.model')=''"

"$bin" quota --no-cache --instance "a:codex:$root/qa11_p1/a_logs" --usage-snapshot qa11_p1/u_model.json --out qa11_p1/q_model.json --json >qa11_p1_q_model
"$bin" pick --task "fix bug" --quota-json qa11_p1/q_model.json --json >qa11_p1_pick_model
"$bin" plan --tasks "fix bug" --quota-json qa11_p1/q_model.json --json >qa11_p1_plan_model
check_sql "json_extract(readfile('qa11_p1_pick_model'),'$.status')='ok' AND json_extract(readfile('qa11_p1_pick_model'),'$.model')='gpt-6.2-sol' AND json_extract(readfile('qa11_p1_pick_model'),'$.quota_headroom_pct')=95 AND json_extract(readfile('qa11_p1_plan_model'),'$.assignments[0].builder.model')='gpt-6.2-sol' AND json_extract(readfile('qa11_p1_plan_model'),'$.assignments[0].builder.headroom_pct')=95"
checks=$((checks + 6))

# P1 #2: shared physical transcript dir deduplication (shared_with AND symlinked alias) across quota, learn, spin-check & MCP.
mkdir -p qa11_p2/dup
ln -s "$root/qa11_p2/dup" qa11_p2/dup_link
printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":100,"output_tokens":10},"content":[]}}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"HTTP 429 Too Many Requests"}\n' "$now_qa9" "$now_qa9" >qa11_p2/dup/s.jsonl
printf '{"instances":[{"id":"d","provider":"claude","dir":"%s/qa11_p2/dup","enabled":true},{"id":"d-fenced","provider":"claude","dir":"%s/qa11_p2/dup_link","enabled":true}]}\n' "$root" "$root" >qa11_p2/insts.json
"$bin" quota --no-cache --instances qa11_p2/insts.json --json >qa11_p2_q
"$bin" learn --instances qa11_p2/insts.json --json >qa11_p2_l
"$bin" pick --task "fix bug" --live-quota --no-quota-cache --instances qa11_p2/insts.json --json >qa11_p2_p
check_sql "json_extract(readfile('qa11_p2_q'),'$.files_scanned')=1 AND json_extract(readfile('qa11_p2_q'),'$.total_tokens_5h')=110 AND json_extract(readfile('qa11_p2_q'),'$.total_recent_429')=1 AND json_extract(readfile('qa11_p2_l'),'$.files_scanned')=1 AND json_extract(readfile('qa11_p2_l'),'$.sessions_parsed')=1 AND json_extract(readfile('qa11_p2_p'),'$.status')='unavailable'"
printf '{"timestamp":"%s","type":"system","subtype":"api_error","error":"rate_limit_error 429"}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"status: 429"}\n' "$now_qa9" "$now_qa9" >>qa11_p2/dup/s.jsonl
"$bin" spin-check --instances qa11_p2/insts.json --json >qa11_p2_s
printf '%s\n' '{"jsonrpc":"2.0","id":1121,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{}}}' | "$bin" mcp --instances qa11_p2/insts.json >qa11_p2_mcp_s_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa11_p2_mcp_s_raw'),'$.result.content[0].text');" >qa11_p2_mcp_s
check_sql "json_extract(readfile('qa11_p2_s'),'$.files_scanned')=1 AND json_array_length(readfile('qa11_p2_s'),'$.alerts')=1 AND json_extract(readfile('qa11_p2_mcp_s'),'$.files_scanned')=1 AND json_array_length(readfile('qa11_p2_mcp_s'),'$.alerts')=1"
checks=$((checks + 4))

# P1 #3: timestamp milliseconds .429Z never trigger fake 429s or cooldowns.
mkdir -p qa11_p3/fake qa11_p3/real
ts_base_qa11=$(printf '%s' "$now_qa9" | cut -c1-19)
ts_429_qa11="${ts_base_qa11}.429Z"
printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":500,"output_tokens":50},"content":[]}}\n' "$ts_429_qa11" >qa11_p3/fake/s.jsonl
for _k in 1 2 3; do
    printf '{"timestamp":"%s","type":"system","subtype":"api_error","error":"request timeout"}\n' "$ts_429_qa11" >>qa11_p3/fake/s.jsonl
done
"$bin" quota --no-cache --instance "c:claude:$root/qa11_p3/fake" --json >qa11_p3_qf
"$bin" spin-check --instance "c:claude:$root/qa11_p3/fake" --json >qa11_p3_sf
check_sql "json_extract(readfile('qa11_p3_qf'),'$.total_recent_429')=0 AND json_extract(readfile('qa11_p3_qf'),'$.accounts[0].models[0].cooldown_active')=0 AND json_array_length(readfile('qa11_p3_sf'),'$.alerts')=0"
printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":500,"output_tokens":50},"content":[]}}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"rate_limit_error 429"}\n{"timestamp":"%s","type":"system","subtype":"api_error","status":429,"error":"Too many requests"}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"HTTP 429"}\n' "$ts_429_qa11" "$ts_429_qa11" "$ts_429_qa11" "$ts_429_qa11" >qa11_p3/real/s.jsonl
"$bin" quota --no-cache --instance "c:claude:$root/qa11_p3/real" --json >qa11_p3_qr
"$bin" spin-check --instance "c:claude:$root/qa11_p3/real" --json >qa11_p3_sr
check_sql "json_extract(readfile('qa11_p3_qr'),'$.total_recent_429')=3 AND json_extract(readfile('qa11_p3_qr'),'$.accounts[0].models[0].cooldown_active')=1 AND json_array_length(readfile('qa11_p3_sr'),'$.alerts')=1 AND json_extract(readfile('qa11_p3_sr'),'$.alerts[0].spin_mode')='quota_backoff'"
checks=$((checks + 4))

# P1 #4: spin-check escalate_model skips disabled or exhausted Codex and suggests claude-sonnet-5-6 (CLI & MCP).
mkdir -p qa11_p4/claude qa11_p4/codex
printf '{"timestamp":"%s","type":"user","message":{"role":"user","content":"Fix parser bug"}}\n' "$now_qa9" >qa11_p4/claude/s.jsonl
for k in 1 2 3 4 5; do
    printf '{"timestamp":"%s","type":"assistant","message":{"id":"m_%s","model":"claude-opus-5-6","usage":{"input_tokens":300,"output_tokens":50},"content":[{"type":"tool_use","id":"tu_%s","name":"Bash","input":{"command":"pytest -q"}}]}}\n{"timestamp":"%s","type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"tu_%s","is_error":true,"content":"AssertionError: boom"}]}}\n' "$now_qa9" "$k" "$k" "$now_qa9" "$k" >>qa11_p4/claude/s.jsonl
done
printf '{"instances":[{"id":"c","provider":"claude","dir":"%s/qa11_p4/claude","enabled":true},{"id":"x","provider":"codex","dir":"%s/qa11_p4/codex","enabled":false}]}\n' "$root" "$root" >qa11_p4/dis.json
printf '{"instances":[{"id":"c","provider":"claude","dir":"%s/qa11_p4/claude","enabled":true},{"id":"x","provider":"codex","dir":"%s/qa11_p4/codex","enabled":true}]}\n' "$root" "$root" >qa11_p4/both.json
printf '%s\n' '{"schema":1,"accounts":[{"id":"x","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":100}]}]}' >qa11_p4/u_x100.json
"$bin" spin-check --instances qa11_p4/dis.json --json >qa11_p4_dis
"$bin" spin-check --instances qa11_p4/both.json --usage-snapshot qa11_p4/u_x100.json --json >qa11_p4_exh
printf '%s\n' '{"jsonrpc":"2.0","id":1141,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{}}}' | "$bin" mcp --instances qa11_p4/dis.json >qa11_p4_mcp_dis_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa11_p4_mcp_dis_raw'),'$.result.content[0].text');" >qa11_p4_mcp_dis
printf '%s\n' '{"jsonrpc":"2.0","id":1142,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa11_p4/u_x100.json" "$bin" mcp --instances qa11_p4/both.json >qa11_p4_mcp_exh_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa11_p4_mcp_exh_raw'),'$.result.content[0].text');" >qa11_p4_mcp_exh
check_sql "json_extract(readfile('qa11_p4_dis'),'$.alerts[0].suggested_fallback')='claude-sonnet-5-6' AND json_extract(readfile('qa11_p4_exh'),'$.alerts[0].suggested_fallback')='claude-sonnet-5-6' AND json_extract(readfile('qa11_p4_mcp_dis'),'$.alerts[0].suggested_fallback')='claude-sonnet-5-6' AND json_extract(readfile('qa11_p4_mcp_exh'),'$.alerts[0].suggested_fallback')='claude-sonnet-5-6'"
checks=$((checks + 4))

# P2 #1: sibling model at 99% or 100% never drags down Astra (95%) in plan, pick, quota (CLI & MCP).
mkdir -p qa11_p21/a_logs
printf '%s\n' '{"schema":1,"accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":5},{"kind":"model","model":"gpt-6.2-sol","used_percent":99}]}]}' >qa11_p21/u99.json
"$bin" pick --task "fix bug" --instance "a:codex:$root/qa11_p21/a_logs" --usage-snapshot qa11_p21/u99.json --json >qa11_p21_pick
"$bin" plan --tasks "fix bug" --instance "a:codex:$root/qa11_p21/a_logs" --usage-snapshot qa11_p21/u99.json --json >qa11_p21_plan
printf '%s\n' '{"jsonrpc":"2.0","id":1211,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["fix bug"]}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa11_p21/u99.json" "$bin" mcp --instance "a:codex:$root/qa11_p21/a_logs" >qa11_p21_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa11_p21_mcp_raw'),'$.result.content[0].text');" >qa11_p21_mcp
check_sql "json_extract(readfile('qa11_p21_pick'),'$.model')='gpt-6.3-astra' AND json_extract(readfile('qa11_p21_pick'),'$.quota_headroom_pct')=95 AND json_extract(readfile('qa11_p21_plan'),'$.assignments[0].builder.model')='gpt-6.3-astra' AND json_extract(readfile('qa11_p21_plan'),'$.assignments[0].builder.headroom_pct')=95 AND json_extract(readfile('qa11_p21_plan'),'$.assignments[0].builder.risk')='green' AND json_extract(readfile('qa11_p21_mcp'),'$.assignments[0].builder.headroom_pct')=95"
checks=$((checks + 3))

# P2 #2: snapshot used_percent 99.996 remains eligible (only >= 100.0 is exhausted).
mkdir -p qa11_p22/a_logs
printf '%s\n' '{"schema":1,"accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":99.996}]}]}' >qa11_p22/u99996.json
"$bin" pick --task "fix bug" --instance "a:codex:$root/qa11_p22/a_logs" --usage-snapshot qa11_p22/u99996.json --json >qa11_p22_pick
printf '%s\n' '{"jsonrpc":"2.0","id":1221,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug"}}}' | BROUTE_USAGE_SNAPSHOT="$root/qa11_p22/u99996.json" "$bin" mcp --instance "a:codex:$root/qa11_p22/a_logs" >qa11_p22_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa11_p22_mcp_raw'),'$.result.content[0].text');" >qa11_p22_mcp
check_sql "json_extract(readfile('qa11_p22_pick'),'$.status')='ok' AND json_extract(readfile('qa11_p22_pick'),'$.model')='gpt-6.3-astra' AND json_extract(readfile('qa11_p22_mcp'),'$.status')='ok' AND json_extract(readfile('qa11_p22_mcp'),'$.model')='gpt-6.3-astra'"
checks=$((checks + 2))

# P2 #3: explicit malformed --session fails in spin-check (CLI exit 1 & MCP -32602), plus CLI flag conflicts exit 2.
mkdir -p qa11_p23
printf '%s\n' '{"a":bad}' >qa11_p23/bad.jsonl
assert_exit 1 "$bin" spin-check --session qa11_p23/bad.jsonl --json
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1231,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_spin_check\",\"arguments\":{\"session\":\"$root/qa11_p23/bad.jsonl\"}}}" | "$bin" mcp >qa11_p23_mcp_bad
check_sql "json_extract(readfile('qa11_p23_mcp_bad'),'$.error.code')=-32602"
assert_exit 2 "$bin" quota --cache qa11_p23/c.json --no-cache --json
assert_exit 2 "$bin" plan --tasks foo --task bar --json
checks=$((checks + 4))

# QA-12. Astra 6.3 QA Audit of 5eae2088 (all 3 P1 regressions across CLI & live stdio MCP).
# QA-12a (P1 #1): Claude api_error with object error, sentence-period "HTTP 429.", and integer error:429 + .429Z/429ms controls.
mkdir -p qa12_p1/real qa12_p1/ctrl
now_qa12=$(date -u +%Y-%m-%dT%H:%M:%SZ)
ts_base_qa12=$(printf '%s' "$now_qa12" | cut -c1-19)
ts_429_qa12="${ts_base_qa12}.429Z"
printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":500,"output_tokens":50},"content":[]}}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":{"type":"rate_limit_error","message":"Please retry later"}}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"HTTP 429. Retry later."}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":429}\n' "$ts_429_qa12" "$ts_429_qa12" "$ts_429_qa12" "$ts_429_qa12" >qa12_p1/real/s.jsonl
"$bin" quota --no-cache --instance "c:claude:$root/qa12_p1/real" --json >qa12_p1_qr
"$bin" spin-check --instance "c:claude:$root/qa12_p1/real" --json >qa12_p1_sr
"$bin" pick --task "fix bug" --live-quota --no-quota-cache --instance "c:claude:$root/qa12_p1/real" --json >qa12_p1_pr
check_sql "json_extract(readfile('qa12_p1_qr'),'$.total_recent_429')=3 AND json_extract(readfile('qa12_p1_qr'),'$.accounts[0].models[0].cooldown_active')=1 AND json_array_length(readfile('qa12_p1_sr'),'$.alerts')=1 AND json_extract(readfile('qa12_p1_sr'),'$.alerts[0].spin_mode')='quota_backoff' AND json_extract(readfile('qa12_p1_sr'),'$.alerts[0].metric')=3 AND json_extract(readfile('qa12_p1_pr'),'$.status')='unavailable'"
printf '%s\n' '{"jsonrpc":"2.0","id":1201,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' | "$bin" mcp --instance "c:claude:$root/qa12_p1/real" >qa12_p1_mcp_q_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa12_p1_mcp_q_raw'),'$.result.content[0].text');" >qa12_p1_mcp_q
printf '%s\n' '{"jsonrpc":"2.0","id":1202,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{}}}' | "$bin" mcp --instance "c:claude:$root/qa12_p1/real" >qa12_p1_mcp_s_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa12_p1_mcp_s_raw'),'$.result.content[0].text');" >qa12_p1_mcp_s
printf '%s\n' '{"jsonrpc":"2.0","id":1203,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug","live_quota":true}}}' | "$bin" mcp --instance "c:claude:$root/qa12_p1/real" >qa12_p1_mcp_p_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa12_p1_mcp_p_raw'),'$.result.content[0].text');" >qa12_p1_mcp_p
check_sql "json_extract(readfile('qa12_p1_mcp_q'),'$.total_recent_429')=3 AND json_array_length(readfile('qa12_p1_mcp_s'),'$.alerts')=1 AND json_extract(readfile('qa12_p1_mcp_s'),'$.alerts[0].metric')=3 AND json_extract(readfile('qa12_p1_mcp_p'),'$.status')='unavailable'"

printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":500,"output_tokens":50},"content":[]}}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"timed out after 429ms"}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":{"type":"timeout_error","message":"latency 429.5ms at .429Z"}}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"port 1429 refused"}\n' "$ts_429_qa12" "$ts_429_qa12" "$ts_429_qa12" "$ts_429_qa12" >qa12_p1/ctrl/s.jsonl
"$bin" quota --no-cache --instance "c:claude:$root/qa12_p1/ctrl" --json >qa12_p1_qc
"$bin" spin-check --instance "c:claude:$root/qa12_p1/ctrl" --json >qa12_p1_sc
"$bin" pick --task "fix bug" --live-quota --no-quota-cache --instance "c:claude:$root/qa12_p1/ctrl" --json >qa12_p1_pc
check_sql "json_extract(readfile('qa12_p1_qc'),'$.total_recent_429')=0 AND json_array_length(readfile('qa12_p1_sc'),'$.alerts')=0 AND json_extract(readfile('qa12_p1_pc'),'$.status')!='unavailable' AND json_extract(readfile('qa12_p1_pc'),'$.model')='claude-opus-5-6'"
checks=$((checks + 6))

# QA-12b (P1 #2): tied 100%-exhausted session (+3s) + week (+1h) keeps +1h across --out / --quota-json replay after +3s expires.
mkdir -p qa12_p2/a_logs
ts_p3_qa12=$(sqlite3 -init /dev/null :memory: "SELECT strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '+3 seconds');")
ts_p1h_qa12=$(sqlite3 -init /dev/null :memory: "SELECT strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '+1 hour');")
printf '{"schema":1,"accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":100,"resets_at":"%s"},{"kind":"week","used_percent":100,"resets_at":"%s"}]}]}\n' "$ts_p3_qa12" "$ts_p1h_qa12" >qa12_p2/u.json
"$bin" quota --no-cache --instance "a:codex:$root/qa12_p2/a_logs" --usage-snapshot qa12_p2/u.json --out qa12_p2/q.json --json >qa12_p2_q
check_sql "json_extract(readfile('qa12_p2_q'),'$.accounts[0].account_exhausted')=1 AND json_extract(readfile('qa12_p2_q'),'$.accounts[0].account_resets_at')='$ts_p1h_qa12'"
sleep 4
"$bin" pick --task "fix bug" --quota-json qa12_p2/q.json --json >qa12_p2_pick
"$bin" plan --tasks "fix bug" --quota-json qa12_p2/q.json --json >qa12_p2_plan
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1211,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix bug\",\"quota_json\":\"$root/qa12_p2/q.json\"}}}" | "$bin" mcp >qa12_p2_mcp_p_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa12_p2_mcp_p_raw'),'$.result.content[0].text');" >qa12_p2_mcp_p
printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1212,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"fix bug\"],\"quota_json\":\"$root/qa12_p2/q.json\"}}}" | "$bin" mcp >qa12_p2_mcp_pl_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa12_p2_mcp_pl_raw'),'$.result.content[0].text');" >qa12_p2_mcp_pl
check_sql "json_extract(readfile('qa12_p2_pick'),'$.status')='unavailable' AND json_extract(readfile('qa12_p2_pick'),'$.model')='' AND json_extract(readfile('qa12_p2_plan'),'$.assignments[0].builder.model')='' AND json_extract(readfile('qa12_p2_mcp_p'),'$.status')='unavailable' AND json_extract(readfile('qa12_p2_mcp_pl'),'$.assignments[0].builder.model')=''"
checks=$((checks + 5))

# QA-12c (P1 #3): symlinked launcher with custom account_pool="second" still receives physical-dir 429 cooldown while counting files/tokens/429s once.
mkdir -p qa12_p3/dup
ln -s "$root/qa12_p3/dup" qa12_p3/alias
now_qa12c=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":100,"output_tokens":10},"content":[]}}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"HTTP 429 Too Many Requests"}\n' "$now_qa12c" "$now_qa12c" >qa12_p3/dup/test.jsonl
printf '{"instances":[{"id":"c","provider":"claude","dir":"%s/qa12_p3/dup","enabled":true},{"id":"alias","provider":"claude","dir":"%s/qa12_p3/alias","enabled":true,"account_pool":"second"}]}\n' "$root" "$root" >qa12_p3/insts.json
"$bin" quota --no-cache --instances qa12_p3/insts.json --json >qa12_p3_q
"$bin" pick --task "fix bug" --live-quota --no-quota-cache --instances qa12_p3/insts.json --json >qa12_p3_p
"$bin" plan --tasks "fix bug" --live-quota --instances qa12_p3/insts.json --json >qa12_p3_pl
check_sql "json_extract(readfile('qa12_p3_q'),'$.files_scanned')=1 AND json_extract(readfile('qa12_p3_q'),'$.total_tokens_5h')=110 AND json_extract(readfile('qa12_p3_q'),'$.total_recent_429')=1 AND json_extract(readfile('qa12_p3_p'),'$.status')='unavailable' AND json_extract(readfile('qa12_p3_pl'),'$.assignments[0].builder.model')=''"
printf '%s\n' '{"jsonrpc":"2.0","id":1221,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' | "$bin" mcp --instances qa12_p3/insts.json >qa12_p3_mcp_q_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa12_p3_mcp_q_raw'),'$.result.content[0].text');" >qa12_p3_mcp_q
printf '%s\n' '{"jsonrpc":"2.0","id":1222,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug","live_quota":true}}}' | "$bin" mcp --instances qa12_p3/insts.json >qa12_p3_mcp_p_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa12_p3_mcp_p_raw'),'$.result.content[0].text');" >qa12_p3_mcp_p
check_sql "json_extract(readfile('qa12_p3_mcp_q'),'$.files_scanned')=1 AND json_extract(readfile('qa12_p3_mcp_q'),'$.total_tokens_5h')=110 AND json_extract(readfile('qa12_p3_mcp_q'),'$.total_recent_429')=1 AND json_extract(readfile('qa12_p3_mcp_p'),'$.status')='unavailable'"
checks=$((checks + 5))

# QA-13. Surgical P1 Fixes: order-independent --merge-quota tied exhausted resets + physical-dir (dev, inode) unification across pre-existing shared_with.
# QA-13a (P1 #1): --merge-quota week,short AND short,week with identical collected_at retain +1h after +3s expires (CLI & live stdio MCP).
mkdir -p qa13_p1/a_logs
ts_now_qa13=$(sqlite3 -init /dev/null :memory: "SELECT strftime('%Y-%m-%dT%H:%M:%SZ', 'now');")
ts_p3_qa13=$(sqlite3 -init /dev/null :memory: "SELECT strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '+3 seconds');")
ts_p1h_qa13=$(sqlite3 -init /dev/null :memory: "SELECT strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '+1 hour');")
printf '{"schema":1,"collected_at":"%s","accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"week","used_percent":100,"resets_at":"%s"}]}]}\n' "$ts_now_qa13" "$ts_p1h_qa13" >qa13_p1/u_week.json
printf '{"schema":1,"collected_at":"%s","accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":100,"resets_at":"%s"}]}]}\n' "$ts_now_qa13" "$ts_p3_qa13" >qa13_p1/u_short.json
"$bin" quota --no-cache --instance "a:codex:$root/qa13_p1/a_logs" --usage-snapshot qa13_p1/u_week.json --out qa13_p1/week.json --json >/dev/null
"$bin" quota --no-cache --instance "a:codex:$root/qa13_p1/a_logs" --usage-snapshot qa13_p1/u_short.json --out qa13_p1/short.json --json >/dev/null
"$bin" quota --merge-quota qa13_p1/week.json,qa13_p1/short.json --out qa13_p1/q_ws.json --json >qa13_p1_m_ws
"$bin" quota --merge-quota qa13_p1/short.json,qa13_p1/week.json --out qa13_p1/q_sw.json --json >qa13_p1_m_sw
check_sql "json_extract(readfile('qa13_p1_m_ws'),'$.accounts[0].account_resets_at')='$ts_p1h_qa13' AND json_extract(readfile('qa13_p1_m_sw'),'$.accounts[0].account_resets_at')='$ts_p1h_qa13'"
sleep 4
for ord in ws sw; do
    "$bin" pick --task "fix bug" --quota-json "qa13_p1/q_${ord}.json" --json >"qa13_p1_pick_${ord}"
    "$bin" plan --tasks "fix bug" --quota-json "qa13_p1/q_${ord}.json" --json >"qa13_p1_plan_${ord}"
    printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1311,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_pick\",\"arguments\":{\"task\":\"fix bug\",\"quota_json\":\"$root/qa13_p1/q_${ord}.json\"}}}" | "$bin" mcp >"qa13_p1_mcp_p_${ord}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa13_p1_mcp_p_${ord}_raw'),'$.result.content[0].text');" >"qa13_p1_mcp_p_${ord}"
    printf '%s\n' "{\"jsonrpc\":\"2.0\",\"id\":1312,\"method\":\"tools/call\",\"params\":{\"name\":\"broute_plan\",\"arguments\":{\"tasks\":[\"fix bug\"],\"quota_json\":\"$root/qa13_p1/q_${ord}.json\"}}}" | "$bin" mcp >"qa13_p1_mcp_pl_${ord}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa13_p1_mcp_pl_${ord}_raw'),'$.result.content[0].text');" >"qa13_p1_mcp_pl_${ord}"
    check_sql "json_extract(readfile('qa13_p1_pick_${ord}'),'$.status')='unavailable' AND json_extract(readfile('qa13_p1_pick_${ord}'),'$.model')='' AND json_extract(readfile('qa13_p1_plan_${ord}'),'$.assignments[0].builder.model')='' AND json_extract(readfile('qa13_p1_mcp_p_${ord}'),'$.status')='unavailable' AND json_extract(readfile('qa13_p1_mcp_pl_${ord}'),'$.assignments[0].builder.model')=''"
done
checks=$((checks + 6))

# QA-13b (P1 #2): physical-dir (dev, inode) unification across pre-existing shared_with + custom account_pool in both orders, symlink & literal, CLI & live stdio MCP.
mkdir -p qa13_p2/dup qa13_p2/one qa13_p2/two
ln -s "$root/qa13_p2/dup" qa13_p2/alias
now_qa13b=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":100,"output_tokens":10},"content":[]}}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"HTTP 429 Too Many Requests"}\n' "$now_qa13b" "$now_qa13b" >qa13_p2/dup/test.jsonl
printf '{"instances":[{"id":"c","provider":"claude","dir":"%s/qa13_p2/dup","shared_with":"one","account_pool":"","enabled":true},{"id":"alias","provider":"claude","dir":"%s/qa13_p2/alias","shared_with":"two","account_pool":"second","enabled":true},{"id":"one","provider":"claude","dir":"%s/qa13_p2/one","enabled":true},{"id":"two","provider":"claude","dir":"%s/qa13_p2/two","enabled":true}]}\n' "$root" "$root" "$root" "$root" >qa13_p2/sym_ca.json
printf '{"instances":[{"id":"alias","provider":"claude","dir":"%s/qa13_p2/alias","shared_with":"two","account_pool":"second","enabled":true},{"id":"c","provider":"claude","dir":"%s/qa13_p2/dup","shared_with":"one","account_pool":"","enabled":true},{"id":"one","provider":"claude","dir":"%s/qa13_p2/one","enabled":true},{"id":"two","provider":"claude","dir":"%s/qa13_p2/two","enabled":true}]}\n' "$root" "$root" "$root" "$root" >qa13_p2/sym_ac.json
printf '{"instances":[{"id":"c","provider":"claude","dir":"%s/qa13_p2/dup","shared_with":"one","account_pool":"","enabled":true},{"id":"alias","provider":"claude","dir":"%s/qa13_p2/dup","shared_with":"two","account_pool":"second","enabled":true},{"id":"one","provider":"claude","dir":"%s/qa13_p2/one","enabled":true},{"id":"two","provider":"claude","dir":"%s/qa13_p2/two","enabled":true}]}\n' "$root" "$root" "$root" "$root" >qa13_p2/lit_ca.json
for tag in sym_ca sym_ac lit_ca; do
    "$bin" quota --no-cache --instances "qa13_p2/${tag}.json" --json >"qa13_p2_q_${tag}"
    "$bin" pick --task "fix bug" --live-quota --no-quota-cache --instances "qa13_p2/${tag}.json" --json >"qa13_p2_p_${tag}"
    "$bin" plan --tasks "fix bug" --live-quota --instances "qa13_p2/${tag}.json" --json >"qa13_p2_pl_${tag}"
    check_sql "json_extract(readfile('qa13_p2_q_${tag}'),'$.files_scanned')=1 AND json_extract(readfile('qa13_p2_q_${tag}'),'$.total_tokens_5h')=110 AND json_extract(readfile('qa13_p2_q_${tag}'),'$.total_recent_429')=1 AND json_extract(readfile('qa13_p2_p_${tag}'),'$.status')='unavailable' AND json_extract(readfile('qa13_p2_pl_${tag}'),'$.assignments[0].builder.model')=''"
    printf '%s\n' '{"jsonrpc":"2.0","id":1321,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' | "$bin" mcp --instances "qa13_p2/${tag}.json" >"qa13_p2_mq_${tag}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa13_p2_mq_${tag}_raw'),'$.result.content[0].text');" >"qa13_p2_mq_${tag}"
    printf '%s\n' '{"jsonrpc":"2.0","id":1322,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug","live_quota":true}}}' | "$bin" mcp --instances "qa13_p2/${tag}.json" >"qa13_p2_mp_${tag}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa13_p2_mp_${tag}_raw'),'$.result.content[0].text');" >"qa13_p2_mp_${tag}"
    printf '%s\n' '{"jsonrpc":"2.0","id":1323,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["fix bug"],"live_quota":true}}}' | "$bin" mcp --instances "qa13_p2/${tag}.json" >"qa13_p2_mpl_${tag}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa13_p2_mpl_${tag}_raw'),'$.result.content[0].text');" >"qa13_p2_mpl_${tag}"
    check_sql "json_extract(readfile('qa13_p2_mq_${tag}'),'$.files_scanned')=1 AND json_extract(readfile('qa13_p2_mq_${tag}'),'$.total_recent_429')=1 AND json_extract(readfile('qa13_p2_mp_${tag}'),'$.status')='unavailable' AND json_extract(readfile('qa13_p2_mpl_${tag}'),'$.assignments[0].builder.model')=''"
done
checks=$((checks + 6))

# CS5-1 (P1 #1): Atomic replace AND in-place rewrite of larger transcript prepending a 429 -> cached CLI & live stdio MCP immediately detect 1 429 and exclude Claude.
mkdir -p cs5_p1/atomic cs5_p1/inplace cs5_p1/append cs5_p1/cache_atomic cs5_p1/cache_inplace cs5_p1/cache_append
now_cs5=$(date -u +%Y-%m-%dT%H:%M:%SZ)
cs5_base="{\"timestamp\":\"${now_cs5}\",\"type\":\"assistant\",\"message\":{\"id\":\"m1\",\"model\":\"claude-opus-5-6\",\"usage\":{\"input_tokens\":100,\"output_tokens\":10},\"content\":[]}}"
cs5_err="{\"timestamp\":\"${now_cs5}\",\"type\":\"system\",\"subtype\":\"api_error\",\"error\":\"HTTP 429.\"}"
cs5_app="{\"timestamp\":\"${now_cs5}\",\"type\":\"assistant\",\"message\":{\"id\":\"m2\",\"model\":\"claude-opus-5-6\",\"usage\":{\"input_tokens\":200,\"output_tokens\":20},\"content\":[]}}"
printf '%s\n' "$cs5_base" >cs5_p1/atomic/run.jsonl
printf '%s\n' "$cs5_base" >cs5_p1/inplace/run.jsonl
printf '%s\n' "$cs5_base" >cs5_p1/append/run.jsonl
printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs5_p1/atomic"}]}\n' "$root" >cs5_p1/fleet_atomic.json
printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs5_p1/inplace"}]}\n' "$root" >cs5_p1/fleet_inplace.json
printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs5_p1/append"}]}\n' "$root" >cs5_p1/fleet_append.json
# Warm each mode's own cache
XDG_CACHE_HOME="$root/cs5_p1/cache_atomic" "$bin" quota --instances cs5_p1/fleet_atomic.json --json >cs5_p1_q0_a
XDG_CACHE_HOME="$root/cs5_p1/cache_inplace" "$bin" quota --instances cs5_p1/fleet_inplace.json --json >cs5_p1_q0_i
XDG_CACHE_HOME="$root/cs5_p1/cache_append" "$bin" quota --instances cs5_p1/fleet_append.json --json >cs5_p1_q0_t
check_sql "json_extract(readfile('cs5_p1_q0_a'),'$.total_recent_429')=0 AND json_extract(readfile('cs5_p1_q0_i'),'$.total_recent_429')=0 AND json_extract(readfile('cs5_p1_q0_t'),'$.total_recent_429')=0"
# Atomic replace (new inode)
printf '%s\n%s\n' "$cs5_err" "$cs5_base" >cs5_p1/atomic/run.jsonl.tmp
mv -f cs5_p1/atomic/run.jsonl.tmp cs5_p1/atomic/run.jsonl
# In-place rewrite (same inode via > redirection)
printf '%s\n%s\n' "$cs5_err" "$cs5_base" >cs5_p1/inplace/run.jsonl
# True append control
printf '%s\n' "$cs5_app" >>cs5_p1/append/run.jsonl
for mode in atomic inplace; do
    cdir="$root/cs5_p1/cache_${mode}"
    XDG_CACHE_HOME="$cdir" "$bin" quota --instances "cs5_p1/fleet_${mode}.json" --json >"cs5_p1_q1_${mode}"
    XDG_CACHE_HOME="$cdir" "$bin" pick --task "fix bug" --instances "cs5_p1/fleet_${mode}.json" --json >"cs5_p1_p1_${mode}"
    XDG_CACHE_HOME="$cdir" "$bin" plan --tasks "fix bug" --live-quota --instances "cs5_p1/fleet_${mode}.json" --json >"cs5_p1_pl1_${mode}"
    check_sql "json_extract(readfile('cs5_p1_q1_${mode}'),'$.total_recent_429')=1 AND json_extract(readfile('cs5_p1_q1_${mode}'),'$.cache_incremental')=0 AND json_extract(readfile('cs5_p1_p1_${mode}'),'$.status')='unavailable' AND json_extract(readfile('cs5_p1_pl1_${mode}'),'$.assignments[0].builder.model')=''"
    printf '%s\n' '{"jsonrpc":"2.0","id":1501,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' | XDG_CACHE_HOME="$cdir" "$bin" mcp --instances "cs5_p1/fleet_${mode}.json" >"cs5_p1_mq_${mode}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs5_p1_mq_${mode}_raw'),'$.result.content[0].text');" >"cs5_p1_mq_${mode}"
    printf '%s\n' '{"jsonrpc":"2.0","id":1502,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug"}}}' | XDG_CACHE_HOME="$cdir" "$bin" mcp --instances "cs5_p1/fleet_${mode}.json" >"cs5_p1_mp_${mode}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs5_p1_mp_${mode}_raw'),'$.result.content[0].text');" >"cs5_p1_mp_${mode}"
    printf '%s\n' '{"jsonrpc":"2.0","id":1503,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["fix bug"]}}}' | XDG_CACHE_HOME="$cdir" "$bin" mcp --instances "cs5_p1/fleet_${mode}.json" >"cs5_p1_mpl_${mode}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs5_p1_mpl_${mode}_raw'),'$.result.content[0].text');" >"cs5_p1_mpl_${mode}"
    check_sql "json_extract(readfile('cs5_p1_mq_${mode}'),'$.total_recent_429')=1 AND json_extract(readfile('cs5_p1_mp_${mode}'),'$.status')='unavailable' AND json_extract(readfile('cs5_p1_mpl_${mode}'),'$.assignments[0].builder.model')=''"
done
XDG_CACHE_HOME="$root/cs5_p1/cache_append" "$bin" quota --instances cs5_p1/fleet_append.json --json >cs5_p1_q1_append
check_sql "json_extract(readfile('cs5_p1_q1_append'),'$.cache_incremental')=1 AND json_extract(readfile('cs5_p1_q1_append'),'$.total_tokens_5h')=330 AND json_extract(readfile('cs5_p1_q1_append'),'$.total_recent_429')=0"
checks=$((checks + 6))

# CS5-2 (P1 #2): Single-instance Claude fleet spin-check (3x 429 AND 5x failing pytest) never recommends unconfigured gpt-6.3-astra; recommends pause_for_human.
mkdir -p cs5_p2/dup_429 cs5_p2/dup_py
printf '%s\n%s\n%s\n%s\n' "$cs5_base" "$cs5_err" "$cs5_err" "$cs5_err" >cs5_p2/dup_429/run.jsonl
printf '{"timestamp":"%s","type":"user","message":{"role":"user","content":"Build multi-file auth architecture"}}\n' "$now_cs5" >cs5_p2/dup_py/run.jsonl
for k in 1 2 3 4 5; do
    printf '{"timestamp":"%s","type":"assistant","message":{"id":"p_%s","model":"claude-opus-5-6","usage":{"input_tokens":200,"output_tokens":20},"content":[{"type":"tool_use","id":"tu_%s","name":"Bash","input":{"command":"pytest -q"}}]}}\n' "$now_cs5" "$k" "$k" >>cs5_p2/dup_py/run.jsonl
    printf '{"timestamp":"%s","type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"tu_%s","is_error":true,"content":"AssertionError: fail"}]}}\n' "$now_cs5" "$k" >>cs5_p2/dup_py/run.jsonl
done
printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs5_p2/dup_429"}]}\n' "$root" >cs5_p2/fleet_429.json
printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs5_p2/dup_py"}]}\n' "$root" >cs5_p2/fleet_py.json
for kind in 429 py; do
    "$bin" spin-check --instances "cs5_p2/fleet_${kind}.json" --json >"cs5_p2_cli_${kind}"
    check_sql "json_array_length(readfile('cs5_p2_cli_${kind}'),'$.alerts')=1 AND json_extract(readfile('cs5_p2_cli_${kind}'),'$.alerts[0].suggested_fallback')='' AND json_extract(readfile('cs5_p2_cli_${kind}'),'$.alerts[0].recommended_action')='pause_for_human' AND instr(json_extract(readfile('cs5_p2_cli_${kind}'),'$.alerts[0].recovery_detail'),'gpt-6.3-astra')=0"
    printf '%s\n' '{"jsonrpc":"2.0","id":1511,"method":"tools/call","params":{"name":"broute_spin_check","arguments":{}}}' | "$bin" mcp --instances "cs5_p2/fleet_${kind}.json" >"cs5_p2_mcp_${kind}_raw"
    sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs5_p2_mcp_${kind}_raw'),'$.result.content[0].text');" >"cs5_p2_mcp_${kind}"
    check_sql "json_array_length(readfile('cs5_p2_mcp_${kind}'),'$.alerts')=1 AND json_extract(readfile('cs5_p2_mcp_${kind}'),'$.alerts[0].suggested_fallback')='' AND json_extract(readfile('cs5_p2_mcp_${kind}'),'$.alerts[0].recommended_action')='pause_for_human' AND instr(json_extract(readfile('cs5_p2_mcp_${kind}'),'$.alerts[0].recovery_detail'),'gpt-6.3-astra')=0"
done
checks=$((checks + 4))

# CS5-3 (P1 #3): "HTTP 500 after 429 ms" and "request took 429 milliseconds" -> 0 429s across CLI & MCP (control "HTTP 429." -> 1).
mkdir -p cs5_p3/fp cs5_p3/tp
printf '%s\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"HTTP 500 after 429 ms"}\n{"timestamp":"%s","type":"system","subtype":"api_error","error":"request took 429 milliseconds"}\n' "$cs5_base" "$now_cs5" "$now_cs5" >cs5_p3/fp/run.jsonl
printf '%s\n%s\n' "$cs5_base" "$cs5_err" >cs5_p3/tp/run.jsonl
"$bin" quota --no-cache --instance "c:claude:$root/cs5_p3/fp" --json >cs5_p3_q_fp
"$bin" quota --no-cache --instance "c:claude:$root/cs5_p3/tp" --json >cs5_p3_q_tp
printf '%s\n' '{"jsonrpc":"2.0","id":1521,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' | "$bin" mcp --instance "c:claude:$root/cs5_p3/fp" >cs5_p3_mq_fp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs5_p3_mq_fp_raw'),'$.result.content[0].text');" >cs5_p3_mq_fp
check_sql "json_extract(readfile('cs5_p3_q_fp'),'$.total_recent_429')=0 AND json_extract(readfile('cs5_p3_q_fp'),'$.accounts[0].models[0].cooldown_active')=0 AND json_extract(readfile('cs5_p3_q_tp'),'$.total_recent_429')=1 AND json_extract(readfile('cs5_p3_mq_fp'),'$.total_recent_429')=0"
checks=$((checks + 1))

# CS5-4 (P2): --effort nonsense -> CLI exit 2, MCP -32602.
assert_exit 2 "$bin" pick --task fix --effort nonsense --json
printf '%s\n' '{"jsonrpc":"2.0","id":1531,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix","effort":"nonsense"}}}' | "$bin" mcp >cs5_p4_mcp_bad
check_sql "json_extract(readfile('cs5_p4_mcp_bad'),'$.error.code')=-32602"
checks=$((checks + 2))

# CS5-5 (Bonus Q2): Malformed "resets_at":"bad" window skipped cleanly, valid 85% sibling preserved across CLI & MCP.
mkdir -p cs5_q2/codex
printf '{"timestamp":"%s","type":"token_usage_record","payload":{"model":"gpt-6.3-astra","usage":{"input_tokens":200}}}\n' "$now_cs5" >cs5_q2/codex/s.jsonl
printf '%s\n' '{"schema":1,"collected_at":"2026-12-31T00:00:00Z","accounts":[{"id":"a","provider":"codex","status":"ok","windows":[{"kind":"session","used_percent":100,"resets_at":"bad"},{"kind":"session","used_percent":15,"resets_at":"2099-01-01T00:00:00Z"}]}]}' >cs5_q2/u.json
"$bin" quota --no-cache --instance "a:codex:$root/cs5_q2/codex" --usage-snapshot cs5_q2/u.json --json >cs5_q2_q
"$bin" pick --task "fix bug" --instance "a:codex:$root/cs5_q2/codex" --usage-snapshot cs5_q2/u.json --json >cs5_q2_p
printf '%s\n' '{"jsonrpc":"2.0","id":1541,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug"}}}' | BROUTE_USAGE_SNAPSHOT="$root/cs5_q2/u.json" "$bin" mcp --instance "a:codex:$root/cs5_q2/codex" >cs5_q2_mp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs5_q2_mp_raw'),'$.result.content[0].text');" >cs5_q2_mp
check_sql "json_extract(readfile('cs5_q2_q'),'$.accounts[0].headroom_pct')=85 AND json_extract(readfile('cs5_q2_p'),'$.status')='ok' AND json_extract(readfile('cs5_q2_p'),'$.quota_headroom_pct')=85 AND json_extract(readfile('cs5_q2_mp'),'$.status')='ok' AND json_extract(readfile('cs5_q2_mp'),'$.quota_headroom_pct')=85"
checks=$((checks + 1))

# QA-14-1 (P1 #1): Warm quota -> replace OR rewrite in-place prepending 429 -> immediately call pick (CLI & live stdio MCP) WITHOUT calling quota again -> unavailable!
for mode in atomic_cli atomic_mcp inplace_cli inplace_mcp; do
    mkdir -p "qa14_p1/${mode}/dup" "qa14_p1/${mode}/cache"
    printf '%s\n' "$cs5_base" >"qa14_p1/${mode}/dup/run.jsonl"
    printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/qa14_p1/%s/dup"}]}\n' "$root" "$mode" >"qa14_p1/${mode}/fleet.json"
    cdir="$root/qa14_p1/${mode}/cache"
    XDG_CACHE_HOME="$cdir" "$bin" quota --instances "qa14_p1/${mode}/fleet.json" --json >"qa14_p1_q0_${mode}"
    check_sql "json_extract(readfile('qa14_p1_q0_${mode}'),'$.total_recent_429')=0"
    case "$mode" in
        atomic_*)
            printf '%s\n%s\n' "$cs5_err" "$cs5_base" >"qa14_p1/${mode}/dup/run.jsonl.tmp"
            mv -f "qa14_p1/${mode}/dup/run.jsonl.tmp" "qa14_p1/${mode}/dup/run.jsonl"
            ;;
        inplace_*)
            printf '%s\n%s\n' "$cs5_err" "$cs5_base" >"qa14_p1/${mode}/dup/run.jsonl"
            ;;
    esac
    case "$mode" in
        *_cli)
            XDG_CACHE_HOME="$cdir" "$bin" pick --instances "qa14_p1/${mode}/fleet.json" --task "fix bug" --json >"qa14_p1_out_${mode}"
            ;;
        *_mcp)
            printf '%s\n' '{"jsonrpc":"2.0","id":1601,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug"}}}' | XDG_CACHE_HOME="$cdir" "$bin" mcp --instances "qa14_p1/${mode}/fleet.json" >"qa14_p1_raw_${mode}"
            sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa14_p1_raw_${mode}'),'$.result.content[0].text');" >"qa14_p1_out_${mode}"
            ;;
    esac
    check_sql "json_extract(readfile('qa14_p1_out_${mode}'),'$.status')='unavailable' AND json_extract(readfile('qa14_p1_out_${mode}'),'$.model')=''"
done
checks=$((checks + 4))

# QA-14-2 (P1 #2): 256-x prefix user record + assistant record -> warm quota -> insert 429 between them on same inode -> quota, pick, plan (CLI & MCP) immediately detect 1 429 and exclude Claude!
pad256="xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"
qa14_user="{\"timestamp\":\"${now_cs5}\",\"type\":\"user\",\"message\":{\"role\":\"user\",\"content\":\"${pad256}\"}}"
for mode in quota pick_cli pick_mcp plan_cli plan_mcp append_ctrl; do
    mkdir -p "qa14_p2/${mode}/dup" "qa14_p2/${mode}/cache"
    printf '%s\n%s\n' "$qa14_user" "$cs5_base" >"qa14_p2/${mode}/dup/run.jsonl"
    printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/qa14_p2/%s/dup"}]}\n' "$root" "$mode" >"qa14_p2/${mode}/fleet.json"
    cdir="$root/qa14_p2/${mode}/cache"
    XDG_CACHE_HOME="$cdir" "$bin" quota --instances "qa14_p2/${mode}/fleet.json" --json >"qa14_p2_q0_${mode}"
    check_sql "json_extract(readfile('qa14_p2_q0_${mode}'),'$.total_recent_429')=0 AND json_extract(readfile('qa14_p2_q0_${mode}'),'$.total_tokens_5h')=110"
    if [ "$mode" = "append_ctrl" ]; then
        printf '%s\n' "$cs5_app" >>"qa14_p2/${mode}/dup/run.jsonl"
        XDG_CACHE_HOME="$cdir" "$bin" quota --instances "qa14_p2/${mode}/fleet.json" --json >"qa14_p2_out_${mode}"
        check_sql "json_extract(readfile('qa14_p2_out_${mode}'),'$.cache_incremental')=1 AND json_extract(readfile('qa14_p2_out_${mode}'),'$.total_tokens_5h')=330 AND json_extract(readfile('qa14_p2_out_${mode}'),'$.total_recent_429')=0"
        continue
    fi
    # In-place rewrite (same inode) inserting 429 after unchanged 256-byte prefix.
    printf '%s\n%s\n%s\n' "$qa14_user" "$cs5_err" "$cs5_base" >"qa14_p2/${mode}/dup/run.jsonl"
    case "$mode" in
        quota)
            XDG_CACHE_HOME="$cdir" "$bin" quota --instances "qa14_p2/${mode}/fleet.json" --json >"qa14_p2_out_${mode}"
            check_sql "json_extract(readfile('qa14_p2_out_${mode}'),'$.cache_incremental')=0 AND json_extract(readfile('qa14_p2_out_${mode}'),'$.total_recent_429')=1 AND json_extract(readfile('qa14_p2_out_${mode}'),'$.accounts[0].models[0].cooldown_active')=1"
            ;;
        pick_cli)
            XDG_CACHE_HOME="$cdir" "$bin" pick --instances "qa14_p2/${mode}/fleet.json" --task "fix bug" --json >"qa14_p2_out_${mode}"
            check_sql "json_extract(readfile('qa14_p2_out_${mode}'),'$.status')='unavailable' AND json_extract(readfile('qa14_p2_out_${mode}'),'$.model')=''"
            ;;
        pick_mcp)
            printf '%s\n' '{"jsonrpc":"2.0","id":1611,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug"}}}' | XDG_CACHE_HOME="$cdir" "$bin" mcp --instances "qa14_p2/${mode}/fleet.json" >"qa14_p2_raw_${mode}"
            sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa14_p2_raw_${mode}'),'$.result.content[0].text');" >"qa14_p2_out_${mode}"
            check_sql "json_extract(readfile('qa14_p2_out_${mode}'),'$.status')='unavailable' AND json_extract(readfile('qa14_p2_out_${mode}'),'$.model')=''"
            ;;
        plan_cli)
            XDG_CACHE_HOME="$cdir" "$bin" plan --instances "qa14_p2/${mode}/fleet.json" --tasks "fix bug" --json >"qa14_p2_out_${mode}"
            check_sql "json_extract(readfile('qa14_p2_out_${mode}'),'$.assignments[0].builder.model')=''"
            ;;
        plan_mcp)
            printf '%s\n' '{"jsonrpc":"2.0","id":1612,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["fix bug"]}}}' | XDG_CACHE_HOME="$cdir" "$bin" mcp --instances "qa14_p2/${mode}/fleet.json" >"qa14_p2_raw_${mode}"
            sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa14_p2_raw_${mode}'),'$.result.content[0].text');" >"qa14_p2_out_${mode}"
            check_sql "json_extract(readfile('qa14_p2_out_${mode}'),'$.assignments[0].builder.model')=''"
            ;;
    esac
done
checks=$((checks + 6))

# QA-14-3 (P2): MCP broute_pick & broute_plan reject effort: "" with -32602 (null/omitted keep default), and broute_plan honors explicit effort: "low".
printf '%s\n' '{"jsonrpc":"2.0","id":1621,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix","effort":""}}}' | "$bin" mcp >qa14_p3_pick_empty
printf '%s\n' '{"jsonrpc":"2.0","id":1622,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["fix"],"effort":""}}}' | "$bin" mcp >qa14_p3_plan_empty
printf '%s\n' '{"jsonrpc":"2.0","id":1623,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix","effort":null}}}' | "$bin" mcp >qa14_p3_pick_null_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa14_p3_pick_null_raw'),'$.result.content[0].text');" >qa14_p3_pick_null
printf '%s\n' '{"jsonrpc":"2.0","id":1624,"method":"tools/call","params":{"name":"broute_plan","arguments":{"tasks":["fix"],"effort":"low"}}}' | "$bin" mcp >qa14_p3_plan_low_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('qa14_p3_plan_low_raw'),'$.result.content[0].text');" >qa14_p3_plan_low
"$bin" plan --tasks "fix" --effort low --json >qa14_p3_cli_plan_low
assert_exit 2 "$bin" plan --tasks "fix" --effort "" --json
assert_exit 2 "$bin" plan --tasks "fix" --effort nonsense --json
check_sql "json_extract(readfile('qa14_p3_pick_empty'),'$.error.code')=-32602 AND json_extract(readfile('qa14_p3_plan_empty'),'$.error.code')=-32602 AND json_extract(readfile('qa14_p3_pick_null'),'$.recommended_effort')='high' AND json_extract(readfile('qa14_p3_plan_low'),'$.assignments[0].builder.effort')='low' AND json_extract(readfile('qa14_p3_cli_plan_low'),'$.assignments[0].builder.effort')='low'"
checks=$((checks + 3))

# CS6-1 (P1): 20+20 repeated {"type":"progress"} lines with inserted 429 at byte ~527 on same inode ->
# CLI quota/pick/plan AND live persistent stdio MCP immediately detect 429 and exclude Claude!
cs6_prog=""
for _cs6_i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    cs6_prog="${cs6_prog}{\"type\":\"progress\"}\n"
done
cs6_asst_110="{\"timestamp\":\"${now_cs5}\",\"type\":\"assistant\",\"message\":{\"id\":\"m1\",\"model\":\"claude-opus-5-6\",\"usage\":{\"input_tokens\":100,\"output_tokens\":10},\"content\":[]}}"
cs6_asst_198="{\"timestamp\":\"${now_cs5}\",\"type\":\"assistant\",\"message\":{\"id\":\"m1\",\"model\":\"claude-opus-5-6\",\"usage\":{\"input_tokens\":188,\"output_tokens\":10},\"content\":[]}}"
cs6_asst_210="{\"timestamp\":\"${now_cs5}\",\"type\":\"assistant\",\"message\":{\"id\":\"m2\",\"model\":\"claude-opus-5-6\",\"usage\":{\"input_tokens\":200,\"output_tokens\":10},\"content\":[]}}"
cs6_asst_50="{\"timestamp\":\"${now_cs5}\",\"type\":\"assistant\",\"message\":{\"id\":\"m3\",\"model\":\"claude-opus-5-6\",\"usage\":{\"input_tokens\":40,\"output_tokens\":10},\"content\":[]}}"

for mode in quota pick_cli plan_cli; do
    mkdir -p "cs6_r1/${mode}/dup" "cs6_r1/${mode}/cache"
    printf "${cs6_prog}%s\n${cs6_prog}" "$cs6_asst_110" >"cs6_r1/${mode}/dup/run.jsonl"
    printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs6_r1/%s/dup"}]}\n' "$root" "$mode" >"cs6_r1/${mode}/fleet.json"
    cdir="$root/cs6_r1/${mode}/cache"
    XDG_CACHE_HOME="$cdir" "$bin" quota --instances "cs6_r1/${mode}/fleet.json" --json >"cs6_r1_q0_${mode}"
    check_sql "json_extract(readfile('cs6_r1_q0_${mode}'),'$.total_recent_429')=0 AND json_extract(readfile('cs6_r1_q0_${mode}'),'$.total_tokens_5h')=110"
    printf "${cs6_prog}%s\n%s\n${cs6_prog}" "$cs6_asst_110" "$cs5_err" >"cs6_r1/${mode}/dup/run.jsonl"
    case "$mode" in
        quota)
            XDG_CACHE_HOME="$cdir" "$bin" quota --instances "cs6_r1/${mode}/fleet.json" --json >"cs6_r1_out_${mode}"
            check_sql "json_extract(readfile('cs6_r1_out_${mode}'),'$.cache_incremental')=0 AND json_extract(readfile('cs6_r1_out_${mode}'),'$.total_recent_429')=1 AND json_extract(readfile('cs6_r1_out_${mode}'),'$.accounts[0].models[0].cooldown_active')=1"
            ;;
        pick_cli)
            XDG_CACHE_HOME="$cdir" "$bin" pick --instances "cs6_r1/${mode}/fleet.json" --task "fix bug" --json >"cs6_r1_out_${mode}"
            check_sql "json_extract(readfile('cs6_r1_out_${mode}'),'$.status')='unavailable' AND json_extract(readfile('cs6_r1_out_${mode}'),'$.model')=''"
            ;;
        plan_cli)
            XDG_CACHE_HOME="$cdir" "$bin" plan --instances "cs6_r1/${mode}/fleet.json" --tasks "fix bug" --json >"cs6_r1_out_${mode}"
            check_sql "json_extract(readfile('cs6_r1_out_${mode}'),'$.assignments[0].builder.model')=''"
            ;;
    esac
done

# Persistent live stdio MCP check for CS6-1 (20+20 progress insertion): warm quota + pick -> mutate same inode -> pick + quota on SAME MCP process!
mkdir -p cs6_r1_mcp/dup cs6_r1_mcp/cache
printf "${cs6_prog}%s\n${cs6_prog}" "$cs6_asst_110" >cs6_r1_mcp/dup/run.jsonl
printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs6_r1_mcp/dup"}]}\n' "$root" >cs6_r1_mcp/fleet.json
mkfifo cs6_r1_mcp/in cs6_r1_mcp/out
XDG_CACHE_HOME="$root/cs6_r1_mcp/cache" "$bin" mcp --instances cs6_r1_mcp/fleet.json <cs6_r1_mcp/in >cs6_r1_mcp/out &
cs6_mcp_pid=$!
exec 3>cs6_r1_mcp/in
exec 4<cs6_r1_mcp/out
printf '%s\n' '{"jsonrpc":"2.0","id":1711,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' >&3
IFS= read -r cs6_r1_m0 <&4
printf '%s\n' "$cs6_r1_m0" >cs6_r1_m0_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs6_r1_m0_raw'),'$.result.content[0].text');" >cs6_r1_m0
printf '%s\n' '{"jsonrpc":"2.0","id":1712,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug"}}}' >&3
IFS= read -r cs6_r1_m1 <&4
printf '%s\n' "$cs6_r1_m1" >cs6_r1_m1_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs6_r1_m1_raw'),'$.result.content[0].text');" >cs6_r1_m1
printf "${cs6_prog}%s\n%s\n${cs6_prog}" "$cs6_asst_110" "$cs5_err" >cs6_r1_mcp/dup/run.jsonl
printf '%s\n' '{"jsonrpc":"2.0","id":1713,"method":"tools/call","params":{"name":"broute_pick","arguments":{"task":"fix bug"}}}' >&3
IFS= read -r cs6_r1_m2 <&4
printf '%s\n' "$cs6_r1_m2" >cs6_r1_m2_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs6_r1_m2_raw'),'$.result.content[0].text');" >cs6_r1_m2
printf '%s\n' '{"jsonrpc":"2.0","id":1714,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' >&3
IFS= read -r cs6_r1_m3 <&4
printf '%s\n' "$cs6_r1_m3" >cs6_r1_m3_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs6_r1_m3_raw'),'$.result.content[0].text');" >cs6_r1_m3
exec 3>&-
exec 4<&-
wait "$cs6_mcp_pid"
check_sql "json_extract(readfile('cs6_r1_m0'),'$.total_recent_429')=0 AND json_extract(readfile('cs6_r1_m1'),'$.model')='claude-opus-5-6' AND json_extract(readfile('cs6_r1_m2'),'$.status')='unavailable' AND json_extract(readfile('cs6_r1_m2'),'$.model')='' AND json_extract(readfile('cs6_r1_m3'),'$.total_recent_429')=1"
checks=$((checks + 4))

# CS6-2 (P1): Same-width middle token edit (100->188) + append (210) -> 408 tokens matching --no-cache across CLI & persistent MCP!
mkdir -p cs6_r2/cli/dup cs6_r2/cli/cache cs6_r2/mcp/dup cs6_r2/mcp/cache
printf "${cs6_prog}%s\n${cs6_prog}" "$cs6_asst_110" >cs6_r2/cli/dup/run.jsonl
printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs6_r2/cli/dup"}]}\n' "$root" >cs6_r2/cli/fleet.json
XDG_CACHE_HOME="$root/cs6_r2/cli/cache" "$bin" quota --instances cs6_r2/cli/fleet.json --json >cs6_r2_q0
printf "${cs6_prog}%s\n${cs6_prog}%s\n" "$cs6_asst_198" "$cs6_asst_210" >cs6_r2/cli/dup/run.jsonl
XDG_CACHE_HOME="$root/cs6_r2/cli/cache" "$bin" quota --no-cache --instances cs6_r2/cli/fleet.json --json >cs6_r2_nocache
XDG_CACHE_HOME="$root/cs6_r2/cli/cache" "$bin" quota --instances cs6_r2/cli/fleet.json --json >cs6_r2_q1
check_sql "json_extract(readfile('cs6_r2_q0'),'$.total_tokens_5h')=110 AND json_extract(readfile('cs6_r2_nocache'),'$.total_tokens_5h')=408 AND json_extract(readfile('cs6_r2_q1'),'$.total_tokens_5h')=408 AND json_extract(readfile('cs6_r2_q1'),'$.cache_incremental')=0"

printf "${cs6_prog}%s\n${cs6_prog}" "$cs6_asst_110" >cs6_r2/mcp/dup/run.jsonl
printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs6_r2/mcp/dup"}]}\n' "$root" >cs6_r2/mcp/fleet.json
mkfifo cs6_r2/mcp/in cs6_r2/mcp/out
XDG_CACHE_HOME="$root/cs6_r2/mcp/cache" "$bin" mcp --instances cs6_r2/mcp/fleet.json <cs6_r2/mcp/in >cs6_r2/mcp/out &
cs6_mcp2_pid=$!
exec 3>cs6_r2/mcp/in
exec 4<cs6_r2/mcp/out
printf '%s\n' '{"jsonrpc":"2.0","id":1721,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' >&3
IFS= read -r cs6_r2_m0 <&4
printf '%s\n' "$cs6_r2_m0" >cs6_r2_m0_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs6_r2_m0_raw'),'$.result.content[0].text');" >cs6_r2_m0
printf "${cs6_prog}%s\n${cs6_prog}%s\n" "$cs6_asst_198" "$cs6_asst_210" >cs6_r2/mcp/dup/run.jsonl
printf '%s\n' '{"jsonrpc":"2.0","id":1722,"method":"tools/call","params":{"name":"broute_quota","arguments":{}}}' >&3
IFS= read -r cs6_r2_m1 <&4
printf '%s\n' "$cs6_r2_m1" >cs6_r2_m1_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs6_r2_m1_raw'),'$.result.content[0].text');" >cs6_r2_m1
exec 3>&-
exec 4<&-
wait "$cs6_mcp2_pid"
check_sql "json_extract(readfile('cs6_r2_m0'),'$.total_tokens_5h')=110 AND json_extract(readfile('cs6_r2_m1'),'$.total_tokens_5h')=408 AND json_extract(readfile('cs6_r2_m1'),'$.cache_incremental')=0"
checks=$((checks + 2))

# CS6-3 (P1 control): True consecutive appends still use cache_incremental=1 and skip re-parsing prior bytes.
mkdir -p cs6_r3/dup cs6_r3/cache
printf "${cs6_prog}%s\n${cs6_prog}" "$cs6_asst_110" >cs6_r3/dup/run.jsonl
printf '{"instances":[{"id":"a","provider":"claude","dir":"%s/cs6_r3/dup"}]}\n' "$root" >cs6_r3/fleet.json
XDG_CACHE_HOME="$root/cs6_r3/cache" "$bin" quota --instances cs6_r3/fleet.json --json >cs6_r3_q0
printf '%s\n' "$cs6_asst_210" >>cs6_r3/dup/run.jsonl
XDG_CACHE_HOME="$root/cs6_r3/cache" "$bin" quota --instances cs6_r3/fleet.json --json >cs6_r3_q1
printf '%s\n' "$cs6_asst_50" >>cs6_r3/dup/run.jsonl
XDG_CACHE_HOME="$root/cs6_r3/cache" "$bin" quota --instances cs6_r3/fleet.json --json >cs6_r3_q2
XDG_CACHE_HOME="$root/cs6_r3/cache" "$bin" quota --instances cs6_r3/fleet.json --json >cs6_r3_q3
cs6_len210=$(( ${#cs6_asst_210} + 1 ))
cs6_len50=$(( ${#cs6_asst_50} + 1 ))
check_sql "json_extract(readfile('cs6_r3_q1'),'$.cache_incremental')=1 AND json_extract(readfile('cs6_r3_q1'),'$.bytes_scanned')=${cs6_len210} AND json_extract(readfile('cs6_r3_q1'),'$.total_tokens_5h')=320 AND json_extract(readfile('cs6_r3_q2'),'$.cache_incremental')=1 AND json_extract(readfile('cs6_r3_q2'),'$.bytes_scanned')=${cs6_len50} AND json_extract(readfile('cs6_r3_q2'),'$.total_tokens_5h')=370 AND json_extract(readfile('cs6_r3_q3'),'$.cache_hits')=1 AND json_extract(readfile('cs6_r3_q3'),'$.bytes_scanned')=0"
checks=$((checks + 1))

# CS6-4 (P2): pick & plan --effort "" --json (and --effort=) exit 2 with structured JSON error payload on stdout.
set +e
"$bin" pick --role worker --effort "" --json >cs6_p2_pick_empty 2>cs6_p2_pick_empty_err
cs6_rc_pe=$?
"$bin" pick --role worker --effort= --json >cs6_p2_pick_eq 2>cs6_p2_pick_eq_err
cs6_rc_peq=$?
"$bin" pick --role worker --effort nonsense --json >cs6_p2_pick_bad 2>cs6_p2_pick_bad_err
cs6_rc_pb=$?
"$bin" plan --tasks "fix" --effort "" --json >cs6_p2_plan_empty 2>cs6_p2_plan_empty_err
cs6_rc_ple=$?
"$bin" plan --tasks "fix" --effort= --json >cs6_p2_plan_eq 2>cs6_p2_plan_eq_err
cs6_rc_pleq=$?
set -e
[ "$cs6_rc_pe" -eq 2 ] && [ "$cs6_rc_peq" -eq 2 ] && [ "$cs6_rc_pb" -eq 2 ] && [ "$cs6_rc_ple" -eq 2 ] && [ "$cs6_rc_pleq" -eq 2 ] || { echo "CS6-4 exit code mismatch: $cs6_rc_pe $cs6_rc_peq $cs6_rc_pb $cs6_rc_ple $cs6_rc_pleq"; exit 1; }
check_sql "json_extract(readfile('cs6_p2_pick_empty'),'$.code')=2 AND instr(json_extract(readfile('cs6_p2_pick_empty'),'$.error'),'invalid --effort')>0 AND json_extract(readfile('cs6_p2_pick_eq'),'$.code')=2 AND json_extract(readfile('cs6_p2_pick_bad'),'$.code')=2 AND json_extract(readfile('cs6_p2_plan_empty'),'$.code')=2 AND instr(json_extract(readfile('cs6_p2_plan_empty'),'$.error'),'invalid --effort')>0 AND json_extract(readfile('cs6_p2_plan_eq'),'$.code')=2"
checks=$((checks + 1))

# --- Cold Stress #7 regression suite (all 5 findings) ---
# CS7-1 (P1 #1): Cold pick with active 429 (no prior quota, fresh cache dir) immediately enforces cooldown;
# zero-transcript cold pick creates no spurious cache file.
mkdir -p cs7_r1/p cs7_r1/empty_p
cs7_ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"timestamp":"%s","type":"assistant","isApiErrorMessage":true,"error":"rate_limit_error 429","message":{"id":"cs7_m1","model":"claude-opus-5-6","usage":{"input_tokens":50,"output_tokens":10},"content":[]}}\n' "$cs7_ts" >cs7_r1/p/run.jsonl
XDG_CACHE_HOME="$root/cs7_r1/cache_cli" "$bin" pick --instance "p:claude:$root/cs7_r1/p" --lang blood --json >cs7_r1_pick
check_sql "json_extract(readfile('cs7_r1_pick'),'$.status')='unavailable' AND json_extract(readfile('cs7_r1_pick'),'$.model')=''"
[ -f "$root/cs7_r1/cache_cli/broute/quota-cache.json" ] || { echo "CS7-1 expected cache populated"; exit 1; }
printf '%s\n' '{"jsonrpc":"2.0","id":1801,"method":"tools/call","params":{"name":"broute_pick","arguments":{"lang":"blood"}}}' | XDG_CACHE_HOME="$root/cs7_r1/cache_mcp" "$bin" mcp --instance "p:claude:$root/cs7_r1/p" >cs7_r1_mcp_raw
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('cs7_r1_mcp_raw'),'$.result.content[0].text');" >cs7_r1_mcp
check_sql "json_extract(readfile('cs7_r1_mcp'),'$.status')='unavailable' AND json_extract(readfile('cs7_r1_mcp'),'$.model')=''"
XDG_CACHE_HOME="$root/cs7_r1/cache_empty" "$bin" pick --instance "p:claude:$root/cs7_r1/empty_p" --lang blood --json >cs7_r1_empty
check_sql "json_extract(readfile('cs7_r1_empty'),'$.model')='claude-opus-5-6'"
[ ! -f "$root/cs7_r1/cache_empty/broute/quota-cache.json" ] || { echo "CS7-1 zero-transcript pick must not create cache"; exit 1; }
checks=$((checks + 3))

# CS7-2 (P1 #2): 5h boundary (now - 17997s) & 7d boundary (now - 604797s) expiry + append after expiry -> cached matches --no-cache!
mkdir -p cs7_r2/p5 cs7_r2/p7 cs7_r2/p5_app
cs7_ts_5h=$(sqlite3 -init /dev/null :memory: "SELECT strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-17997 seconds');")
cs7_ts_7d=$(sqlite3 -init /dev/null :memory: "SELECT strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-604797 seconds');")
printf '{"timestamp":"%s","type":"assistant","message":{"id":"e5","model":"claude-opus-5-6","usage":{"input_tokens":50,"output_tokens":10},"content":[]}}\n' "$cs7_ts_5h" >cs7_r2/p5/run.jsonl
printf '{"timestamp":"%s","type":"assistant","message":{"id":"e7","model":"claude-opus-5-6","usage":{"input_tokens":70,"output_tokens":10},"content":[]}}\n' "$cs7_ts_7d" >cs7_r2/p7/run.jsonl
printf '{"timestamp":"%s","type":"assistant","message":{"id":"ea1","model":"claude-opus-5-6","usage":{"input_tokens":50,"output_tokens":10},"content":[]}}\n' "$cs7_ts_5h" >cs7_r2/p5_app/run.jsonl
XDG_CACHE_HOME="$root/cs7_r2/c5" "$bin" quota --instance "p:claude:$root/cs7_r2/p5" --json >cs7_r2_5h_0
XDG_CACHE_HOME="$root/cs7_r2/c7" "$bin" quota --instance "p:claude:$root/cs7_r2/p7" --json >cs7_r2_7d_0
XDG_CACHE_HOME="$root/cs7_r2/ca" "$bin" quota --instance "p:claude:$root/cs7_r2/p5_app" --json >cs7_r2_app_0
check_sql "json_extract(readfile('cs7_r2_5h_0'),'$.total_tokens_5h')=60 AND json_extract(readfile('cs7_r2_7d_0'),'$.total_tokens_7d')=80 AND json_extract(readfile('cs7_r2_app_0'),'$.total_tokens_5h')=60"
sleep 4
cs7_ts_now2=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"timestamp":"%s","type":"assistant","message":{"id":"ea2","model":"claude-opus-5-6","usage":{"input_tokens":20,"output_tokens":5},"content":[]}}\n' "$cs7_ts_now2" >>cs7_r2/p5_app/run.jsonl
XDG_CACHE_HOME="$root/cs7_r2/c5" "$bin" quota --instance "p:claude:$root/cs7_r2/p5" --json >cs7_r2_5h_1
XDG_CACHE_HOME="$root/cs7_r2/c5" "$bin" quota --no-cache --instance "p:claude:$root/cs7_r2/p5" --json >cs7_r2_5h_nc
XDG_CACHE_HOME="$root/cs7_r2/c7" "$bin" quota --instance "p:claude:$root/cs7_r2/p7" --json >cs7_r2_7d_1
XDG_CACHE_HOME="$root/cs7_r2/c7" "$bin" quota --no-cache --instance "p:claude:$root/cs7_r2/p7" --json >cs7_r2_7d_nc
XDG_CACHE_HOME="$root/cs7_r2/ca" "$bin" quota --instance "p:claude:$root/cs7_r2/p5_app" --json >cs7_r2_app_1
XDG_CACHE_HOME="$root/cs7_r2/ca" "$bin" quota --no-cache --instance "p:claude:$root/cs7_r2/p5_app" --json >cs7_r2_app_nc
check_sql "json_extract(readfile('cs7_r2_5h_1'),'$.total_tokens_5h')=0 AND json_extract(readfile('cs7_r2_5h_1'),'$.total_tokens_5h')=json_extract(readfile('cs7_r2_5h_nc'),'$.total_tokens_5h') AND json_extract(readfile('cs7_r2_5h_1'),'$.total_tokens_7d')=60 AND json_extract(readfile('cs7_r2_7d_1'),'$.total_tokens_7d')=0 AND json_extract(readfile('cs7_r2_7d_1'),'$.total_tokens_7d')=json_extract(readfile('cs7_r2_7d_nc'),'$.total_tokens_7d') AND json_extract(readfile('cs7_r2_app_1'),'$.total_tokens_5h')=25 AND json_extract(readfile('cs7_r2_app_1'),'$.total_tokens_5h')=json_extract(readfile('cs7_r2_app_nc'),'$.total_tokens_5h') AND json_extract(readfile('cs7_r2_app_1'),'$.cache_incremental')=0"
checks=$((checks + 2))

# CS7-3 (P1 #3): Same-size + touch -r mtime-preserved edit (60->90 and 429 injection) detected immediately!
mkdir -p cs7_r3/p cs7_r3/cache
printf 'ref\n' >cs7_r3/ref
cs7_r3_60=$(printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":50,"output_tokens":10},"content":[]}}' "$cs7_ts_now2")
cs7_r3_90=$(printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":80,"output_tokens":10},"content":[]}}' "$cs7_ts_now2")
cs7_r3_429_base=$(printf '{"timestamp":"%s","type":"assistant","isApiErrorMessage":true,"error":"429","message":{"id":"m1","model":"claude-opus-5-6","content":[]}}' "$cs7_ts_now2")
cs7_pad_n=$(( ${#cs7_r3_60} - ${#cs7_r3_429_base} ))
cs7_pad=$(printf "%${cs7_pad_n}s" "")
cs7_r3_429=$(printf '{"timestamp":"%s","type":"assistant","isApiErrorMessage":true,"error":"429%s","message":{"id":"m1","model":"claude-opus-5-6","content":[]}}' "$cs7_ts_now2" "$cs7_pad")
printf '%s\n' "$cs7_r3_60" >cs7_r3/p/run.jsonl
touch -r cs7_r3/ref cs7_r3/p/run.jsonl
XDG_CACHE_HOME="$root/cs7_r3/cache" "$bin" quota --instance "p:claude:$root/cs7_r3/p" --json >cs7_r3_q0
printf '%s\n' "$cs7_r3_90" >cs7_r3/p/run.jsonl
touch -r cs7_r3/ref cs7_r3/p/run.jsonl
XDG_CACHE_HOME="$root/cs7_r3/cache" "$bin" quota --instance "p:claude:$root/cs7_r3/p" --json >cs7_r3_q1
printf '%s\n' "$cs7_r3_429" >cs7_r3/p/run.jsonl
touch -r cs7_r3/ref cs7_r3/p/run.jsonl
XDG_CACHE_HOME="$root/cs7_r3/cache" "$bin" pick --instance "p:claude:$root/cs7_r3/p" --lang blood --json >cs7_r3_pick
check_sql "json_extract(readfile('cs7_r3_q0'),'$.total_tokens_5h')=60 AND json_extract(readfile('cs7_r3_q1'),'$.total_tokens_5h')=90 AND json_extract(readfile('cs7_r3_pick'),'$.status')='unavailable' AND json_extract(readfile('cs7_r3_pick'),'$.model')=''"
checks=$((checks + 1))

# CS7-4 (P2 #4): MCP rejects invalid JSON-RPC 2.0 envelopes with -32600.
printf '%s\n%s\n%s\n' \
    '{"jsonrpc":"1.0","id":1,"method":"ping"}' \
    '{"jsonrpc":"2.0","id":true,"method":"ping"}' \
    '{"jsonrpc":"2.0","id":2,"method":"ping"}' \
    | "$bin" mcp >cs7_r4_out
sed -n '1p' cs7_r4_out >cs7_r4_1
sed -n '2p' cs7_r4_out >cs7_r4_2
sed -n '3p' cs7_r4_out >cs7_r4_3
check_sql "json_extract(readfile('cs7_r4_1'),'$.error.code')=-32600 AND json_extract(readfile('cs7_r4_2'),'$.error.code')=-32600 AND json_extract(readfile('cs7_r4_3'),'$.error') IS NULL AND json_extract(readfile('cs7_r4_3'),'$.id')=2"
checks=$((checks + 1))

# CS7-5 (P3 #5): doctor --usage-snapshot <missing> and --matrix <missing> exit 1 with error status.
set +e
"$bin" doctor --usage-snapshot "$root/cs7_missing_usage.json" --json >cs7_r5_u
cs7_rc_u=$?
"$bin" doctor --matrix "$root/cs7_missing_matrix.json" --json >cs7_r5_m
cs7_rc_m=$?
set -e
[ "$cs7_rc_u" -eq 1 ] && [ "$cs7_rc_m" -eq 1 ] || { echo "CS7-5 expected exit 1, got $cs7_rc_u $cs7_rc_m"; exit 1; }
check_sql "json_extract(readfile('cs7_r5_u'),'$.status')='error' AND json_extract(readfile('cs7_r5_m'),'$.status')='error'"
checks=$((checks + 1))

# CS8-1 (P1 #1): Incremental scans deduplicate replayed message.id beyond 4 messages (500 -> 500 -> 500 == --no-cache).
mkdir -p cs8_r1/a cs8_r1/cache
cs8_ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
: >cs8_r1/a/run.jsonl
for cs8_i in 1 2 3 4 5; do
    printf '{"timestamp":"%s","type":"assistant","message":{"id":"m%s","model":"claude-opus-5-6","usage":{"input_tokens":80,"output_tokens":20},"content":[]}}\n' "$cs8_ts" "$cs8_i" >>cs8_r1/a/run.jsonl
done
XDG_CACHE_HOME="$root/cs8_r1/cache" "$bin" quota --instance "a:claude:$root/cs8_r1/a" --json >cs8_r1_q0
printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":80,"output_tokens":20},"content":[]}}\n' "$cs8_ts" >>cs8_r1/a/run.jsonl
XDG_CACHE_HOME="$root/cs8_r1/cache" "$bin" quota --instance "a:claude:$root/cs8_r1/a" --json >cs8_r1_q1
XDG_CACHE_HOME="$root/cs8_r1/cache" "$bin" quota --no-cache --instance "a:claude:$root/cs8_r1/a" --json >cs8_r1_q1_nc
printf '{"timestamp":"%s","type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":80,"output_tokens":20},"content":[]}}\n' "$cs8_ts" >>cs8_r1/a/run.jsonl
XDG_CACHE_HOME="$root/cs8_r1/cache" "$bin" quota --instance "a:claude:$root/cs8_r1/a" --json >cs8_r1_q2
check_sql "json_extract(readfile('cs8_r1_q0'),'$.total_tokens_5h')=500 AND json_extract(readfile('cs8_r1_q1'),'$.total_tokens_5h')=500 AND json_extract(readfile('cs8_r1_q1'),'$.cache_incremental')=1 AND json_extract(readfile('cs8_r1_q1_nc'),'$.total_tokens_5h')=500 AND json_extract(readfile('cs8_r1_q2'),'$.total_tokens_5h')=500 AND json_extract(readfile('cs8_r1_q2'),'$.cache_incremental')=1"
checks=$((checks + 1))

# CS8-2 (P1 #2): --no-quota-cache on pick and plan enforces active 429 cooldowns without reading/writing cache files.
mkdir -p cs8_r2/a cs8_r2/cache
printf '{"timestamp":"%s","type":"assistant","isApiErrorMessage":true,"error":"429 rate limit exceeded","message":{"id":"rl1","model":"claude-opus-5-6","content":[]}}\n' "$cs8_ts" >cs8_r2/a/run.jsonl
XDG_CACHE_HOME="$root/cs8_r2/cache" "$bin" pick --instance "a:claude:$root/cs8_r2/a" --lang blood --json --no-quota-cache >cs8_r2_pick
XDG_CACHE_HOME="$root/cs8_r2/cache" "$bin" plan --tasks "build blood parser" --instance "a:claude:$root/cs8_r2/a" --lang blood --json --no-quota-cache >cs8_r2_plan
[ ! -e "$root/cs8_r2/cache/broute/quota-cache.json" ] && [ ! -e "$root/cs8_r2/cache/broute/quota-cache.json.pick" ] || { echo "CS8-2 unexpected cache file written under --no-quota-cache"; exit 1; }
check_sql "json_extract(readfile('cs8_r2_pick'),'$.status')='unavailable' AND json_extract(readfile('cs8_r2_pick'),'$.model')='' AND json_extract(readfile('cs8_r2_plan'),'$.assignments[0].builder.status')='unassigned' AND json_extract(readfile('cs8_r2_plan'),'$.assignments[0].builder.model')=''"
checks=$((checks + 1))

# CS8-3 (P2 #3): Paginated Read (offset 0/200/400/600, limit 200) triggers no READ_LOOP; repeated same-slice Read still triggers READ_LOOP.
mkdir -p cs8_r3
printf '{"timestamp":"%s","type":"user","message":{"role":"user","content":"Implement auth middleware in a.ts"}}\n' "$cs8_ts" >cs8_r3/paged.jsonl
for cs8_off in 0 200 400 600; do
    printf '{"timestamp":"%s","type":"assistant","message":{"id":"p_%s","model":"claude-opus-5-6","content":[{"type":"tool_use","id":"tu_%s","name":"Read","input":{"file_path":"a.ts","offset":%s,"limit":200}}]}}\n' "$cs8_ts" "$cs8_off" "$cs8_off" "$cs8_off" >>cs8_r3/paged.jsonl
done
printf '{"timestamp":"%s","type":"user","message":{"role":"user","content":"Implement auth middleware in a.ts"}}\n' "$cs8_ts" >cs8_r3/stuck.jsonl
for cs8_i in 1 2 3 4; do
    printf '{"timestamp":"%s","type":"assistant","message":{"id":"s_%s","model":"claude-opus-5-6","content":[{"type":"tool_use","id":"ts_%s","name":"Read","input":{"file_path":"a.ts","offset":200,"limit":200}}]}}\n' "$cs8_ts" "$cs8_i" "$cs8_i" >>cs8_r3/stuck.jsonl
done
"$bin" spin-check --session "$root/cs8_r3/paged.jsonl" --hours 0 --json >cs8_r3_paged
"$bin" spin-check --session "$root/cs8_r3/stuck.jsonl" --hours 0 --json >cs8_r3_stuck
check_sql "json_array_length(readfile('cs8_r3_paged'),'$.alerts')=0 AND json_array_length(readfile('cs8_r3_stuck'),'$.alerts')>=1 AND json_extract(readfile('cs8_r3_stuck'),'$.alerts[0].kind')='READ_LOOP'"
checks=$((checks + 1))

# CS8-4 (P2 #4): Strict JSON-RPC 2.0 trailing-garbage (-32700), params type (-32602), and ID-bearing notification (-32600).
printf '%s\n%s\n%s\n%s\n' \
    '{"jsonrpc":"2.0","id":1,"method":"ping"}x' \
    '{"jsonrpc":"2.0","id":2,"method":"ping","params":false}' \
    '{"jsonrpc":"2.0","id":3,"method":"notifications/initialized"}' \
    '{"jsonrpc":"2.0","id":4,"method":"ping"}' \
    | "$bin" mcp >cs8_r4_out
sed -n '1p' cs8_r4_out >cs8_r4_1
sed -n '2p' cs8_r4_out >cs8_r4_2
sed -n '3p' cs8_r4_out >cs8_r4_3
sed -n '4p' cs8_r4_out >cs8_r4_4
check_sql "json_extract(readfile('cs8_r4_1'),'$.error.code')=-32700 AND json_extract(readfile('cs8_r4_2'),'$.error.code')=-32602 AND json_extract(readfile('cs8_r4_2'),'$.id')=2 AND json_extract(readfile('cs8_r4_3'),'$.error.code')=-32600 AND json_extract(readfile('cs8_r4_3'),'$.id')=3 AND json_extract(readfile('cs8_r4_4'),'$.error') IS NULL AND json_extract(readfile('cs8_r4_4'),'$.id')=4"
checks=$((checks + 1))

# CS8-5 (P2 #5): doctor --alerts-dir <regular-file> exits 1 with spin_alerts error.
printf '# regular file\n' >cs8_r5_file.md
set +e
"$bin" doctor --alerts-dir "$root/cs8_r5_file.md" --json >cs8_r5_out
cs8_rc=$?
set -e
[ "$cs8_rc" -eq 1 ] || { echo "CS8-5 expected exit 1, got $cs8_rc"; exit 1; }
check_sql "json_extract(readfile('cs8_r5_out'),'$.status')='error' AND EXISTS (SELECT 1 FROM json_each(readfile('cs8_r5_out'),'$.checks') WHERE json_extract(value,'$.name')='spin_alerts' AND json_extract(value,'$.status')='error')"
checks=$((checks + 1))

printf 'SOTA doctor, explain, cross-audit, plan, matrix, MCP, all 10 audit regressions, all 4 stress-polish, Stress Test #2, Stress Test #3, QA Audit, Stress Test #4, QA-12, QA-13, Cold Stress #5, QA-14, Cold Stress #6, Cold Stress #7, and Cold Stress #8 checks passed\n'
printf 'PASS %s release checks\n' "$checks"
