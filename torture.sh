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
printf '%s\n' '{"id":1,"method":"tools/call","params":{"name":"broute_pick","arguments":{"role":"security_review","lang":"blood","quota_json":"tiny.json"}}}' | "$bin" mcp >response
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
printf '%s\n' '{"id":1,"method":"tools/call","params":{"name":"broute_pick","arguments":{"role":"worker","lang":"vue"}}}' | "$bin" mcp >response
sqlite3 -init /dev/null :memory: "SELECT json_extract(readfile('response'),'$.result.content[0].text');" >mcp
for key in model provider_instance_id quota_headroom_pct status quota_source resets_at sample_n; do
    check_sql "json_extract(readfile('cli'),'$.$key')=json_extract(readfile('mcp'),'$.$key')"
done
check_sql "json_extract(readfile('mcp'),'$.sample_n')=1 AND json_extract(readfile('mcp'),'$.resets_in_min')>0 AND json_extract(readfile('mcp'),'$.quota_cache_age_s')>=0"
printf '%s\n' '{"id":2,"method":"tools/call","params":{"name":"broute_quota","arguments":{"compact":true}}}' | "$bin" mcp >response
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
printf 'SOTA doctor, explain, cross-audit, plan, matrix and MCP checks passed\n'
printf 'PASS %s release checks\n' "$checks"
