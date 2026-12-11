#!/usr/bin/env bash
# Summarise the last 24 hours of Gufo work for Homepage and Gatus. llama-swap
# starts Gufo only while a model is loaded, and each start resets the Gufo
# counters. So each run stores the counter deltas since the previous run, and
# the summary adds up the deltas of the last 24 hours.

set -euo pipefail

dir="${GUFO_STATUS_DIR}"
state="${dir}/samples.json"
metrics="$(mktemp)"
trap 'rm -f "${metrics}"' EXIT

[[ -f "${state}" ]] || echo '{}' > "${state}"

# /running gives the upstream URL of each model, so the scrape goes straight to
# Gufo. A request through llama-swap would load a model that is not running.
# The launcher name marks the Gufo models, because llama.cpp serves the
# embedding model. When either request fails, this run is unreachable and
# keeps the previous state, so the next scrape does not count the whole
# counters again.
model="idle"
: > "${metrics}"
if running=$(curl -fsS --max-time 5 "${GUFO_STATUS_LLAMA_SWAP}/running"); then
  upstream=$(jq -r '.running[]? | select(.state == "ready" and (.cmd | contains("gufo-launch"))) | "\(.model) \(.proxy)"' <<< "${running}" |
    head -n 1)
  if [[ -n "${upstream}" ]]; then
    if curl -fsS --max-time 5 "${upstream#* }/metrics" > "${metrics}"; then
      model="${upstream%% *}"
    else
      model="unreachable"
      : > "${metrics}"
    fi
  fi
else
  model="unreachable"
fi

jq -n \
  --arg model "${model}" \
  --rawfile metrics "${metrics}" \
  --slurpfile state "${state}" \
  --argjson now "$(date +%s)" \
  --arg updated "$(date -u +%FT%TZ)" '
  {
    requests: "gufo_request_success_total",
    prompt_tokens: "llamacpp:prompt_tokens_total",
    generated_tokens: "llamacpp:tokens_predicted_total",
    generation_seconds: "llamacpp:tokens_predicted_seconds_total",
    drafted_tokens: "llamacpp:spec_decode_num_draft_tokens_total",
    accepted_tokens: "llamacpp:spec_decode_num_accepted_tokens_total"
  } as $series
  # Sum the samples of each series, so the labelled request counter counts
  # every finish reason.
  | ($metrics | split("\n")
      | map(select(startswith("#") | not) | capture("^(?<name>[^{ ]+)(\\{[^}]*\\})? (?<value>\\S+)$")?)
      | group_by(.name) | map({key: .[0].name, value: (map(.value | tonumber? // 0) | add)}) | from_entries
    ) as $scraped
  | ($series | with_entries(.value = $scraped[.value]) | with_entries(select(.value != null))) as $counters
  | ($state[0]) as $prev
  # A counter below its previous value, or a different model, means Gufo
  # restarted, so the whole new value is the delta. An idle run stores no
  # counters, so the next start counts from zero.
  | (if $model == "idle" or $model == "unreachable" then null
     else $counters | with_entries(
       ($prev.counters[.key] // null) as $old
       | .value = (if $prev.model != $model or $old == null or .value < $old then .value else .value - $old end))
     end) as $delta
  | ([($prev.samples // [])[] | select(.time > $now - 86400)]
     + (if $delta == null then [] else [$delta + {time: $now}] end)) as $samples
  | ($series | with_entries(.key as $k | .value = ($samples | map(.[$k] // 0) | add // 0))) as $total
  | {
      state: (if $model == "unreachable" then $prev
        else {model: $model, counters: (if $model == "idle" then null else $counters end), samples: $samples} end),
      status: {
        model: $model,
        requests_24h: $total.requests,
        prompt_tokens_24h: $total.prompt_tokens,
        generated_tokens_24h: $total.generated_tokens,
        gen_tps_24h: (if $total.generation_seconds > 0 then $total.generated_tokens / $total.generation_seconds * 10 | round / 10 else 0 end),
        drafted_tokens_24h: $total.drafted_tokens,
        accepted_tokens_24h: $total.accepted_tokens,
        draft_acceptance_24h: (if $total.drafted_tokens > 0 then $total.accepted_tokens / $total.drafted_tokens * 1000 | round / 10 else 0 end),
        missing_metrics: (if $model == "idle" or $model == "unreachable" then [] else [$series[] | select($scraped[.] == null)] end),
        updated: $updated
      }
    }
' > "${dir}/run.json.tmp"

jq '.state' "${dir}/run.json.tmp" > "${state}.tmp"
jq '.status' "${dir}/run.json.tmp" > "${dir}/status.json.tmp"
rm -f "${dir}/run.json.tmp"
mv "${state}.tmp" "${state}"
mv "${dir}/status.json.tmp" "${dir}/status.json"
