#!/bin/bash
#
# Run the evaluation bank against the deployed API.
#
# A VERSION THAT ALREADY HAS EXECUTIONS RUNS ALMOST NOTHING
# text2sql-eval.py skips any evaluation that already has a live execution row for the same
# API_VERSION, the same three models and the same LANG (the `strnotinbase` subquery, around
# line 372). Two ways out. Either bump strapiversion, which opens a clean namespace and keeps
# the previous version's runs as a comparison point, or retire the old rows with
# maintenance/eval-executions-retirer-1-1-17.sql. The bump is simpler and is what the repo
# convention asks for anyway once a data/ prompt has changed. Without either, this script
# reports a suspiciously fast, suspiciously empty pass.
#
# THE FIVE MODELS EACH OPEN A NAMESPACE (FASTAPI-TEXT2SQL-234, 2026-09-25)
# RESULT_ENTITY_MODEL and ANSWER_SINGLE_VALUE_MODEL have their own columns in
# T_WC_T2S_EVALUATION_EXECUTION. The skip rule and the run folder are keyed on all five: a run
# that moves only one of them is measured in full and lands in its own folder, suffixed
# _re-<model> and/or _asv-<model>. Rows written before the columns existed carry NULL and count
# as the default gpt-4o, so the baseline folders keep their three-model names. The migration
# archive/migrate-evaluation-execution-late-models.sql must have run before this evaluator.
#
# THE INSTANCE IS NAMED, NOT DERIVED FROM THE VERSION (TEXT2SQL-EVAL-011, 2026-12-17)
# Four instances run side by side (blue 8186, green 8187, violet 8188, brown 8189) and any of
# them may serve any version. Name the one to measure: API_INSTANCE=violet (resolved through
# TEXT2SQL_API_INSTANCES of .env, on the host of TEXT2SQL_API_URL), or API_BASE_URL=http://host:port.
# Left empty, the old rule applies with a warning: an even patch on API_PORT_BLUE, an odd one on
# API_PORT_GREEN, which never reaches violet or brown. The pre-flight shows the instance the
# target reports, and the evaluator stops before its first question when the target serves
# another version than API_VERSION, or is another instance than API_INSTANCE.
#
# LANGUAGE
# "*" runs English and French in the same pass, one row per evaluation and per language.
# "en" or "fr" restricts it. The bank holds ~1444 evaluations, so "*" is roughly 2900 API
# calls at about 28k prompt tokens each: budget the wall-clock and the spend accordingly.
#
# THE STRONGER-MODEL ESCALATION IS ON, AND IT ALWAYS WAS
# COMPLEX_QUESTION_PROCESSING allows the API to retry once with the stronger model when the
# primary pipeline fails. It fired on 46 of 1784 executions (2.6 %) in campaign 001.001.018.
# Keep it on for any campaign meant to reflect production, and for the descriptive questions
# that cannot be answered any other way (a film recalled by its plot, with no title and no
# entity to extract). Turn it off only to measure the primary pipeline alone.
#
# CACHE
# The evaluator always sends retrieve_from_cache=false (hardcoded, text2sql-eval.py:580), so
# a run always measures the prompt and never the cache. STORE_TO_CACHE below only decides
# whether the results are written back. Storing warms the production cache with fresh
# answers; not storing keeps the cache free of evaluation-driven entries.
#
# Everything can be overridden from the environment without editing this file:
#   EVAL_LANGUAGE=fr ./text2sql-eval.sh
#   API_VERSION=1.1.19 EVAL_LANGUAGE='*' ./text2sql-eval.sh
#   API_INSTANCE=violet API_VERSION=1.1.21 ./text2sql-eval.sh
#   TEXT2SQL_MODEL=gpt-5.6-terra API_VERSION=1.1.19 ./text2sql-eval.sh   # AFTER the baseline
#   FLEX_PROCESSING=--no-flex-processing ./text2sql-eval.sh              # standard OpenAI tier, full price
#
# THE LANGUAGE VARIABLE IS EVAL_LANGUAGE, NOT LANGUAGE
# LANGUAGE is the gettext locale list ("en_US:en") on any machine whose locale sets it, and
# ${LANGUAGE:-*} would then silently hand "en_US:en" to the evaluator, which is neither "en",
# "fr" nor "*". The old name is still honoured, but only when it holds one of those values.
#
# NOTHING IS LAUNCHED WITHOUT A TYPED "yes"
# A full two-language run is hours of wall-clock and around $150 on gpt-4o. So the script first
# builds the image, runs a read-only pre-flight inside it (what is left to run, what the target
# API answers, whether the eval clone is behind origin, which scheduled tasks are still armed), prints it all,
# and waits for the word "yes". Anything else aborts. With no terminal attached (cron, nohup)
# it aborts too, unless EVAL_CONFIRM=yes is set.
# EXCEPTION, a rescore-only run (Philippe, 2026-09-25): when the pre-flight counts zero API calls
# left AND zero bank rows to translate, the run spends no LLM token at all. It only purges the
# soft-deleted executions, rescores (phase 20) and re-exports (phases 30-32), which is exactly
# what follows an assertion correction. Then it launches without asking.
#
# THE DEFAULTS WERE THE BASELINE RUN UNTIL 2026-10-03
# Since LLM-TASKS-010, entity extraction and text-to-SQL default to gpt-6-sol like the API, so a
# bare run measures production. The baseline below is now launched with
# ENTITY_EXTRACTION_MODEL=gpt-4o TEXT2SQL_MODEL=gpt-4o. What follows is the 2026-09-14 reasoning.
# Five times gpt-4o on 1.1.19, launched with no variable at all: `./text2sql-eval.sh`.
# It is owed for two reasons at once. The prompts moved a lot since the 001.001.018
# reference (data/text_to_sql.md +10.5 % over 6 commits, data/entity_extraction.md +18.9 %
# over 2, the last on 2026-09-14), so the 78.5 % / 82.0 % pass rates describe a pipeline
# that no longer exists, and the work of -230, -237, -238, -239, -249 and -255 has never
# been scored end to end. Until this run exists, a model comparison has nothing to be read
# against: moving a model now would move the prompt and the model at once, and a bad result
# could not be attributed to either. gpt-4o is the right side of the comparison precisely
# because it carries the long history on all five tasks.

# --- Run log on the host (VPS-wide convention, first in sqlite-plex-to-tmdb/sqlite.sh) ---
# `docker run -d --rm` sent the container's output to Docker's log driver, and --rm
# destroyed it on exit: after a crash there was nothing left to read. f_runlogged runs
# the container in the FOREGROUND of a backgrounded block whose output goes to
#   /home/debian/docker/shared_data/logs/<process>/<YYYYMMDD-HHMMSS>.log   (kept 30 days)
#   /home/debian/docker/shared_data/logs/<process>/latest.log              (the last run)
# The last line is "=== <process> exited with status N at <date> ===": the ops dashboard
# of data-monitoring reads it (N > 0 = FAILED). `docker logs -f <name>` still works
# while the container runs; `tail -f .../latest.log` works during and after.
# Usage: f_runlogged <process> <docker run arguments, without -d>
f_runlogged() {
    local process="$1"; shift
    local dir="/home/debian/docker/shared_data/logs/$process"
    local log name="" prev="" arg
    mkdir -p "$dir"
    log="$dir/$(date '+%Y%m%d-%H%M%S').log"
    : > "$log"
    ln -sfn "$log" "$dir/latest.log"
    find "$dir" -maxdepth 1 -type f -name '*.log' -mtime +30 -delete 2>/dev/null
    for arg in "$@"; do [ "$prev" = "--name" ] && name="$arg"; prev="$arg"; done
    {
        trap '' HUP
        echo "=== $process started $(date '+%Y-%m-%d %H:%M:%S') ==="
        # setsid -w: the docker client gets its own session, away from the terminal that
        # launched it. Attached (no -d), it forwards every signal to the container, so a
        # Ctrl+C meant for `docker logs -f` killed the run too (wikidata-crawler, 2026-11-28,
        # status 130 after 35 s). -w waits and keeps the exit status for the last log line.
        setsid -w docker run -e PYTHONUNBUFFERED=1 "$@"
        status=$?
        echo "=== $process exited with status $status at $(date '+%Y-%m-%d %H:%M:%S') ==="
    } >> "$log" 2>&1 < /dev/null &
    disown 2>/dev/null
    # Return once the container exists, so a `docker ps` guard or a `docker logs -f`
    # right after this call sees it (60 s at most).
    if [ -n "$name" ]; then
        for _ in $(seq 1 60); do
            [ -n "$(docker ps -a -q -f name="^${name}$")" ] && break
            sleep 1
        done
    fi
    echo "$process: container started in the background, run log $log"
}

set -u

API_VERSION=${API_VERSION:-1.1.21}
API_INSTANCE=${API_INSTANCE:-}
API_BASE_URL=${API_BASE_URL:-}
# See the header: LANGUAGE is only trusted when it holds one of our three values.
if [ -n "${EVAL_LANGUAGE:-}" ]; then
    :
elif [ "${LANGUAGE:-}" = "en" ] || [ "${LANGUAGE:-}" = "fr" ] || [ "${LANGUAGE:-}" = "*" ]; then
    EVAL_LANGUAGE=$LANGUAGE
else
    EVAL_LANGUAGE='*'
fi
# LLM-TASKS-010 (2026-10-03): the first two follow the API defaults (gpt-6-sol). For the gpt-4o
# baseline: ENTITY_EXTRACTION_MODEL=gpt-4o TEXT2SQL_MODEL=gpt-4o ./text2sql-eval.sh
ENTITY_EXTRACTION_MODEL=${ENTITY_EXTRACTION_MODEL:-gpt-6-sol}
# GPT-6-008 (2026-11-10): gpt-6.1-terra was the API default for a few hours, reverted for latency.
TEXT2SQL_MODEL=${TEXT2SQL_MODEL:-gpt-6-sol}
# Follows the API default (strcomplexquestionmodeldefault in fastapi-text2sql/text2sql.py), so a
# campaign without COMPLEX_MODEL measures what the clients get: gpt-6.2-sol since 2026-12-10.
# The API had moved on 2026-11-25 and this default stayed on gpt-6.1-sol for two weeks: the
# full campaign of 1.1.21 (2026-11-30) and the baseline of the riddles lot (2026-12-10) ran on
# a model production no longer used. gpt-6.1-sol from GPT-6-007 (2026-10-17), gpt-4o before.
# The model is part of the namespace: runs made on gpt-6.1-sol keep their rows and their export
# folder (..._gpt-6-1-sol_...); to resume or compare them, set COMPLEX_MODEL=gpt-6.1-sol. The
# escalated subset still reads its baseline from SUBSET_BASELINE_COMPLEX_MODEL (gpt-4o).
COMPLEX_MODEL=${COMPLEX_MODEL:-gpt-6.2-sol}
# FASTAPI-TEXT2SQL-232: the answer-entity classifier and the single-value answerer. Read the
# header before changing either on a version that already carries executions.
# LLM-TASKS-003 (2026-10-03): follows the API default (gpt-6-luna, GPT-6-003). gpt-4o baseline:
# RESULT_ENTITY_MODEL=gpt-4o.
RESULT_ENTITY_MODEL=${RESULT_ENTITY_MODEL:-gpt-6-luna}
# FASTAPI-TEXT2SQL-331 (2026-10-15): the task is gone from the API; this is a namespace label only.
ANSWER_SINGLE_VALUE_MODEL=${ANSWER_SINGLE_VALUE_MODEL:-gpt-4o}
STORE_TO_CACHE=${STORE_TO_CACHE:---store-to-cache}
# FASTAPI-TEXT2SQL-256. True, because that is what the run has always done: the evaluator
# hard-coded complex_question_processing=True while the old flag sent a field the API does
# not declare, so the default said "no" and the run said "yes". The flag now drives the real
# switch. The former variable name still works if it is set.
COMPLEX_QUESTION_PROCESSING=${COMPLEX_QUESTION_PROCESSING:-${COMPLEX_MODEL_USED:---complex-question-processing}}
# TEXT2SQL-EVAL-002 (2026-10-18). --flex-processing asks the API for OpenAI Flex processing on
# its GPT-5.x and GPT-6 calls: billed at Batch API rates, half the standard price, but slower.
# The API retries a Flex call refused for lack of capacity (429), then sends it once at the
# standard tier, so the run always reaches its end. Not part of the namespace: a Flex run skips
# the questions already run at the standard tier with the same models, and vice versa.
# Needs archive/migrate-evaluation-execution-flex-processing.sql applied, and the API at TEXT2SQL-EVAL-002.
# Default since 2026-10-19 (evaluator 2.13): on when one of the run's models is a GPT-5.x or GPT-6
# (the models the API sends to Flex), off otherwise. Set it to force either way.
if [ -z "${FLEX_PROCESSING:-}" ]; then
    FLEX_PROCESSING=--no-flex-processing
    FLEX_ORIGIN="auto: no GPT-5.x/GPT-6 model in the run"
    for m in "$ENTITY_EXTRACTION_MODEL" "$TEXT2SQL_MODEL" "$COMPLEX_MODEL" "$RESULT_ENTITY_MODEL"; do
        case "$m" in
            gpt-5*|gpt-6*) FLEX_PROCESSING=--flex-processing; FLEX_ORIGIN="auto: OpenAI GPT-5.x/GPT-6 model in the run" ;;
        esac
    done
else
    FLEX_ORIGIN="set by FLEX_PROCESSING"
fi
# PROMPT-CACHING-010. The evaluator stops the run when fewer than this share of the last 20 calls
# of a cacheable task read their prompt from the provider cache: the 2026-09-27 gpt-6-sol run
# missed on 57 % of its text2sql calls and went to the end, measuring a price nobody would pay.
# 0 disables the guard.
CACHE_GUARD_MIN_HIT=${CACHE_GUARD_MIN_HIT:-0.7}
# PROVIDER-INDEP-004. The evaluator stops the run when the median text-to-SQL call, over the
# last 50, writes more than this many completion tokens or takes more than this many seconds:
# a thinking level set too high (gemini-3.8-flash at medium, 2026-12-21: 1,349 tokens and 9.8 s
# against 310 and 3.2 s for gpt-6-sol at low). 0 disables a ceiling.
# auto (2.26.12): ceilings per provider, because Claude's tokenizer counts about twice as many
# tokens: claude-* 1,200 tokens / 10 s over the last 50 calls and 900 / 8 over the run from 100
# calls; every other model 800 / 7 and 600 / 5. A number replaces the window ceiling everywhere.
REASONING_GUARD_MAX_TOKENS=${REASONING_GUARD_MAX_TOKENS:-auto}
REASONING_GUARD_MAX_SECONDS=${REASONING_GUARD_MAX_SECONDS:-auto}
# FASTAPI-TEXT2SQL-301. Limit phases 11, 20 and 32 to a subset of the bank.
#   EVAL_SUBSET=escalated   the questions the baseline escalated, plus the declared-complex ones.
#                           The baseline is THIS configuration with COMPLEX_MODEL replaced by
#                           SUBSET_BASELINE_COMPLEX_MODEL (default gpt-4o); it must exist in full.
#   EVAL_IDS=12,57,301      explicit ids;  EVAL_IDS_FILE=path  one id per line on the host (# comments).
# Example, GPT-6-007 (entity identification on Sol, everything else as production):
#   COMPLEX_MODEL=gpt-6-sol EVAL_SUBSET=escalated EVAL_LANGUAGE=en ./text2sql-eval.sh
EVAL_SUBSET=${EVAL_SUBSET:-}
EVAL_IDS=${EVAL_IDS:-}
EVAL_IDS_FILE=${EVAL_IDS_FILE:-}
SUBSET_BASELINE_COMPLEX_MODEL=${SUBSET_BASELINE_COMPLEX_MODEL:-gpt-4o}
# FASTAPI-TEXT2SQL-277. INPUT_KIND=image runs the image evaluations only (INPUT_KIND = 'image' in
# the bank): each picture is read from $SHARED_DIR/fixtures/<INPUT_IMAGE_PATH>, deposited on the
# API, then asked. VISION_IDENTIFICATION_MODEL joins the run signature (VISION_MODEL), so
# gpt-6-astra and claude-fable-5-2 are two namespaces. Example:
#   INPUT_KIND=image VISION_IDENTIFICATION_MODEL=claude-fable-5-2 ./text2sql-eval.sh
#
# GPT-6.2 against the 6.1 line (2026-11-17), three arms, each run with EVAL_LANGUAGE=en then fr:
#   entity identification slot, escalated subset, against gpt-6.1-sol (needs that baseline on the same version):
#     SUBSET_BASELINE_COMPLEX_MODEL=gpt-6.1-sol EVAL_SUBSET=escalated COMPLEX_MODEL=gpt-6.2-sol ./text2sql-eval.sh
#     SUBSET_BASELINE_COMPLEX_MODEL=gpt-6.1-sol EVAL_SUBSET=escalated COMPLEX_MODEL=gpt-6.2-astra ./text2sql-eval.sh
#   first pass, full bank (the entity identification model stayed gpt-6.1-sol, the default of the time; to
#   replay these two lines as they ran, add COMPLEX_MODEL=gpt-6.1-sol):
#     ENTITY_EXTRACTION_MODEL=gpt-6.2-sol TEXT2SQL_MODEL=gpt-6.2-sol ./text2sql-eval.sh
#     ENTITY_EXTRACTION_MODEL=gpt-6.2-astra TEXT2SQL_MODEL=gpt-6.2-astra ./text2sql-eval.sh
#   vision, against gpt-6-astra and claude-fable-5-2, then check-vision-campaign.sql:
#     INPUT_KIND=image VISION_IDENTIFICATION_MODEL=gpt-6.2-sol ./text2sql-eval.sh
#     INPUT_KIND=image VISION_IDENTIFICATION_MODEL=gpt-6.2-astra ./text2sql-eval.sh
INPUT_KIND=${INPUT_KIND:-text}
VISION_IDENTIFICATION_MODEL=${VISION_IDENTIFICATION_MODEL:-gpt-6.2-sol}
if [ "$INPUT_KIND" != "text" ] && [ "$INPUT_KIND" != "image" ]; then
    echo "ERROR: INPUT_KIND must be 'text' or 'image' (got '$INPUT_KIND')."; exit 1
fi
# TEXT2SQL-EVAL-007. CACHE_PASS=1 asks each question twice, cache read off then on, and stores
# the cached answer in its own namespace (CACHE_PASS = 1, export folder _cache). Off by default;
# needs migrate-evaluation-execution-cache-pass.sql. Text runs only. Example:
#   CACHE_PASS=1 EVAL_IDS=2935,2937,2938 API_VERSION=1.1.20 ./text2sql-eval.sh
CACHE_PASS=${CACHE_PASS:-0}
CACHE_PASS_ARGS=()
if [ "$CACHE_PASS" = "1" ]; then
    [ "$INPUT_KIND" = "text" ] || { echo "ERROR: CACHE_PASS=1 is for text runs only."; exit 1; }
    CACHE_PASS_ARGS=(--cache-pass)
fi
# PROVIDER-INDEP-004 (2026-12-14). The embeddings model of the API's ChromaDB searches, part of
# the run signature (EMBEDDING_MODEL column, export suffix _emb-): text-embedding-3-large (default,
# NULL in the rows written before the column) or gemini-embedding-2 (the <name>_gemini768 copies;
# needs migrate-evaluation-execution-embedding-model.sql and GOOGLE_API_KEY in $EVAL_HOME/.env).
# Any model for any task: every *_MODEL above takes a gemini-* name the same way. A run with no
# OpenAI call at all, Gemini everywhere:
#   ENTITY_EXTRACTION_MODEL=gemini-3.8-flash TEXT2SQL_MODEL=gemini-3.8-flash COMPLEX_MODEL=gemini-4-neon \
#   RESULT_ENTITY_MODEL=gemini-3.5-flash-lite EMBEDDING_MODEL=gemini-embedding-2 \
#   TRANSLATION_MODEL=gemini-3.8-flash ./text2sql-eval.sh
EMBEDDING_MODEL=${EMBEDDING_MODEL:-text-embedding-3-large}
# The model the evaluator itself translates untranslated bank questions with (phases 4-6).
TRANSLATION_MODEL=${TRANSLATION_MODEL:-gpt-6-sol}

EVAL_HOME=${EVAL_HOME:-$HOME/docker/text2sql-eval}
SHARED_DIR=${SHARED_DIR:-$HOME/docker/shared_data/text2sql-eval}
# EVAL_HOME is a git clone of github.com/vaugouin/text2sql-eval since the evaluator left
# fastapi-text2sql/eval (2026-10-12). The pre-flight warns when it is behind origin/main or
# carries local edits; there is no flat copy left to drift.
# Scheduled workloads to switch OFF for the duration of a run. Stopping a container is not
# enough: cron relaunches it at its next tick, in the middle of a multi-hour campaign. The house
# convention is that each repository under ~/docker carries an off.sh that writes the flag file
# CRON_OFF next to the script cron calls, which then exits at once, and an on.sh that deletes it
# (2026-10-25; before, off.sh renamed the script to <name>-off.sh). The crontab never changes;
# its ticks simply start nothing. So the pre-flight looks at every ~/docker/*/off.sh folder,
# tells from CRON_OFF which tasks are still armed, and recommends off.sh for each of them, including the ones not running right now (wikidata-crawler,
# sqlite, ...), since an idle armed task can start at any minute.
# Why it matters: the crawlers and preprocessors share the MariaDB and the CPU with the API and
# inflate every latency the campaign records, and embedding-update rewrites the ChromaDB
# collections the API resolves entities against, so it changes the ANSWERS, not only the timing.
# ONE COMMAND EACH WAY (Philippe, 2026-09-26): ~/docker/off-all.sh runs every off.sh before the
# campaign, ~/docker/on-all.sh every on.sh after it. `docker stop` alone is NOT a substitute:
# the next cron tick starts the container again. Order: off-all.sh FIRST, then stop what is
# still running, and on-all.sh once the LAST campaign of the session has ended (the evaluator
# runs detached, so nothing reminds you when it finishes except this script's last lines).
DOCKER_ROOT=${DOCKER_ROOT:-$HOME/docker}
OFF_ALL=${OFF_ALL:-$DOCKER_ROOT/off-all.sh}
ON_ALL=${ON_ALL:-$DOCKER_ROOT/on-all.sh}
# Folders never to switch off: letsencrypt renews the TLS certificate, harmless to the run and
# costly to forget.
SCHEDULED_KEEP=${SCHEDULED_KEEP:-^(letsencrypt)$}
# Measured, gpt-4o on all five tasks, v1.1.17-1.1.18 (AGENTS.md, "The six LLM tasks").
COST_PER_1000_GPT4O=50.69
SECONDS_PER_CALL=7   # 6.04 s mean end to end + evaluator overhead; TEXT2SQL_EVAL_API_CALL_DELAY_SECONDS is 0 since 2.18.5

case "$EVAL_LANGUAGE" in
    en|fr|'*') ;;
    *) echo "ERROR: EVAL_LANGUAGE must be en, fr or '*' (got '$EVAL_LANGUAGE')."; exit 1 ;;
esac
case "$STORE_TO_CACHE" in
    --store-to-cache|--no-store-to-cache) ;;
    *) echo "ERROR: STORE_TO_CACHE must be --store-to-cache or --no-store-to-cache."; exit 1 ;;
esac
case "$EVAL_SUBSET" in
    ''|escalated) ;;
    *) echo "ERROR: EVAL_SUBSET must be empty or 'escalated' (got '$EVAL_SUBSET')."; exit 1 ;;
esac
# The file is read here, on the host, so the container needs no extra mount: its ids join EVAL_IDS.
if [ -n "$EVAL_IDS_FILE" ]; then
    [ -f "$EVAL_IDS_FILE" ] || { echo "ERROR: EVAL_IDS_FILE $EVAL_IDS_FILE not found."; exit 1; }
    FILE_IDS=$(sed 's/#.*//' "$EVAL_IDS_FILE" | tr -s ' \t\r\n;' ',' | sed 's/^,*//; s/,*$//')
    EVAL_IDS=$(printf '%s' "${EVAL_IDS:+$EVAL_IDS,}$FILE_IDS" | sed 's/^,*//; s/,*$//')
fi
if [ -n "$EVAL_IDS" ] && ! printf '%s' "$EVAL_IDS" | grep -Eq '^[0-9]+(,[0-9]+)*$'; then
    echo "ERROR: EVAL_IDS must be comma-separated evaluation ids (got '$EVAL_IDS')."; exit 1
fi
case "$COMPLEX_QUESTION_PROCESSING" in
    --complex-question-processing|--no-complex-question-processing|--complex-model-used|--no-complex-model-used) ;;
    *) echo "ERROR: COMPLEX_QUESTION_PROCESSING must be --complex-question-processing or --no-complex-question-processing."; exit 1 ;;
esac
case "$FLEX_PROCESSING" in
    --flex-processing|--no-flex-processing) ;;
    *) echo "ERROR: FLEX_PROCESSING must be --flex-processing or --no-flex-processing."; exit 1 ;;
esac

if [ "$(docker ps -q -f name=text2sql-eval)" ]; then
    echo "text2sql-eval Docker container is already running."
    echo "Follow it with: docker logs -f text2sql-eval"
    exit 0
fi

cd "$EVAL_HOME" || { echo "ERROR: $EVAL_HOME not found."; exit 1; }
# Building costs nothing and the pre-flight needs the image, so it happens before the question.
# Said first, before anything is built: the scheduled tasks are switched off BEFORE the run,
# and back on AFTER it. The pre-flight below checks the first half; nothing can check the second.
echo "Before a campaign: bash $OFF_ALL   (every automated task off; docker stop alone is undone by cron)"
echo "After the LAST campaign of the session: bash $ON_ALL   (every automated task back on)"
echo
echo "Building the evaluator image..."
docker build -q -t text2sql-eval-python-app . >/dev/null || { echo "ERROR: docker build failed."; exit 1; }


# ---------------------------------------------------------------------------------------------
# Pre-flight, read-only, run inside the image so it sees the same .env, DB and API as the run.
# The Python is inline on purpose: the pre-flight stays readable in one file, next to the run it
# guards.
# ---------------------------------------------------------------------------------------------
read -r -d '' PREFLIGHT_PY <<'PYEOF'
import os
from urllib.parse import urlparse

ver = os.environ["PF_API_VERSION"]
lang = os.environ["PF_LANGUAGE"]
major, minor, patch = (int(x) for x in ver.split("."))
fver = f"{major:03d}.{minor:03d}.{patch:03d}"

# 1. The API the run will hit, resolved by the same module as text2sql-eval.py (TEXT2SQL-EVAL-011).
try:
    import requests
    import api_target
    try:
        target = api_target.resolve(os.getenv("PF_API_BASE_URL", ""), os.getenv("PF_INSTANCE", ""), ver)
    except ValueError as e:
        print(f"PF_TARGET_ERROR={e}")
        raise
    base = target["base_url"]
    print(f"PF_API_URL={base}")
    print(f"PF_TARGET_SOURCE={target['source']}")
    print(f"PF_INSTANCE_ASKED={target['instance'] or ''}")
    if target["warning"]:
        print(f"PF_TARGET_WARNING={target['warning']}")
    ident = api_target.fetch_identity(base, os.getenv("TEXT2SQL_API_KEY", ""))
    print(f"PF_API_STATUS={ident['status']}")
    print(f"PF_API_VERSION_SEEN={ident['api_version'] or 'absent'}")
    print(f"PF_INSTANCE_SEEN={ident['instance'] or 'absent'}")
    print(f"PF_BKTREES={ident['bktrees_ready']}")
    # TEXT2SQL-EVAL-002: does the API declare the flex_processing request field? Read-only.
    try:
        o = requests.get(base + "/openapi.json", timeout=15)
        print(f"PF_API_FLEX={'yes' if o.ok and 'flex_processing' in o.text else ('no' if o.ok else 'unknown')}")
    except Exception:
        print("PF_API_FLEX=unknown")
except Exception as e:
    print(f"PF_API_STATUS=unreachable ({type(e).__name__}: {e})")

# 2. What is left to run, with the same eligibility and skip rule as phase 11.
try:
    import citizenphil as cp
    cur = cp.f_getconnection().cursor()
    image_run = os.environ.get("PF_INPUT_KIND") == "image"
    elig = ("FROM T_WC_T2S_EVALUATION e WHERE e.IS_EVAL = 1 AND e.DELETED = 0 AND ("
            "(e.ASSERTIONS_QUERY_RESULT <> '' AND e.ASSERTIONS_QUERY_RESULT IS NOT NULL) OR "
            "(e.ASSERTIONS_ENTITY_EXTRACTION <> '' AND e.ASSERTIONS_ENTITY_EXTRACTION IS NOT NULL) OR "
            "(e.ASSERTIONS_SQL_QUERY <> '' AND e.ASSERTIONS_SQL_QUERY IS NOT NULL) OR "
            "(e.ASSERTIONS_VISION_IDENTIFICATION <> '' AND e.ASSERTIONS_VISION_IDENTIFICATION IS NOT NULL)) ")
    # FASTAPI-TEXT2SQL-277: same split as phase 11, image rows on an image run, the rest otherwise.
    elig += ("AND e.INPUT_KIND = 'image' AND e.INPUT_IMAGE_PATH <> '' " if image_run
             else "AND (e.INPUT_KIND IS NULL OR e.INPUT_KIND <> 'image') ")
    def late(col, val):
        # Same rule as late_models_clause() in text2sql-eval.py (-234): the default model also
        # matches the NULL of the rows written before the column existed.
        v = val.replace("'", "''")
        return f"(x.{col} = '{v}' OR x.{col} IS NULL)" if val == "gpt-4o" else f"x.{col} = '{v}'"
    vis = os.environ.get("PF_VIS", "").replace("'", "''")
    vision_x = f"AND x.VISION_MODEL = '{vis}' " if image_run else "AND x.VISION_MODEL IS NULL "
    # PROVIDER-INDEP-004: same rule as embedding_model_clause() in text2sql-eval.py, appended to
    # vision_x so the done count and the escalated subset both carry it. No column, no clause.
    cur.execute("SHOW COLUMNS FROM T_WC_T2S_EVALUATION_EXECUTION LIKE 'EMBEDDING_MODEL'")
    emb_column = bool(cur.fetchall())
    emb = os.environ.get("PF_EMB", "text-embedding-3-large").replace("'", "''")
    if emb_column:
        vision_x += (f"AND (x.EMBEDDING_MODEL = '{emb}' OR x.EMBEDDING_MODEL IS NULL) "
                     if emb == "text-embedding-3-large" else f"AND x.EMBEDDING_MODEL = '{emb}' ")
    print(f"PF_EMBEDDING_COLUMN={1 if emb_column else 0}")
    done = ("SELECT x.ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION_EXECUTION x WHERE x.DELETED = 0 "
            "AND x.API_VERSION = %s AND x.ENTITY_EXTRACTION_MODEL = %s AND x.TEXT2SQL_MODEL = %s "
            "AND x.COMPLEX_MODEL = %s AND x.LANG = %s "
            f"AND {late('RESULT_ENTITY_MODEL', os.environ['PF_RE'])} "
            f"AND {late('ANSWER_SINGLE_VALUE_MODEL', os.environ['PF_ASV'])} " + vision_x)
    models = (fver, os.environ["PF_EE"], os.environ["PF_T2S"], os.environ["PF_CX"])
    resume = (cp.f_getservervariable("strtext2sqlevalrunevalid", 0) or "").strip()
    # FASTAPI-TEXT2SQL-301: the same subset the evaluator will compute, by the same function.
    subset = None
    import text2sql_eval_functions as t2s_eval
    if os.environ.get("PF_IDS"):
        subset = set(t2s_eval.parse_eval_ids(os.environ["PF_IDS"]))
        print(f"PF_SUBSET_IDS={len(subset)} id(s) given")
    if os.environ.get("PF_SUBSET") == "escalated":
        late_x = (f"AND {late('RESULT_ENTITY_MODEL', os.environ['PF_RE'])} "
                  f"AND {late('ANSWER_SINGLE_VALUE_MODEL', os.environ['PF_ASV'])} " + vision_x)
        ds = t2s_eval.escalated_subset(cur, fver, os.environ["PF_EE"], os.environ["PF_T2S"],
                                       os.environ["PF_BASE_CX"], late_x,
                                       ["en", "fr"] if lang == "*" else [lang])
        subset = set(ds["ids"]) if subset is None else subset & set(ds["ids"])
        print(f"PF_SUBSET_ESC={ds['escalated']} escalated by the baseline (complex={os.environ['PF_BASE_CX']}) "
              f"+ {ds['declared_not_escalated']} declared complex not escalated = {len(ds['ids'])}")
        if ds["escalated"] == 0:
            print("PF_SUBSET_NOBASE=1")
    if subset is not None:
        print(f"PF_SUBSET_SIZE={len(subset)}")
    in_subset = "" if subset is None else t2s_eval.ids_in_clause("e.ID_T2S_EVALUATION", subset)
    total_remaining = 0
    for l, col in (("en", "QUESTION"), ("fr", "QUESTION_FR")):
        if lang not in (l, "*"):
            continue
        base_q = elig + ("" if image_run else f"AND e.{col} IS NOT NULL AND e.{col} <> '' ") + in_subset
        cur.execute("SELECT COUNT(*) AS n " + base_q)
        eligible = cur.fetchone()["n"]
        q = "SELECT COUNT(*) AS n " + base_q + f"AND e.ID_T2S_EVALUATION NOT IN ({done}) "
        params = models + (l,)
        if resume:
            q += "AND e.ID_T2S_EVALUATION >= %s "
            params += (int(resume),)
        cur.execute(q, params)
        remaining = cur.fetchone()["n"]
        total_remaining += remaining
        print(f"PF_LANG_{l}={eligible} eligible, {eligible - remaining} already done, {remaining} to run")
    print(f"PF_REMAINING={total_remaining}")
    # FASTAPI-TEXT2SQL-277: every picture of the eligible image rows must be in the fixtures, or
    # phase 11 stops at the first missing one (a deposit failure is a configuration error).
    if image_run:
        cur.execute("SELECT DISTINCT e.INPUT_IMAGE_PATH AS p " + elig + in_subset)
        paths = [r["p"] for r in cur.fetchall()]
        missing = [p for p in paths if not os.path.isfile(os.path.join("/shared/fixtures", p))]
        print(f"PF_FIXTURES={len(paths) - len(missing)} of {len(paths)} pictures found under fixtures/")
        print(f"PF_FIXTURES_MISSING={len(missing)}")
        if missing:
            print(f"PF_FIXTURES_FIRST_MISSING={missing[0]}")
    # FASTAPI-TEXT2SQL-277: the columns an image run writes and a text run filters on.
    cur.execute("SELECT COUNT(*) AS n FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() "
                "AND TABLE_NAME = 'T_WC_T2S_EVALUATION_EXECUTION' AND COLUMN_NAME = 'VISION_MODEL'")
    print(f"PF_VISION_COLUMNS={cur.fetchone()['n']}")
    print(f"PF_RESUME={resume or 'none'}")
    cur.execute("SELECT COUNT(*) AS n FROM T_WC_T2S_EVALUATION_EXECUTION WHERE DELETED = 1")
    print(f"PF_PURGE={cur.fetchone()['n']}")
    cur.execute("SELECT COUNT(*) AS n FROM T_WC_T2S_EVALUATION WHERE DELETED = 0 AND "
                "((QUESTION <> '' AND (QUESTION_FR IS NULL OR QUESTION_FR = '')) OR "
                "(QUESTION_FR <> '' AND (QUESTION IS NULL OR QUESTION = '')))")
    print(f"PF_TRANSLATE={cur.fetchone()['n']}")
    # TEXT2SQL-EVAL-002: a Flex run writes FLEX_PROCESSING; without the column it stops on the
    # first row, after paying for that call.
    cur.execute("SELECT COUNT(*) AS n FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = DATABASE() "
                "AND TABLE_NAME = 'T_WC_T2S_EVALUATION_EXECUTION' AND COLUMN_NAME = 'FLEX_FALLBACK_COUNT'")
    print(f"PF_FLEX_COLUMNS={cur.fetchone()['n']}")
except Exception as e:
    print(f"PF_DB=unreachable ({type(e).__name__}: {e})")
PYEOF

PREFLIGHT=$(printf '%s\n' "$PREFLIGHT_PY" | docker run -i --rm --network="host" \
    --env-file "$EVAL_HOME/.env" \
    -e PF_API_VERSION="$API_VERSION" -e PF_LANGUAGE="$EVAL_LANGUAGE" \
    -e PF_INSTANCE="$API_INSTANCE" -e PF_API_BASE_URL="$API_BASE_URL" \
    -e PF_EE="$ENTITY_EXTRACTION_MODEL" -e PF_T2S="$TEXT2SQL_MODEL" -e PF_CX="$COMPLEX_MODEL" \
    -e PF_RE="$RESULT_ENTITY_MODEL" -e PF_ASV="$ANSWER_SINGLE_VALUE_MODEL" \
    -e PF_SUBSET="$EVAL_SUBSET" -e PF_IDS="$EVAL_IDS" -e PF_BASE_CX="$SUBSET_BASELINE_COMPLEX_MODEL" \
    -e PF_INPUT_KIND="$INPUT_KIND" -e PF_VIS="$VISION_IDENTIFICATION_MODEL" -e PF_EMB="$EMBEDDING_MODEL" \
    -v "$SHARED_DIR:/shared:ro" \
    --entrypoint python text2sql-eval-python-app - 2>&1)

pf() { printf '%s\n' "$PREFLIGHT" | sed -n "s/^$1=//p" | head -1; }

PF_REMAINING=$(pf PF_REMAINING)
PF_API_VERSION_SEEN=$(pf PF_API_VERSION_SEEN)
PF_BKTREES=$(pf PF_BKTREES)
PF_INSTANCE_SEEN=$(pf PF_INSTANCE_SEEN)
TARGET_NAME=${PF_INSTANCE_SEEN:-${API_INSTANCE:-the target}}
[ "$TARGET_NAME" = "absent" ] && TARGET_NAME="the target"

echo
echo "================ text2sql evaluation campaign: pre-flight ================"
echo "Date        : $(date '+%Y-%m-%d %H:%M:%S %Z')"
echo "Evaluator   : $(cat "$EVAL_HOME/VERSION" 2>/dev/null || echo unknown)"
echo "API version : $API_VERSION"
echo "Target      : $(pf PF_API_URL)  HTTP $(pf PF_API_STATUS)  (by $(pf PF_TARGET_SOURCE)${API_INSTANCE:+, asked for $API_INSTANCE})"
echo "              instance=${PF_INSTANCE_SEEN:-?}, api_version=${PF_API_VERSION_SEEN:-?}, bktrees_ready=${PF_BKTREES:-?}"
if [ "$EVAL_LANGUAGE" = '*' ]; then
    echo "Language(s) : * = English AND French, one API call per question and per language"
else
    echo "Language(s) : $EVAL_LANGUAGE only"
fi
echo "              to run one language: EVAL_LANGUAGE=en ./text2sql-eval.sh  (or EVAL_LANGUAGE=fr)"
echo
if [ "$INPUT_KIND" = "image" ]; then
    echo "INPUT KIND  : image (FASTAPI-TEXT2SQL-277): the image evaluations only, each picture deposited first"
    echo "  0 vision_identification  $VISION_IDENTIFICATION_MODEL (part of the run signature)"
    echo "    fixtures: $(pf PF_FIXTURES); recognition cache neither read nor written"
else
    echo "INPUT KIND  : text (image evaluations left out; INPUT_KIND=image to run them)"
fi
echo "LLM per task:"
echo "  1 entity_extraction    $ENTITY_EXTRACTION_MODEL"
echo "  2 text2sql             $TEXT2SQL_MODEL"
echo "  3 result_entity        $RESULT_ENTITY_MODEL"
echo "  4 complex_question     $COMPLEX_MODEL"
echo "  5 answer_single_value  removed from the API (FASTAPI-TEXT2SQL-331); label $ANSWER_SINGLE_VALUE_MODEL"
echo "  6 embeddings           $EMBEDDING_MODEL (part of the run signature)"
echo "  + $TRANSLATION_MODEL, called by the evaluator itself to translate untranslated bank rows (phases 4-6)"
echo
echo "Options:"
echo "  Escalation  : $COMPLEX_QUESTION_PROCESSING (stronger-model retry, fired on 2.6 % of 001.001.018)"
echo "  Cache write : $STORE_TO_CACHE (reads are always off: retrieve_from_cache=false)"
if [ "$FLEX_PROCESSING" = "--flex-processing" ]; then
    echo "  OpenAI Flex : ON ($FLEX_PROCESSING, $FLEX_ORIGIN), half price on GPT-5.x/GPT-6 calls, slower; after the API's"
    echo "                Flex retries a call runs once at the standard tier (TEXT2SQL-EVAL-002)"
else
    echo "  OpenAI Flex : off ($FLEX_PROCESSING, $FLEX_ORIGIN), standard tier"
    echo "                for Flex: FLEX_PROCESSING=--flex-processing"
fi
echo "  Cache guard : stops the run under $CACHE_GUARD_MIN_HIT of provider-cache hits over the last 20 calls of a task (0 = off)"
echo "  Reasoning   : stops the run above a median of $REASONING_GUARD_MAX_TOKENS completion tokens or $REASONING_GUARD_MAX_SECONDS s per text2sql call over the last 50, auto = per provider (0 = off)"
echo "  Pacing      : TEXT2SQL_EVAL_API_CALL_DELAY_SECONDS and 429 retries, from $EVAL_HOME/.env"
echo "  Resume from : ID_T2S_EVALUATION >= $(pf PF_RESUME) (server variable strtext2sqlevalrunevalid)"
echo "  Phases      : 4-6 translate, 10 purge, 11 run, 20 score, 30-32 export to $SHARED_DIR"
if [ -n "$EVAL_SUBSET$EVAL_IDS" ]; then
    echo "  Subset      : phases 11, 20 and 32 limited to $(pf PF_SUBSET_SIZE) question(s) (FASTAPI-TEXT2SQL-301)"
    [ -n "$(pf PF_SUBSET_IDS)" ] && echo "                ids given: $(pf PF_SUBSET_IDS)"
    [ -n "$(pf PF_SUBSET_ESC)" ] && echo "                escalated preset: $(pf PF_SUBSET_ESC)"
    [ -n "$EVAL_SUBSET" ] && echo "                phase 20 ends on a head-to-head, complex=$SUBSET_BASELINE_COMPLEX_MODEL against complex=$COMPLEX_MODEL"
fi
echo
echo "Work:"
printf '%s\n' "$PREFLIGHT" | sed -n 's/^PF_LANG_\(..\)=/  \1 : /p'
echo "  Bank rows to translate first (phases 4-6): $(pf PF_TRANSLATE)"
echo "  Soft-deleted executions phase 10 will HARD-delete: $(pf PF_PURGE)"
if [ -n "$(pf PF_DB)" ]; then
    echo "  DATABASE NOT REACHED: $(pf PF_DB)"
fi
if [ -n "$PF_REMAINING" ]; then
    HOURS=$(awk -v n="$PF_REMAINING" -v s="$SECONDS_PER_CALL" 'BEGIN{printf "%.1f", n*s/3600}')
    echo "  Estimated wall-clock: ~${HOURS} h for $PF_REMAINING API calls"
    [ "$FLEX_PROCESSING" = "--flex-processing" ] && echo "                        (standard-tier figure: Flex calls are slower, expect longer)"
    ALL_GPT4O=1
    for m in "$ENTITY_EXTRACTION_MODEL" "$TEXT2SQL_MODEL" "$COMPLEX_MODEL" "$RESULT_ENTITY_MODEL" "$ANSWER_SINGLE_VALUE_MODEL"; do
        [ "$m" = "gpt-4o" ] || ALL_GPT4O=0
    done
    if [ "$ALL_GPT4O" -eq 1 ]; then
        COST=$(awk -v n="$PF_REMAINING" -v c="$COST_PER_1000_GPT4O" 'BEGIN{printf "%.0f", n*c/1000}')
        echo "  Estimated LLM cost  : ~\$${COST} (measured \$${COST_PER_1000_GPT4O} per 1000 requests on gpt-4o)"
    else
        echo "  Estimated LLM cost  : UNKNOWN, a non-gpt-4o model is selected and no measured figure exists"
    fi
    [ "$FLEX_PROCESSING" = "--flex-processing" ] && echo "                        Flex: about half the OpenAI token cost, minus fallbacks at the standard tier"
fi

# --- Checks ----------------------------------------------------------------------------------
WARNINGS=0
warn() { echo "  ! $*"; WARNINGS=$((WARNINGS + 1)); }
more() { echo "    $*"; }   # continuation line of the warning above, not a new one
echo
echo "Checks:"

if [ -n "$(pf PF_TARGET_ERROR)" ]; then
    warn "API target: $(pf PF_TARGET_ERROR). The evaluator stops at once."
fi
if [ -n "$(pf PF_TARGET_WARNING)" ]; then
    warn "$(pf PF_TARGET_WARNING)"
fi
if [ -n "$PF_API_VERSION_SEEN" ] && [ "$PF_API_VERSION_SEEN" != "$API_VERSION" ]; then
    warn "$TARGET_NAME answers $PF_API_VERSION_SEEN, not $API_VERSION: the evaluator stops before the first question."
fi
if [ -n "$API_INSTANCE" ] && [ -n "$PF_INSTANCE_SEEN" ] && [ "$PF_INSTANCE_SEEN" != "absent" ] && [ "$PF_INSTANCE_SEEN" != "$API_INSTANCE" ]; then
    warn "$(pf PF_API_URL) is instance $PF_INSTANCE_SEEN, not $API_INSTANCE: the evaluator stops before the first question."
fi
if [ "$FLEX_PROCESSING" = "--flex-processing" ]; then
    if [ "$(pf PF_API_FLEX)" = "no" ]; then
        warn "FLEX_PROCESSING is on but $TARGET_NAME does not declare flex_processing: deploy TEXT2SQL-EVAL-002"
        more "(on a reserve instance, then switch). The evaluator would abort on the first call."
    fi
    if [ "$(pf PF_FLEX_COLUMNS)" = "0" ]; then
        warn "FLEX_PROCESSING is on but T_WC_T2S_EVALUATION_EXECUTION has no Flex columns: run"
        more "~/docker/tools/runsqlvaugouindb.sh $EVAL_HOME/archive/migrate-evaluation-execution-flex-processing.sql first,"
        more "or the run stops on the first row it writes."
    fi
    echo "  - Flex timings do not compare with standard runs; scores and token counts do."
fi
if [ "$EMBEDDING_MODEL" != "text-embedding-3-large" ] && [ "$(pf PF_EMBEDDING_COLUMN)" = "0" ]; then
    warn "EMBEDDING_MODEL=$EMBEDDING_MODEL but T_WC_T2S_EVALUATION_EXECUTION has no EMBEDDING_MODEL column: run"
    more "~/docker/tools/runsqlvaugouindb.sh $EVAL_HOME/migrate-evaluation-execution-embedding-model.sql first (PROVIDER-INDEP-004)."
fi
if [ "$(pf PF_VISION_COLUMNS)" = "0" ]; then
    warn "T_WC_T2S_EVALUATION_EXECUTION has no VISION_MODEL column: run"
    more "~/docker/tools/runsqlvaugouindb.sh $EVAL_HOME/migrate-evaluation-vision.sql first (FASTAPI-TEXT2SQL-277)."
fi
if [ "$INPUT_KIND" = "image" ] && [ -n "$(pf PF_FIXTURES_MISSING)" ] && [ "$(pf PF_FIXTURES_MISSING)" != "0" ]; then
    warn "$(pf PF_FIXTURES_MISSING) picture(s) missing under $SHARED_DIR/fixtures, first: $(pf PF_FIXTURES_FIRST_MISSING)."
    more "Phase 11 stops at the first missing picture (configuration error, nothing scored)."
fi
if [ "$PF_BKTREES" = "False" ]; then
    warn "bktrees_ready is false: the API is still warming up and early latencies will be inflated. Wait."
fi
if [ "$(pf PF_SUBSET_NOBASE)" = "1" ]; then
    warn "EVAL_SUBSET=escalated: no baseline run escalated anything on this configuration with"
    more "complex=$SUBSET_BASELINE_COMPLEX_MODEL, so the subset holds only the declared-complex questions."
    more "Run the baseline in full first: COMPLEX_MODEL=$SUBSET_BASELINE_COMPLEX_MODEL, no EVAL_SUBSET."
fi
if [ -n "$EVAL_SUBSET" ] && [ "$COMPLEX_MODEL" = "$SUBSET_BASELINE_COMPLEX_MODEL" ]; then
    echo "  - COMPLEX_MODEL equals the baseline entity identification model: this run IS the baseline subset (a rescore,"
    more "or the refresh of its scores before a challenger), and the head-to-head compares it with itself."
fi
if [ "$PF_REMAINING" = "0" ]; then
    echo "  - nothing left to run for this version, models and language: phase 11 will be an empty pass."
    more "this is a rescore-only run if nothing is left to translate either; for a fresh measurement,"
    more "bump API_VERSION, or retire the rows (maintenance/)."
fi
if [ "$RESULT_ENTITY_MODEL" != "gpt-4o" ] || [ "$ANSWER_SINGLE_VALUE_MODEL" != "gpt-4o" ]; then
    echo "  - result_entity=$RESULT_ENTITY_MODEL, answer_single_value=$ANSWER_SINGLE_VALUE_MODEL: this run gets its own folder (-234)."
fi
if [ "$STORE_TO_CACHE" = "--store-to-cache" ]; then
    echo "  - results will be written to the PRODUCTION cache (T_WC_T2S_CACHE, version $API_VERSION)."
fi

# Is the evaluator clone up to date with GitHub?
if git -C "$EVAL_HOME" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "$EVAL_HOME" fetch -q origin 2>/dev/null || warn "git fetch failed in $EVAL_HOME, origin not checked."
    BEHIND=$(git -C "$EVAL_HOME" rev-list --count HEAD..origin/main 2>/dev/null || echo "?")
    DIRTY=$(git -C "$EVAL_HOME" status --porcelain --untracked-files=no 2>/dev/null)
    if [ "$BEHIND" != "0" ]; then
        warn "$EVAL_HOME is $BEHIND commit(s) behind origin/main."
        more "the run would use the OLD code: git pull --ff-only in $EVAL_HOME first."
    elif [ -n "$DIRTY" ]; then
        warn "$EVAL_HOME carries uncommitted edits to tracked files:"
        more "$(echo "$DIRTY" | tr '\n' ' ')"
    else
        echo "  - evaluator clone up to date ($(git -C "$EVAL_HOME" log -1 --format='%h %cs'))."
    fi
else
    warn "$EVAL_HOME is not a git clone of text2sql-eval (git clone https://github.com/vaugouin/text2sql-eval.git)."
fi

# Scheduled workloads, see DOCKER_ROOT above. A task is OFF when its folder holds CRON_OFF, or
# still a <name>-off.sh left by the old renaming off.sh, ARMED otherwise. The launchers are the
# scripts of the folder that read CRON_OFF; their names are also the container names.
ARMED=""; DISARMED=""; CONTAINER_NAMES=""
for off in "$DOCKER_ROOT"/*/off.sh; do
    [ -f "$off" ] || continue
    dir=$(dirname "$off"); repo=$(basename "$dir")
    printf '%s\n' "$repo" | grep -Eq "$SCHEDULED_KEEP" && continue
    # A leftover <name>-off.sh still names a container.
    for launcher in $(grep -l CRON_OFF "$dir"/*.sh 2>/dev/null) "$dir"/*-off.sh; do
        case "$(basename "$launcher")" in
            on.sh|off.sh|"*-off.sh") ;;
            *) CONTAINER_NAMES="$CONTAINER_NAMES|$(basename "$launcher" .sh | sed 's/-off$//')" ;;
        esac
    done
    CONTAINER_NAMES="$CONTAINER_NAMES|$repo"
    if [ -f "$dir/CRON_OFF" ] || ls "$dir"/*-off.sh >/dev/null 2>&1; then
        DISARMED="$DISARMED $repo"
    else
        ARMED="$ARMED $repo"
    fi
done
if [ -n "$ARMED" ]; then
    warn "scheduled tasks still ARMED, cron can start them at any minute of the run:"
    more " $ARMED"
    more "switch them off first (writes CRON_OFF next to the script cron calls, crontab untouched;"
    more "docker stop alone is not enough, the next cron tick restarts the container):"
    if [ -f "$OFF_ALL" ]; then
        more "  bash $OFF_ALL"
    else
        more "  for d in$ARMED; do (cd $DOCKER_ROOT/\$d && ./off.sh); done"
    fi
    more "and back on once the campaign is over:"
    if [ -f "$ON_ALL" ]; then
        more "  bash $ON_ALL"
    else
        more "  for d in$ARMED; do (cd $DOCKER_ROOT/\$d && ./on.sh); done"
    fi
else
    echo "  - every scheduled task under $DOCKER_ROOT is switched off."
fi
[ -n "$DISARMED" ] && echo "  - already off:$DISARMED"

# off.sh only prevents the NEXT launch: a container already running goes on until it ends.
COMPETING_PATTERN=${COMPETING_PATTERN:-^(${CONTAINER_NAMES#|})}
COMPETING=""
[ -n "$CONTAINER_NAMES" ] && COMPETING=$(docker ps --format '{{.Names}}' | grep -E "$COMPETING_PATTERN" || true)
if [ -n "$COMPETING" ]; then
    warn "running now, off.sh will not stop them (embedding-update changes the answers, not only the timings):"
    printf '%s\n' "$COMPETING" | sed 's/^/        /'
    more "switch the scheduled tasks off FIRST (above), then wait for them to finish, or:"
    more "  docker stop $(printf '%s' "$COMPETING" | tr '\n' ' ')"
else
    echo "  - none of those tasks has a container running."
fi

FREE=$(df -Pm "$SHARED_DIR" 2>/dev/null | awk 'NR==2{print $4}')
if [ -n "$FREE" ] && [ "$FREE" -lt 1024 ]; then
    warn "only ${FREE} MB free under $SHARED_DIR for the JSON exports."
fi
[ "$WARNINGS" -eq 0 ] && echo "  - no warning."
echo "=========================================================================="
echo

# --- Confirmation ----------------------------------------------------------------------------
# A rescore-only run spends nothing: no API call left (phase 11 empty) and nothing to translate
# (phases 4-6 empty, the only other LLM calls). It launches without asking. An unreachable
# database leaves both counters empty, so it never qualifies.
PF_TRANSLATE=$(pf PF_TRANSLATE)
if [ "$PF_REMAINING" = "0" ] && [ "$PF_TRANSLATE" = "0" ]; then
    echo "Rescore-only run: 0 API calls left and 0 rows to translate, no LLM token will be spent."
    echo "Launching without asking (phase 20 rescores, phases 30-32 re-export)."
elif [ "${EVAL_CONFIRM:-}" = "yes" ]; then
    echo "EVAL_CONFIRM=yes is set: launching without asking."
elif [ -t 0 ]; then
    read -r -p "Type 'yes' to launch this campaign ($WARNINGS warning(s) above), anything else aborts: " ANSWER
    if [ "$ANSWER" != "yes" ]; then
        echo "Aborted. Nothing was launched, nothing was spent."
        exit 1
    fi
else
    echo "No terminal to confirm on and EVAL_CONFIRM is not 'yes': aborted, nothing launched."
    exit 1
fi

SUBSET_ARGS=()
[ -n "$API_INSTANCE" ] && SUBSET_ARGS+=(--instance "$API_INSTANCE")
[ -n "$API_BASE_URL" ] && SUBSET_ARGS+=(--api-url "$API_BASE_URL")
[ -n "$EVAL_SUBSET" ] && SUBSET_ARGS+=(--subset "$EVAL_SUBSET" --subset-baseline-complex-model "$SUBSET_BASELINE_COMPLEX_MODEL")
[ -n "$EVAL_IDS" ] && SUBSET_ARGS+=(--eval-ids "$EVAL_IDS")

# Secrets are injected at runtime via --env-file from a host-managed env file kept outside
# the app source tree (never baked into the image).
f_runlogged text2sql-eval --rm --network="host" \
    --env-file "$EVAL_HOME/.env" \
    --name text2sql-eval \
    -v "$SHARED_DIR:/shared" \
    text2sql-eval-python-app \
    --entity-extraction-model "$ENTITY_EXTRACTION_MODEL" \
    --text2sql-model "$TEXT2SQL_MODEL" \
    --complex-model "$COMPLEX_MODEL" \
    --result-entity-model "$RESULT_ENTITY_MODEL" \
    --answer-single-value-model "$ANSWER_SINGLE_VALUE_MODEL" \
    --api-version "$API_VERSION" \
    --language "$EVAL_LANGUAGE" \
    "$STORE_TO_CACHE" \
    "$COMPLEX_QUESTION_PROCESSING" \
    "$FLEX_PROCESSING" \
    --cache-guard-min-hit "$CACHE_GUARD_MIN_HIT" \
    --reasoning-guard-max-tokens "$REASONING_GUARD_MAX_TOKENS" \
    --reasoning-guard-max-seconds "$REASONING_GUARD_MAX_SECONDS" \
    --input-kind "$INPUT_KIND" \
    --vision-identification-model "$VISION_IDENTIFICATION_MODEL" \
    --embedding-model "$EMBEDDING_MODEL" \
    --translation-model "$TRANSLATION_MODEL" \
    ${SUBSET_ARGS[@]+"${SUBSET_ARGS[@]}"}     ${CACHE_PASS_ARGS[@]+"${CACHE_PASS_ARGS[@]}"}

echo
echo "Campaign launched in the detached container 'text2sql-eval' (Ctrl+C leaves the logs, not the run)."
if [ -f "$ON_ALL" ]; then
    echo "WHEN THE LAST CAMPAIGN OF THIS SESSION HAS ENDED, switch the scheduled tasks back on:  bash $ON_ALL"
else
    echo "WHEN THE LAST CAMPAIGN OF THIS SESSION HAS ENDED, run ./on.sh in every folder you switched off."
fi
echo
docker logs -f text2sql-eval
