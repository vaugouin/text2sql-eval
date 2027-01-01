# Text2SQL Evaluator

**Version:** 2.26.13 (source of truth: [VERSION](VERSION))
**Last Updated:** 2026-12-13
**Status:** Production Ready
**Main file:** [text2sql-eval.py](text2sql-eval.py)

End-to-end evaluation harness for the FastAPI Text2SQL service: calls the running `/search/text2sql` endpoint with a curated question bank, stores each JSON response, and scores the responses against three assertion types (entity extraction, SQL regex, result-set DataFrame). All results, scores, and timing metrics are persisted to a MariaDB table for historical analysis and regression tracking.

After scoring, the evaluator also exports the three evaluation tables (`T_WC_T2S_EVALUATION_CATEGORY`, `T_WC_T2S_EVALUATION`, `T_WC_T2S_EVALUATION_EXECUTION`) as one-JSON-per-row files into `/shared/<subfolder>/` so a downstream LLM can analyse the question bank, taxonomy, and execution results without DB access.

**The benchmark is called the Cinéphile Bench** (named 2026-10-14 by Philippe). It is the whole question bank run in both languages, English and French, and it measures the cinema and TV knowledge of the API, the way MMLU or SWE-bench name what they measure. Its headline figure, the **Cinéphile score**, pools every scored execution of a campaign in both languages: passing executions (`ASSERTIONS_TOTAL_SCORE = 1`) divided by scored executions (`ASSERTIONS_TOTAL_SCORE` not `NULL`), English and French together, for one `(api_version, models)` tuple. Always print the two per-language pass rates next to it, because the gap between them is a finding in itself: `Cinéphile Bench, API <version>: <pooled> % (EN <en> % · FR <fr> %)`. The name was chosen because *cinephile* is the same word in English and French; *Cinebench* (Maxon's CPU benchmark) and *FilmBench* (a 2026 video-generation benchmark) were already taken.

**Versions.** The bank keeps growing, so a Cinéphile score names the frozen question set it was computed on. **Cinéphile Bench v1** was frozen on 2026-10-14: the 902 questions phase 11 would run that day (`IS_EVAL = 1`, `DELETED = 0`, at least one assertion), each in English and French, so 1,804 cases. Its manifest is [cinephile-bench-v1-20261014.txt](cinephile-bench-v1-20261014.txt), produced by [cinephile-bench-v1.sql](cinephile-bench-v1.sql): one line per question with its category and a `FINGERPRINT` (MD5 of both question texts, the assertions and the resolution mode; for the 83 living assertions, of the refresh SQL rather than the daily-rewritten result). A v1 score counts only executions of those IDs; rerunning the query and comparing fingerprints shows which v1 questions changed since the freeze. Questions added after 2026-10-14 still run in every campaign, they simply wait for v2.

---

## Table of Contents

1. [Architecture](#1-architecture)
2. [Quick Start & CLI](#2-quick-start--cli)
3. [Processes](#3-processes)
4. [Assertion Types & Authoring](#4-assertion-types--authoring)
5. [Entity Extraction DSL](#5-entity-extraction-dsl--reference)
6. [Database Schema](#6-database-schema)
7. [Error Reporting](#7-error-reporting)
8. [Source Files](#8-source-files)
9. [Performance Metrics](#9-performance-metrics)
10. [JSON Exports for LLM Analysis](#10-json-exports-for-llm-analysis)
11. [Interactive Web UI (PHP)](#11-interactive-web-ui-php)
12. [Troubleshooting](#12-troubleshooting)
13. [Version History](#13-version-history)
14. [Load bench (Locust)](#14-load-bench-locust)

---

## 1. Architecture

The evaluator is a **single-pass multi-phase pipeline** driven by a numeric process index. Each phase reads from or writes to one of three evaluation tables:

| Table | Role |
|---|---|
| `T_WC_T2S_EVALUATION` | Question bank (EN + FR) + four assertion columns: the three scored ones (`ASSERTIONS_QUERY_RESULT`, `ASSERTIONS_ENTITY_EXTRACTION`, `ASSERTIONS_SQL_QUERY`) and the out-of-score `ASSERTIONS_RESULT_SHAPE` (§4.8) |
| `T_WC_T2S_EVALUATION_CATEGORY` | Taxonomy (categories of questions) |
| `T_WC_T2S_EVALUATION_EXECUTION` | One row per `(eval_id, api_version, entity_extraction_model, text2sql_model, complex_model, language)` combination — stores the full JSON response, per-assertion scores, aggregated `ASSERTIONS_TOTAL_SCORE`, and timing breakdown |

Phases run in order: **translations → cleanup → run → process → export**. Rerunning the same command is idempotent: the `run` phase skips combinations already present in `T_WC_T2S_EVALUATION_EXECUTION`, and the `export` phases rewrite a file only when its content changed (§10).

Phase 11 hits the FastAPI server over HTTP. Phase 20 does the scoring offline against the stored `JSON_RESULT`. Phases 30/31/32 dump the three tables to `/shared/<subfolder>/` as one JSON file per row for downstream LLM analysis. This separation means scoring and export can be re-run after an assertion correction without re-spending LLM tokens.

---

## 2. Quick Start & CLI

**Secrets are never baked into the image.** `.env` is excluded from the build context via [.dockerignore](.dockerignore), and the [Dockerfile](Dockerfile) never `COPY`s `.env` or declares secrets via `ENV`. At runtime, secrets are injected via Docker's `--env-file` flag, pointing at a host-managed env file kept outside the app source tree (e.g. `/home/debian/docker/text2sql-eval/.env`).

```bash
# Docker (recommended)
docker run -it --rm --network="host" \
  --env-file /home/debian/docker/text2sql-eval/.env \
  --name text2sql-eval \
  -v /home/debian/docker/shared_data/text2sql-eval:/shared \
  text2sql-eval-python-app

# Custom parameters
docker run -it --rm --network="host" \
  --env-file /home/debian/docker/text2sql-eval/.env \
  --name text2sql-eval \
  -v /home/debian/docker/shared_data/text2sql-eval:/shared \
  text2sql-eval-python-app \
  --api-version 1.1.15 \
  --entity-extraction-model gpt-4o \
  --text2sql-model gpt-4o \
  --complex-model gpt-4o \
  --language fr

# Gemma 4 Google run without writing new API cache entries
docker run -it --rm --network="host" \
  --env-file /home/debian/docker/text2sql-eval/.env \
  --name text2sql-eval \
  -v /home/debian/docker/shared_data/text2sql-eval:/shared \
  text2sql-eval-python-app \
  --api-version 1.1.15 \
  --entity-extraction-model gemma-4-google \
  --text2sql-model gemma-4-google \
  --complex-model gpt-4o \
  --language "*" \
  --no-store-to-cache \
  --no-complex-model-used

# Per-task model campaign: one model per LLM task rather than one per API.
# The five knobs are independent since FASTAPI-TEXT2SQL-232; before that, three of the
# five tasks had no selector at all and a mix like this could not be expressed.
docker run -it --rm --network="host"   --env-file /home/debian/docker/text2sql-eval/.env   --name text2sql-eval   -v /home/debian/docker/shared_data/text2sql-eval:/shared   text2sql-eval-python-app   --api-version 1.1.19   --entity-extraction-model gpt-5.6-luna   --text2sql-model gpt-5.6-terra   --result-entity-model gpt-5.6-luna   --complex-model gpt-5.6-sol   --answer-single-value-model gpt-5.6-sol   --language en

# Launch via helper script (builds image, runs detached, already wired with --env-file)
./text2sql-eval.sh
```

**Isolate one task at a time.** A run that moves all five knobs at once measures a
configuration, not a model: when the pass rate drops there is nothing to attribute it to.
Move one, hold the other four at `gpt-4o`, and compare against the baseline for the same
API version and language.

**All five knobs reach the run signature (FASTAPI-TEXT2SQL-234, 2026-09-25).**
`T_WC_T2S_EVALUATION_EXECUTION` has `RESULT_ENTITY_MODEL` and `ANSWER_SINGLE_VALUE_MODEL`
since `archive/migrate-evaluation-execution-late-models.sql`. The skip rule, the scoring (phase 20)
and the export (phase 32) are keyed on all five, and a run that moves one of those two lands
in its own folder, suffixed from the ROW: `<version>_<lang>_<ee>_<t2s>_<complex>_re-<model>`
and/or `_asv-<model>`. Rows written before the columns existed hold NULL, which is matched as
the default `gpt-4o` and never backfilled, so every folder written so far keeps its name and
the analysis scripts that build the three-model path keep working. Their exports label the
two models `null`, meaning "unknown, written before the column", not `gpt-4o`;
`api_output.llm_model_result_entity` still gives what the API actually used.

All CLI arguments are optional; defaults are chosen so `docker run` without arguments reproduces the previous hardcoded configuration. The `--env-file` path must always be supplied explicitly — the env file lives outside the app source tree so it cannot end up in image layers, build cache, or registries.

The `/shared` mount is now **read-write**. Phases 30/31/32 write JSON exports there into three subfolders — `evaluation_category/`, `evaluation/`, `evaluation_execution/` — see [§10 JSON Exports for LLM Analysis](#10-json-exports-for-llm-analysis). The base directory can be overridden with the env var `TEXT2SQL_EVAL_EXPORT_DIR` (default `/shared`).

| Argument | Default | Description |
|---|---|---|
| `--entity-extraction-model` | `gpt-6-sol` (`gpt-4o` until LLM-TASKS-010, 2026-10-03; follows the API default) | LLM model for entity extraction (matches API `llm_model_entity_extraction`) |
| `--text2sql-model` | `gpt-6-sol` (`gpt-4o` until LLM-TASKS-010, 2026-10-03; follows the API default) | LLM model for text-to-SQL generation |
| `--complex-model` | `gpt-6.2-sol` (`gpt-6.1-sol` from GPT-6-007, 2026-10-17, until 2.24.49, 2026-12-10; `gpt-4o` before; follows the API default) | LLM model for entity identification, the stronger-model retry (matches API `llm_model_complex`, default `strcomplexquestionmodeldefault` in `fastapi-text2sql/text2sql.py`). Part of the execution tuple: runs made on `gpt-6.1-sol` keep their namespace, reached with `--complex-model gpt-6.1-sol` |
| `--result-entity-model` | `gpt-6-luna` (`gpt-4o` until 2026-10-03, LLM-TASKS-003; follows the API default) | LLM model for the answer-entity classifier (matches API `llm_model_result_entity`). Third LLM task of the pipeline, fires on 99.9 % of requests |
| `--answer-single-value-model` | `gpt-4o` | **Namespace label only since 2026-10-15** (FASTAPI-TEXT2SQL-331 removed the direct scalar answer from the API). Not sent to the API; it still fills `ANSWER_SINGLE_VALUE_MODEL` and the `_asv-` folder suffix so older rows stay addressable. Leave it at `gpt-4o` |
| `--api-version` | `1.1.14` | API version expected in the response; execution aborts on mismatch |
| `--language` | `*` | Language filter: `en`, `fr`, or `*` for both |
| `--store-to-cache` | `true` | Store evaluation API results in the FastAPI cache |
| `--no-store-to-cache` | `false` | Disable cache writes for the evaluation run |
| `--complex-question-processing` (alias `--complex-model-used`) | `true` | Send `complex_question_processing=true`: the API may escalate to the entity identification model (FASTAPI-TEXT2SQL-256) |
| `--no-complex-question-processing` (alias `--no-complex-model-used`) | | Send `complex_question_processing=false`: no escalation, the API returns the raw error or empty result |
| `--flex-processing` / `--no-flex-processing` | on when a model of the run is GPT-5.x or GPT-6, else off | **OpenAI Flex processing** (TEXT2SQL-EVAL-002, 2026-10-18; default since 2.13.0). Sends `flex_processing=true`: the API asks OpenAI for `service_tier="flex"` on its GPT-5.x and GPT-6 calls, billed at Batch API rates (half the standard price) but slower. The API retries a Flex call refused for lack of capacity (429) or timed out, up to 5 attempts, then sends it once at the standard tier, so the run always ends. The evaluator waits up to `TEXT2SQL_EVAL_API_FLEX_TIMEOUT_SECONDS` per question and resends a question that timed out. **Not part of the namespace**: a Flex run skips questions already run at the standard tier with the same models, and the export folder names do not change. The run aborts on the first answer if the API does not echo `flex_processing: true`. Needs `archive/migrate-evaluation-execution-flex-processing.sql`. From the wrapper: unset = automatic, `FLEX_PROCESSING=--no-flex-processing` forces the standard tier, `FLEX_PROCESSING=--flex-processing` forces Flex |
| `--cache-pass` | off | **Cache pass** (TEXT2SQL-EVAL-007, FASTAPI-TEXT2SQL-389). Asks each question twice: a warm call (cache read off, write on, as a normal campaign) then the same text with the cache read on; stores and scores the **second** answer. Its own namespace (`CACHE_PASS = 1`, export folder suffix `_cache`), so normal campaigns never see these rows. `JSON_RESULT.cache_pass` keeps a summary of both calls (rows, representation, chain anchor) and `served_from_cache`: an open 👎 in `T_WC_T2S_FEEDBACK` makes the API skip the cache for that question, and the row says so. Compare with the normal run by `cache-pass-report.sql` (voie 1). Text runs only; needs `migrate-evaluation-execution-cache-pass.sql`. Wrapper: `CACHE_PASS=1` |
| `--embedding-model` | `text-embedding-3-large` | **Embeddings model** of the API's ChromaDB searches (PROVIDER-INDEP-004, 2026-12-14): `text-embedding-3-large` or `gemini-embedding-2` (the `<name>_gemini768` copies). Sent as `embedding_model` only off the default, checked against the API's echo. Part of the run signature (`EMBEDDING_MODEL`, NULL = the OpenAI model), export suffix `_emb-<model>`. Needs `migrate-evaluation-execution-embedding-model.sql` off the default, and `GOOGLE_API_KEY` in `.env` (sent as `X-Google-Key`). Wrapper: `EMBEDDING_MODEL=` |
| `--translation-model` | `gpt-6-sol` | Model the evaluator translates untranslated bank questions with (phases 4-6). A `gemini-*` model uses `GOOGLE_API_KEY`, so a campaign can run with no OpenAI call at all. Wrapper: `TRANSLATION_MODEL=` |
| `--eval-ids` | none | Comma-separated evaluation ids: phases 11 (run), 20 (score) and 32 (export) cover only them (FASTAPI-TEXT2SQL-301). Phases 4-6, 10, 30 and 31 work on the bank and stay whole |
| `--eval-ids-file` | none | Same, from a file of ids, one per line, `#` comments allowed |
| `--subset` | none | `escalated`: the questions the baseline run escalated (`COMPLEX_MODEL_USED = 1`) united with those the bank declares `RESOLUTION_MODE = 'complex'`. The baseline is this run's configuration with `--complex-model` replaced by `--subset-baseline-complex-model`, so only the entity identification model differs and the first pass that decides who escalates is the same. Combined with `--eval-ids`, the intersection. Phase 20 then ends on a head-to-head |
| `--subset-baseline-complex-model` | `gpt-4o` | Entity identification model of the baseline the `escalated` subset is read from and compared against |
| `--cache-guard-min-hit` | `0.7` | Prompt-cache guard (PROMPT-CACHING-010): stop the run when fewer than this share of the last calls of a cacheable task read their prompt from the provider cache; `0` disables it |
| `--cache-guard-window` | `20` | Calls per task the cache guard looks back over |
| `--cache-guard-warmup` | `3` | First calls of each task the cache guard ignores |

**Measuring the entity identification model on the escalated questions only (FASTAPI-TEXT2SQL-301, GPT-6-007).** A full campaign replays the whole bank (869 questions per language) to exercise the entity identification model on the one in ten that escalates. The subset runs only those. Three runs, in this order:

1. **The baseline, in full**, on the configuration production serves, entity identification model included: `COMPLEX_MODEL=gpt-4o ./text2sql-eval.sh`. The subset is read from its rows, so it must exist on the same version, models and language.
2. **The baseline subset**, `COMPLEX_MODEL=gpt-4o EVAL_SUBSET=escalated ./text2sql-eval.sh`: nothing to call, it rescores the baseline rows of the subset on today's assertions. Skip it if the baseline was scored the same day.
3. **The challenger**, `COMPLEX_MODEL=gpt-6-sol EVAL_SUBSET=escalated ./text2sql-eval.sh`. Phase 20 prints the head-to-head: pass rate of both on the pairs both runs escalated, the questions won and lost, the median total and entity identification step times, and, counted apart, the pairs one side did not escalate. The escalation is never forced: a question escalates or not by the first pass, as in production, and a large "not escalated" count means the first pass moved, not the entity identification model.

The challenger's rows are ordinary rows of its configuration: a full campaign launched later with the same models skips them. Its global score covers only the subset and says so; read the head-to-head instead.

### Required environment variables

The evaluator is configured via `.env` / container env vars:

```bash
# MariaDB (via citizenphil helpers)
DB_HOST, DB_PORT, DB_USER, DB_PASSWORD, DB_NAME

# Target FastAPI server
TEXT2SQL_API_URL=http://localhost            # scheme + host only; the port comes from the instance
TEXT2SQL_API_INSTANCES=blue:8186,green:8187,violet:8188,brown:8189   # optional, this is the default
API_PORT_BLUE=8000                           # deprecated: parity fallback only
API_PORT_GREEN=8001
TEXT2SQL_API_KEY=<X-API-Key value>

# Evaluator pacing / retry for LLM quota errors
TEXT2SQL_EVAL_API_CALL_DELAY_SECONDS=0
TEXT2SQL_EVAL_API_429_MAX_RETRIES=6
TEXT2SQL_EVAL_API_429_FALLBACK_DELAY_SECONDS=30
TEXT2SQL_EVAL_API_429_BUFFER_SECONDS=3
TEXT2SQL_EVAL_API_TIMEOUT_SECONDS=120             # one API call, standard tier
TEXT2SQL_EVAL_API_FLEX_TIMEOUT_SECONDS=3600       # one API call in Flex mode (TEXT2SQL-EVAL-002)
TEXT2SQL_EVAL_API_FLEX_TIMEOUT_MAX_RETRIES=3      # Flex mode: resend a question that timed out

# Translations (phases 4/5/6), and the key sent to the API with every question (TEXT2SQL-EVAL-010)
OPENAI_API_KEY=sk-...
# Optional: sent too when set, so a campaign on these providers bills your account
#ANTHROPIC_API_KEY=sk-ant-...
#GOOGLE_API_KEY=...
#OPENROUTER_API_KEY=sk-or-...
```

Since FASTAPI-TEXT2SQL-409 the API holds no OpenAI key. The evaluator sends every provider key of its `.env` in the `X-OpenAI-Key`, `X-Anthropic-Key`, `X-Google-Key` and `X-OpenRouter-Key` headers (the load bench and `latency-text2sql-models.py` too); the start-up banner names the ones it sends, never the values. A 401 `openai_key_required` from the API stops the run at once, nothing scored.

**The target instance is named, not derived from the version** (TEXT2SQL-EVAL-011, 2.26.0). Several instances of the API run side by side (blue, green, violet, brown), and any of them may serve any version. `--instance <name>` (`API_INSTANCE=<name>` in `text2sql-eval.sh`) takes the port from `TEXT2SQL_API_INSTANCES` on the host of `TEXT2SQL_API_URL`; `--api-url http://host:port` (`API_BASE_URL`) takes a full URL. Before phase 11 the evaluator reads `GET /` of the target and stops, with nothing sent and nothing stored, when it serves another `api_version` than `--api-version`, or reports another `instance` than `--instance`. The instance that answered is kept in `JSON_RESULT.eval_target` (`instance`, `port`, `source`) and exported as `api_input.instance` (null for rows written before 2026-12-17). With neither flag, the old rule still applies with a warning: an even patch on `API_PORT_BLUE`, an odd one on `API_PORT_GREEN`, which never reaches violet or brown. Resolution and the check live in `api_target.py` (standard library only), shared by the pre-flight of `text2sql-eval.sh`, `latency-text2sql-models.py --instance`, the load bench (`LOAD_INSTANCE`) and `test-name-ambiguity.py --instance`.

`--store-to-cache` / `--no-store-to-cache` control the API payload field `store_to_cache`. The default is to keep the previous behavior and write successful responses to the API cache. Use `--no-store-to-cache` when you want a clean evaluator run that does not populate the cache, for example while testing direct Google Gemma 4 quota behavior.

`--complex-question-processing` / `--no-complex-question-processing` (old spellings `--complex-model-used` / `--no-complex-model-used` kept as aliases) control the API payload field `complex_question_processing`. The default is `true`, which is what runs have always done: before FASTAPI-TEXT2SQL-256 the flag sent a `complex_model_used` field the API does not declare, so it changed nothing. Use `--no-complex-question-processing` to measure the first pass alone, without the stronger-model escalation.

The evaluator also supports built-in pacing and retry for retryable provider quota / rate-limit failures. It waits `TEXT2SQL_EVAL_API_CALL_DELAY_SECONDS` before each API call, then retries the same `(question, language)` pair when the API or provider indicates a retryable `429` / `RESOURCE_EXHAUSTED` condition. If the API returns a structured `retry_after_seconds` hint, the evaluator uses that delay plus a small safety buffer; otherwise it falls back to `TEXT2SQL_EVAL_API_429_FALLBACK_DELAY_SECONDS`. Once `TEXT2SQL_EVAL_API_429_MAX_RETRIES` is exhausted, the evaluator stops the run instead of silently skipping the failed case.

For retryable quota / rate-limit failures, the FastAPI endpoint is intentionally **not** the owner of wait-and-retry behavior. The API now returns the structured retryable error metadata directly and skips the internal stronger-model fallback for that specific error class, so the evaluator remains the single place that decides when to pause and retry.

---

## 3. Processes

Phases are defined by `arrprocessscope` at [text2sql-eval.py:604](text2sql-eval.py#L604). Every phase reports progress via [citizenphil](citizenphil.py) server variables (`strtext2sqlevalcurrentprocess`, `strtext2sqlevalprocessesexecuted`, etc.) so long-running runs can be monitored externally.

### Phase 4 — Translate categories EN→FR
- Reads `T_WC_T2S_EVALUATION_CATEGORY` rows where `DESCRIPTION` is set and `DESCRIPTION_FR` is empty
- Calls OpenAI gpt-4o (`translate_question_to_french`) to populate `DESCRIPTION_FR`; a refusal is not stored

### Phase 5 — Translate questions EN→FR
- Reads `T_WC_T2S_EVALUATION` rows with `QUESTION` set and `QUESTION_FR` empty
- Populates `QUESTION_FR` via gpt-4o

### Phase 6 — Translate questions FR→EN
- Reverse direction: fills `QUESTION` when only `QUESTION_FR` exists
- Capped at 10 rows per run (`LIMIT 10` is active on this phase only)

### The guards on phases 4-6 (EVALUATIONS-019, 2026-09-25)
Fifteen bank rows once stored the translation model's refusal ("Je suis désolé, je ne peux pas vous aider avec ça.") as their French question, because phase 5 had been handed French text typed into the English column; and the 2025 film *Sorry, Baby* came back as "Film désolé bébé". Since then, `guarded_translation()` in `text2sql-eval.py`, with the pure helpers of `text2sql_eval_functions.py`:
- **skips** a row whose source already reads as the target language (`guess_language()`, a marker count that fails towards "undecided" on short title-only questions), and prints `SKIPPED`: fix those columns by hand;
- **never stores a refusal** (`looks_like_refusal()`): the column stays empty, `REJECTED` is printed, the row is retried next run;
- **takes translated titles from the database only**: `fetch_title_rows()` looks up the question's word sequences in `MOVIE_TITLE` / `MOVIE_TITLE_FR` and `SERIE_TITLE` / `SERIE_TITLE_FR` (indexed `IN` lookups), and `build_title_glossary()` keeps a title only on an **exact** match, so a deliberate typo ("tron ares") is never corrected into the real title, which would make one language easier than the other. Homonyms with different target titles are settled by the `ID_MOVIE` / `ID_SERIE` of the row's assertion; unsettled, the title is copied verbatim;
- tells the model never to translate a title or a name, never to correct the question, and never to refuse.

A translation that still reads as the source language is stored with a `WARNING` line, not rejected: titles skew the guess, and a false rejection would leave a row untranslated for nothing.

### Phase 10 — Cleanup soft-deleted executions
- `DELETE FROM T_WC_T2S_EVALUATION_EXECUTION WHERE DELETED = 1`

### Phase 11 — Run evaluations against the FastAPI server
- Selects questions where `IS_EVAL = 1` and at least one assertion column is non-empty
- **Skips combinations already executed** for this `(api_version, entity_extraction_model, text2sql_model, complex_model, language)` tuple (no wasted API calls)
- **One API call per `(question, language)` pair**: each call sends `ui_language` matching the question language (`"en"` for `QUESTION`, `"fr"` for `QUESTION_FR`). Even if `QUESTION == QUESTION_FR`, the API is called twice because the `answer` field in the response depends on `ui_language`
- Uses the optional server variable `strtext2sqlevalrunevalid` to resume from a specific ID
- Posts to `POST {TEXT2SQL_API_URL}/search/text2sql` with `complex_question_processing=<CLI flag, default True>`, `complex_question_already_resolved=False`, `retrieve_from_cache=False`, `store_to_cache=<CLI flag>`, `flex_processing=<CLI flag>`, the four `llm_model_*` fields, `rows_per_page=100`, `ui_language=<lang>`
- Waits `TEXT2SQL_EVAL_API_CALL_DELAY_SECONDS` before each API call to reduce the risk of upstream provider throttling
- Retries retryable LLM quota / rate-limit failures (`HTTP 429`, API `error_code=429`, provider strings such as `RESOURCE_EXHAUSTED`) for the same evaluation case instead of immediately failing it
- Uses provider retry hints when available (`retry_after_seconds`, `Retry-After`, or provider error text such as `Please retry in 27s`), otherwise falls back to `TEXT2SQL_EVAL_API_429_FALLBACK_DELAY_SECONDS`
- Logs retry diagnostics for retryable responses, including HTTP status, structured retry metadata, and the provider error text
- Retryable quota / rate-limit failures do **not** trigger the API's internal stronger-model fallback; they are returned as structured retryable responses so the evaluator can own the wait-and-retry loop
- Aborts the full evaluation run with a clear error once `TEXT2SQL_EVAL_API_429_MAX_RETRIES` is exhausted for a case
- **Configuration guard**: if `api_version` / `llm_model_*` in the response do not match the CLI args, the script exits immediately to avoid burning tokens with a misconfigured server
- Persists the full JSON response (including `answer`, `answer_anonymized`, `ui_language`) as `JSON_RESULT` in `T_WC_T2S_EVALUATION_EXECUTION`
- No per-run cap on number of evaluations. The previous `LIMIT 10` safety throttle at [text2sql-eval.py:747](text2sql-eval.py#L747) is commented out: every eligible row from the question bank is processed in a single pass. Re-enable it if you want a quick smoke test instead of a full run.

### Phase 20 — Score stored executions
For every `JSON_RESULT` in `T_WC_T2S_EVALUATION_EXECUTION` matching the CLI filters, the evaluator:
1. Parses the JSON via `t2s_eval.safe_json_loads()`
2. Builds a pandas DataFrame from `response_json["result"]` (each row is `{"index": int, "data": dict}`)
3. Runs the three assertion evaluations (see §4) and computes per-assertion scores
4. Aggregates `ASSERTIONS_TOTAL_SCORE = 1` iff every non-null per-assertion score is `1`
5. Writes scores + `ASSERTIONS_RESULT_DETAILED` (human-readable multi-line trace) back to the execution row
6. Accumulates pipeline timings to print a run summary

Phase 20 is pure offline scoring — re-runnable after assertion corrections without hitting the API.

### Phase 30 — Export evaluation categories to JSON
- Reads `T_WC_T2S_EVALUATION_CATEGORY` (full taxonomy, CLI-agnostic — every non-deleted row)
- Writes one file per category to `/shared/evaluation_category/<evalcatid>_<englishDescriptionSlug>.json`
- **Rewrites a file only when its content changed**, so a re-run with no DB change writes nothing
- See [§10 JSON Exports for LLM Analysis](#10-json-exports-for-llm-analysis) for the file schema

### Phase 31 — Export evaluations to JSON
- Reads `T_WC_T2S_EVALUATION` (full question bank, CLI-agnostic — every non-deleted row)
- Writes one file per evaluation to `/shared/evaluation/<evalid>_<evalcatid>_<englishDescriptionSlug>.json`
- Each file embeds the EN + FR question pair, the three assertion strings, the living-assertion pair (`ASSERTION_REFRESH_SQL` / `ASSERTION_REFRESH_LAST`), the originating category ID, and the `LONG_DESC` "why this evaluation was created" comment
- **Every column of the table is exported**, curated fields under their chosen key and the rest under their lower-cased column name, so a column added later needs no code change. See [§10 Every column is exported](#every-column-is-exported-including-the-ones-added-later)
- **Rewrites a file only when its content changed**, so a re-run with no DB change writes nothing

### Phase 32 — Export evaluation executions to JSON
- Reads `T_WC_T2S_EVALUATION_EXECUTION` **filtered by the same CLI tuple as Phase 20** (`--api-version`, `--entity-extraction-model`, `--text2sql-model`, `--complex-model`, `--language`)
- Writes one file per execution row to `/shared/evaluation_execution/<run-subfolder>/<YYYYMMDD>_<evalid>_<api_version>_<lang>_<eemodel>_<t2smodel>_<complexmodel>.json`
  - **Run subfolder** = `<api_version>_<lang>_<eemodel>_<t2smodel>_<complexmodel>` (e.g. `001.001.015_en_gpt-4o_gpt-4o_gpt-4o/`). Created on first write; one subfolder per run signature so successive evaluations across versions / models / languages stay separated and the parent `evaluation_execution/` directory does not accumulate thousands of mixed files.
  - Example: `001.001.015_en_gpt-4o_gpt-4o_gpt-4o/20260425_42_001.001.015_en_gpt-4o_gpt-4o_gpt-4o.json`
  - `YYYYMMDD` is taken from `TIM_EXECUTION` (falls back to `DAT_CREAT`, then today)
  - `evalid` is `ID_T2S_EVALUATION` (added on top of the original spec to disambiguate same-day runs)
- Each file embeds the parsed `JSON_RESULT` (full API response, including `messages`, `entity_extraction`, `sql_query`, `result`, `answer`), the per-assertion scores, the detailed scoring trace, and the timing breakdown
- **Rewrites a file only when its content changed**, so a re-run with no DB change writes nothing

---

## 4. Assertion Types & Authoring

Three assertion columns on `T_WC_T2S_EVALUATION`. Each is optional; omitting one stores `NULL` for that score and excludes it from `ASSERTIONS_TOTAL_SCORE`. HTML-escaped operators (`&gt;`, `&lt;`) are accepted — values are passed through `html.unescape()` before parsing.

### 4.1 `ASSERTIONS_ENTITY_EXTRACTION` — Two-Layer EE DSL
Validates the `entity_extraction` dict returned by the API. Score column: `ASSERTIONS_ENTITY_EXTRACTION_SCORE` (0/1, or `NULL` when the response has no `entity_extraction`).

**Layer 1 (hard gate, automatic):**
- `entity_extraction["question"]` must be a non-empty string
- Placeholders inside the anonymized question (e.g. `{{Movie_title1}}`) must match the set of entity keys exactly (order-insensitive), excluding `"question"`
- Every entity value must be a non-empty string

**Layer 2 (gold-value expression DSL):** evaluated by `ee_eval_two_layer()` in [entity_extraction_eval_functions.py](entity_extraction_eval_functions.py). Fail-closed: any parsing/eval error returns `0`.

Supported:
- Boolean operators: `AND`, `OR`, `NOT`, parentheses
- Functions: `eq(a, b)`, `nonempty(x)`, `seteq(listA, listB)`, `placeholders($.question)`, `entity_keys($)`, `keys($)`, `matches(x, /regex/flags)` (flags: `i`, `m`, `s`)
- Root key access: `$.<Key>`

Examples:
```
eq($.question, "What are the highest-grossing movies of all time?") AND seteq(entity_keys($), [])

(eq($.question, "{{Movie_title1}} ({{Release_year1}})") AND eq($.Movie_title1, "Tommy") AND eq($.Release_year1, "1975"))

(matches($.question, /^best .+ movies$/i) AND eq($.Person_name1, "Martin Scorsese"))
```

> Wrap multi-line expressions in parentheses — bare newlines can break the DSL parser.

### 4.2 `ASSERTIONS_SQL_QUERY` — SQL regex
A plain Python regex matched against `response_json["sql_query"]` via `re.search()`. Score column: `ASSERTIONS_SQL_QUERY_SCORE` (0/1, or `NULL` when absent).

Examples:
```regex
SELECT\s+.*FROM\s+T_WC_T2S_MOVIE
JOIN\s+T_WC_T2S_PERSON_MOVIE
ORDER\s+BY\s+IMDB_RATING_WEIGHTED\s+DESC
```

Common failure modes reported in the detailed trace:
- `sql_query` empty (ambiguous question / Text2SQL error)
- Regex error (`re.error`)

### 4.3 `ASSERTIONS_QUERY_RESULT` — DataFrame assertion DSL
Validates the result set via `t2s_eval.evaluate_dataframe_assertions()` in [text2sql_eval_functions.py](text2sql_eval_functions.py). Score column: `ASSERTIONS_RESULT_SCORE` (0/1).

Supported forms (combinable with `AND` / `OR` and parentheses):

| Form | Semantics |
|---|---|
| `COUNT(*) <op> <n>` | Row count comparison (`==`, `!=`, `<`, `>`, `<=`, `>=`) |
| `COUNT(<col>) <op> <n>` | Unique non-null value count for a column |
| `CELL(<row>, <col>) <op> <value>` | Single-cell check, 0-indexed positions; values may be int, float, or quoted string |
| `<col> IN (<v1>, <v2>, …)` | All listed values must be present (extra values in the DataFrame are OK) |
| `<col> NOT IN (<v1>, …)` | None of the listed values may appear |
| `<col> <op> <value>` | Every row must satisfy the comparison |

Examples:
```
COUNT(*) == 5
COUNT(ID_MOVIE) >= 3
CELL(0, 0) == 'GoodFellas'
ID_MOVIE IN (910, 22584, 11016)
ID_MOVIE NOT IN (289, 3090)
IMDB_RATING >= 7.0
(COUNT(*) == 5 OR COUNT(*) == 6) AND ID_MOVIE IN (910, 22584) AND RATING >= 7.0
```

Behaviour on an empty DataFrame: passes iff the assertion is exactly `COUNT(*) == 0`; otherwise fails.

**This is not SQL, and the resemblance is the trap.** The table above is the whole language: anything else is either rejected or, worse, quietly misread. Written 2026-09-09, after two assertions were authored with `AWARD_NAME NOT LIKE '%Academy Awards'` and caught before they reached the bank.

- **`LIKE`, `BETWEEN`, `IS NULL`, a bare `NOT`, `%` wildcards: none exist.** They match neither the `IN` branch (no standalone `IN`) nor the comparison pattern (no recognised operator), so they land in `_evaluate_comparison_assertion` and return *"Invalid comparison syntax"*. The assertion then scores 0 **whatever the data does**, which is worse than carrying no assertion at all: it looks like a failing evaluation, and nothing in the score column distinguishes the two. Use `NOT IN ('exact value')` instead, naming the intruders rather than describing them by pattern.
- **`<>` is the dangerous one, because it raises nothing.** The comparison pattern `(\w+)\s*(==|!=|<=|>=|<|>)\s*(.+)` matches the `<` and takes `> 'x'` as the expected value, so the assertion is silently mis-evaluated rather than reported. Write `!=`.

A sweep of the 866 result assertions in the bank on 2026-09-09 found **zero** occurrences of any of the six, through the evaluator itself and by text search. The language is respected today; this note exists to keep it that way.

#### Unified-schema column bridge

The Text2SQL prompt emits a unified result shape for movie / serie (and occasionally person) queries: `T_WC_T2S_MOVIE.ID_MOVIE AS ID_CONTENT, 'movie' AS CONTENT_TYPE, …`. Legacy assertions written against the per-table column names (`ID_MOVIE IN (...)`, `ID_SERIE IN (...)`, `ID_PERSON IN (...)`) keep working because `evaluate_dataframe_assertions()` synthesizes virtual columns at the top of the function whenever both `ID_CONTENT` and `CONTENT_TYPE` are present in the DataFrame:

| Virtual column | Source rows |
|---|---|
| `ID_MOVIE` | `ID_CONTENT` where `CONTENT_TYPE` (case-insensitive) is `movie`, NaN elsewhere |
| `ID_SERIE` | `ID_CONTENT` where `CONTENT_TYPE` is `serie`, NaN elsewhere |
| `ID_PERSON` | `ID_CONTENT` where `CONTENT_TYPE` is `person`, NaN elsewhere |

Behavioural notes:
- Existing columns are never overwritten — if the DataFrame already carries an `ID_MOVIE` column, the bridge is a no-op for that column.
- Non-matching rows become NaN, which `IN` / `NOT IN` evaluators treat as not-in-list, so a mixed movie+serie result correctly satisfies `ID_MOVIE IN (...)` for only the movie rows.
- When `CONTENT_TYPE` is absent (or `ID_CONTENT` is absent), the bridge does not fire and column resolution falls back to the strict exact-match path — `ID_MOVIE IN (...)` against a DataFrame without `ID_MOVIE` fails with the usual `Column 'ID_MOVIE' does not exist in DataFrame` message.

This bridge is also what makes a **typed** assertion work. The assertion-refresh job writes `ID_MOVIE IN (...) AND ID_SERIE IN (...)` whenever its refresh SQL returns `CONTENT_TYPE` alongside the id (section 4.6): each clause is scored against its own synthesized column, so a movie+series answer is checked half by half instead of through an ambiguous `ID_CONTENT` list. Prefer that shape over `ID_CONTENT IN (...)` for any question spanning both kinds.

Regression coverage: [test-unified-schema-bridge.py](test-unified-schema-bridge.py) (movies-only, mixed movies+series, ID_PERSON, mixed-case `Movie`, no-op when `ID_MOVIE` already exists, no-op when `CONTENT_TYPE` is absent, `NOT IN` semantics).

### 4.4 Aggregated score
`ASSERTIONS_TOTAL_SCORE = 1` iff **all non-null** component scores are `1`. If only one assertion is provided, `TOTAL_SCORE` reflects just that one. If none are provided, it stays `NULL`.

The campaign-level figure built on it, the **Cinéphile score** (both languages pooled, with the EN and FR pass rates beside it), is defined at the top of this README.

### 4.5 What to assert: the three levels

The bank as of 2026-08-22, over 1445 evaluations: 838 (58.0 %) carry a result assertion, 350 (24.2 %) an entity-extraction one, 38 (2.6 %) a SQL regex, **559 (38.7 %) carry none at all**, and only 78 (5.4 %) say in `LONG_DESC` why they exist. An evaluation with no assertion spends two API calls per campaign and can neither pass nor fail.

**An extraction assertion is an obligation of means; only the result set is an obligation of result.** Twenty-two evaluations added on 2026-08-21 carried extraction assertions alone. Twenty-one scored 1.0 on campaign 1.1.18 while four returned zero rows in both languages, one returned 100 rows in English and zero in French, one returned a single series nominated for the Primetime Emmy Award, and "actors who died of cancer" returned one name: Richard Feynman. None of it was caught, because none of it touches extraction.

Hence three levels, to be considered in order for every new evaluation.

**Level 1, the floor.** `COUNT(*) > 0`, or a higher bound when the true cardinality is known to be large. Catches the empty result set, the most common and most invisible failure. A justified higher bound is worth much more than zero: `COUNT(*) > 20` on "which series did AMC produce?" turns a 75-versus-6 gap between English and French into a visible failure, where `COUNT(*) > 0` calls both sides green.

**Level 2, the anchor.** `ID_MOVIE IN (278, 238)`, one or two entities the answer must contain. Mind the semantics: `IN` is **coverage, not equality**, and extra rows never break it. An anchor alone therefore never detects a query that returns too much.

**Level 3, the counter-example.** `ID_MOVIE NOT IN (155)`, an entity that must *not* appear. This is the level missing from the whole bank today and the only one that catches an over-broad query. On "movies nominated for the Academy Award for Best Picture", the counter-example is *The Dark Knight*, the famous 2009 snub: if the `NOMINATION_NAME` filter is ever dropped in favour of a rating ranking, the film climbs back in and the assertion falls. A counter-example also pins a named defect: `ID_PERSON NOT IN (1179099)` on "actresses born in 1934" holds Jiro Sakagami, a man who comes through because the query filters `KNOWN_FOR_DEPARTMENT = 'Acting'` and never touches `GENDER`.

Two forms are under-used and worth reaching for. `COUNT(*) == 1` belongs on every identifier lookup, since without it a query that ignored the identifier and returned 100 rows including the right one still passes. And the every-row form (`CAST_CHARACTER == 'Han Solo'`) is stricter than any count when the question has one correct column value.

### 4.6 Living assertions: `ASSERTION_REFRESH_SQL`

Note the singular: the column is `ASSERTION_REFRESH_SQL`, beside `ASSERTION_REFRESH_LAST`, not `ASSERTIONS_*` like the three scored columns. The admin form labels it "Assertions refresh SQL".

Some questions have no stable answer: "miniseries popular right now", "movies still in production", "canceled TV series". A hand-written ID list rots there in weeks and the evaluation becomes a permanent false negative everyone learns to ignore. This column holds a `SELECT` returning the identifiers the answer must contain at the time of the run:

```sql
SELECT DISTINCT T_WC_T2S_SERIE.ID_SERIE
  FROM T_WC_T2S_SERIE
 WHERE T_WC_T2S_SERIE.SERIE_TYPE = 'Miniseries'
 ORDER BY T_WC_T2S_SERIE.POPULARITY DESC
 LIMIT 8
```

**Who runs it:** not this harness, but `tmdb-movie-preprocess`, process index 70 (AES-05 / TMDB-MOVIE-PREPROCESS-026). It runs **last** in that pipeline, once `POPULARITY` is fresh, re-executes the stored `SELECT` and **rewrites** `ASSERTIONS_QUERY_RESULT` as `<ID_COL> IN (...)`, stamping `ASSERTION_REFRESH_LAST`. Counts land in the server variables `strtmdbmoviepreprocessassertionrefreshcount` and `...refreshskipped`.

**The consequence that matters:** the rewrite *replaces the whole assertion*. A floor or a counter-example written by hand on an evaluation that also carries a refresh SQL is discarded at the next preprocess run. That is harmless when the generated list is stronger than what it replaces (`ID_MOVIE IN (...)` subsumes `COUNT(*) > 0`, since an empty DataFrame only ever satisfies `COUNT(*) == 0`). It is destructive when the value of the evaluation lies in its `NOT IN`. **Never give a refresh SQL to an evaluation whose point is the counter-example.**

**Guardrails applied by the process.** A query failing any of them is skipped and logged, never run:

- a single read-only `SELECT`, no interior semicolon, no `INTO OUTFILE` / `INTO DUMPFILE`
- **one** returned column whose name starts with `ID_`, optionally accompanied by a `CONTENT_TYPE` column (see below), and nothing else
- at least one usable integer id, and **at most 50** across all kinds (the cap that catches a missing `LIMIT`)
- `max_statement_time = 15` seconds

HTML entities are unescaped before execution, so a value stored by the admin form with `&gt;` still runs.

**A movie+series refresh SQL must return `CONTENT_TYPE`.** `ID_CONTENT` is a union of two id spaces that overlap, so a bare list of integers cannot say whether `4194` means the movie *A Matter of Resistance* or the series *Star Wars: The Clone Wars*. Scoring survives that ambiguity, the `/samples` preview does not: hydration resolves an id against movies first and falls back to series, so an ambiguous id renders in the showcase with the wrong poster and the wrong title. On the Star Wars universe eval, five of twenty-six cards were wrong this way.

Return the discriminator and the process splits the ids per kind, writing one clause per kind:

```sql
SELECT t.ID_CONTENT, t.CONTENT_TYPE FROM (
  SELECT m.ID_MOVIE AS ID_CONTENT, 'movie' AS CONTENT_TYPE, m.DAT_RELEASE AS DAT_FIRST_AIR
  FROM T_WC_T2S_MOVIE m ...
  UNION
  SELECT s.ID_SERIE AS ID_CONTENT, 'serie' AS CONTENT_TYPE, s.DAT_FIRST_AIR
  FROM T_WC_T2S_SERIE s ...
) AS t
ORDER BY t.DAT_FIRST_AIR ASC
LIMIT 50
```

becomes `ID_MOVIE IN (...) AND ID_SERIE IN (...)`. That is ordinary DSL, section 4.3, scored through the unified-schema column bridge: each clause matches its own half of the result and the `AND` requires both halves. Accepted `CONTENT_TYPE` values are `movie`, `serie`, `person`; anything else skips the eval rather than guessing.

Note that the outer `SELECT` is what keeps the column count legal while the `ORDER BY` still reads a date: a `UNION` can only sort on columns in its own select list, so the ordering column rides inside the derived table and is dropped on the way out.

Write the query cheap (it runs every preprocess), bounded (`LIMIT 5` to `LIMIT 10`, well under the cap), aimed at the top of the ranking where membership moves least, and with table-qualified columns.

**The alignment rule.** A refresh SQL must mirror the `ORDER BY` **and** the joins of the query it feeds, not merely name a plausible ranking. The evaluated query is capped at `LIMIT 100`: if the two rankings differ, the generated top-8 can sit entirely outside the first hundred rows and the assertion fails against a query that is correct. Same for the filter, "what talk shows are in the database?" is answered by joining `T_WC_T2S_SERIE_GENRE` on `ID_GENRE = 10767` rather than by filtering `SERIE_TYPE`, so its refresh joins the same way.

**There is no single default sort to copy.** The ranking depends on the entity *and* on the question, and the canonical rule is the **Default Sorting** section of [data/text_to_sql.md](https://github.com/vaugouin/fastapi-text2sql/blob/main/data/text_to_sql.md). Read it there rather than generalising from a sample. Its shape, in brief:

| the question is about | the sort |
|---|---|
| movies, series, collections, movements | `IMDB_RATING_WEIGHTED DESC` |
| persons | `POPULARITY DESC` |
| anything trending / popular / "what everyone is watching" | `POPULARITY DESC`, **overriding** the above |
| entities *within* a topic, list, collection, movement, award or nomination | that junction table's `DISPLAY_ORDER ASC` |
| technicals | `MOVIE_COUNT DESC` |
| genres | name `ASC` |
| a ranking by an aggregate ("directors with the most films") | the aggregate `DESC`, overriding the entity default |
| a `UNION` of movies and series | `IMDB_RATING_WEIGHTED DESC` on the union, never a bare `DISPLAY_ORDER` |

The bank follows this closely, which is the best evidence that it is worth following: of the 98 refresh queries, the **34** whose question carries a trending or popular phrasing rank by `POPULARITY` without a single exception, while the other 64 spread across seven different sorts, `IMDB_RATING_WEIGHTED` (33), `POPULARITY` for person questions (8), `DISPLAY_ORDER` (6), `DAT_RELEASE` (4), `REVENUE` (2), then `BUDGET`, `DEATH_YEAR` and `IMDB_RATING`. Seven have no `ORDER BY` at all, which is safe only where the result is small enough to fit inside the evaluated `LIMIT` whatever the order.

In practice: derive the expected sort from that section, then **confirm it against a real execution** of the question before storing the refresh SQL. The stored `sql_query` of any run under `data/evaluation_execution/` gives the answer in one look.

**Do not give a refresh SQL to an evaluation with a good permanent anchor.** "Canceled TV series" looks like a moving target, but Firefly is the canonical answer and makes a stable anchor, where a popularity-ranked top-8 of cancellations would drift toward recent ones and could drop it. A certain anchor beats a self-maintaining but uncertain list.

**State of the bank on 2026-08-22.** 98 evaluations carry a refresh SQL; all 98 pass the four guardrails, and 95 have a non-null `ASSERTION_REFRESH_LAST`, so the mechanism is doing real work. The house style, worth following: `SELECT DISTINCT`, table-qualified columns, the same joins as the evaluated query, and `LIMIT 8` (96 of the 98). The three that have never run are #2434, #2439 and #2471.

**The blind spot the alignment rule creates.** The alignment rule above is right, and it
is also the reason this mechanism cannot audit itself. A refresh SQL is required to mirror
the evaluated query's `ORDER BY` and joins; when that shared expression is wrong, the
refresh SQL is wrong in exactly the same way, recomputes an expectation from the same
faulty ranking, and rewrites the assertion to match it. The evaluation then passes, in
green, certifying the defect. **A living assertion measures stability, not correctness, for
everything it shares with the query it feeds.**

The case that revealed it, on 2026-08-27. `TMDB-MOVIE-PREPROCESS-043` moved
`T_WC_T2S_MOVIE.ID_CRITERION_SPINE` from the Wikidata V1 tables to V2 statements. V1 stored
`0` for "this film has no spine number"; V2 stores nothing, so `NULL`. That is a correction,
`0` never designated a film. But the sort taught by
[data/text_to_sql.md](https://github.com/vaugouin/fastapi-text2sql/blob/main/data/text_to_sql.md) was written against the sentinel:

```sql
ORDER BY CASE WHEN ID_CRITERION_SPINE = 0 THEN 1 ELSE 0 END, ID_CRITERION_SPINE ASC
```

`NULL = 0` is not true, it is `NULL`, so the `CASE` falls through to `ELSE` and returns `0`,
and MariaDB then sorts `NULL` **first** on an ascending order. Roughly 447 spine-less films
moved from the end of the list to its front, with no error and no message. Evaluation 44
*Criterion Collection* carries a refresh SQL built on that same expression: at 04:56:40, a
few hours after the night run, it re-executed, captured the new head of the list, and
rewrote `ASSERTIONS_QUERY_RESULT` to assert it. Nothing records what it replaced, so the
only trace is `ASSERTION_REFRESH_LAST` sitting later than the change.

**What follows, in practice.**

- A refresh SQL protects **membership**, which rows belong in the answer. It does not
  protect the **ordering**, nor any expression it shares with the query, nor the semantics
  of the columns both read.
- Keep at least one evaluation per subject on a **permanent anchor** that no refresh SQL
  can overwrite. Section 4.6 already prefers a certain anchor to a self-maintaining list;
  this case gives the second reason. A Criterion evaluation asserting that spine 1 is
  *Grand Illusion* would have gone red the same morning, because a spine number is a fact
  and not a ranking.
- Treat a schema or semantics change as invalidating every refresh SQL that touches the
  columns it moves. A sentinel becoming `NULL` is the archetype: `0` and `NULL` both say
  "absent", they neither compare nor sort alike, and every query written against the
  sentinel changes behaviour silently. Sweep the bank before trusting the next run:

```sql
SELECT ID_T2S_EVALUATION, LEFT(QUESTION, 50) AS QUESTION
FROM T_WC_T2S_EVALUATION
WHERE ASSERTION_REFRESH_SQL LIKE '%<column> = 0%'
   OR ASSERTIONS_QUERY_RESULT LIKE '%<column> = 0%'
   OR ASSERTIONS_SQL_QUERY LIKE '%<column> = 0%';
```

- An `ASSERTION_REFRESH_LAST` newer than a known data change is a reason to **inspect**,
  not a reason to trust. The refresh does its job either way; whether what it captured is
  right is a separate question, and only a human or a fixed anchor answers it.

### 4.7 Authoring checklist

Beyond the assertions, a complete evaluation carries a category, both questions, and a rationale.

**Category** (`ID_T2S_EVALUATION_CATEGORY`, required). 57 categories exist, 55 carry at least one question; 1 and 5 are roots and take none. Pick by **what the question exercises**, not by its apparent subject: "which series did AMC produce?" belongs in 7 (*Production Companies & Networks*) rather than 6 (*TV Series - Basic queries*), because what it tests is resolving a broadcaster name that is also a cinema chain. Check the load first: category 2 already holds 200 questions, category 14 holds 3, and a category with three questions yields no usable statistics.

**Both questions** (`QUESTION` and `QUESTION_FR`, both required; all 1445 rows are bilingual, keep it that way). French is not a courtesy translation, it is a **second test case**: the harness calls the API twice with a different `ui_language`, and 59 evaluations passed in English while failing in French on campaign 1.1.18. Write the French as a French speaker would ask it, hyphens and accents included, because those are exactly the forms that break resolution. Beware when the French question contains a title: the `*_FR` columns are less populated than their English counterparts, so an assertion calibrated on English can punish a French answer that is merely narrower, not wrong.

**Rationale** (`LONG_DESC`). One or two sentences naming **what the evaluation protects**, not what the question asks. Good: "AMC is also a cinema chain, so the domain matters." Bad, because it dates its own expiry: "Does not work with API version 1.1.11." Write the invariant, not the symptom.

**Before writing anything, two go/no-go checks.**

*Is it answerable?* "What is Wikidata property P161?" asks for a **definition**; the schema stores usages only, so no SQL answers it and the evaluation stays red forever without teaching anything. Rephrase ("which movies carry the Wikidata property P161?") or drop it.

*Is it discriminating?* "Movies tagged with Wikidata property P136" names the *genre* property, which nearly every movie carries: a correct query and a broken one return the same thing. Prefer a rare property such as P840 (narrative location) or P915 (filming location).

**Known traps.**

- An empty DataFrame satisfies only `COUNT(*) == 0`, written exactly so. Every other assertion fails, which is why the floor works.
- `LIMIT 100` plus an `ORDER BY` can legitimately eject an anchor. Take anchors from the top rows of an observed run, and no more than two.
- `>` is stored HTML-escaped as `&gt;` and unescaped before parsing. Write `&gt;` in `.sql` files, for consistency with what is already in the column.
- The unified-schema bridge (§4.3) synthesizes `ID_MOVIE` / `ID_SERIE` / `ID_PERSON` only when the result carries both `ID_CONTENT` and `CONTENT_TYPE`.
- A red evaluation that exposes a real data gap is worth more than a neutralized one. "Criterion spine 42" emits correct SQL against `ID_CRITERION_SPINE`, a column that exists but is not populated; leaving it red keeps the debt visible.

**The admin UI is faster than SQL for two of these steps.** "Execute English/French question" runs the question in the front and shows the real result set, which is the only honest way to choose an anchor. "Set assertions on result set" reopens that execution with `evalid=NNNN` and **generates the assertion from the observed result**, per language. A `.sql` file remains the right tool for batches and for everything the generator cannot produce: `COUNT(*)` floors, `NOT IN` counter-examples, and rationales. Of the three checkboxes, only `IS_EVAL` decides whether the evaluation is scored.

**Batch template.** An idempotent guarded `UPDATE`, the form used by [assertions-query-result-24xx.sql](assertions-query-result-24xx.sql):

```sql
UPDATE T_WC_T2S_EVALUATION SET ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt; 0 AND ID_SERIE IN (4613, 87108)'
  WHERE ID_T2S_EVALUATION = 2452
    AND (ASSERTIONS_QUERY_RESULT IS NULL OR ASSERTIONS_QUERY_RESULT = '');
```

To change a value already set, guard on the **exact current value** instead of on emptiness: the statement applies once, does nothing on re-run, and withdraws itself if someone edited the value in between. After import, re-run **Phase 20 alone**: scoring is offline against the stored `JSON_RESULT`, so no API call and no LLM token is spent.

### 4.8 `ASSERTIONS_RESULT_SHAPE`: the rendering-hint assertion (out of score)

A fourth assertion column, `ASSERTIONS_RESULT_SHAPE`, asserts on the rendering hint the API emits since FASTAPI-TEXT2SQL-349: `result_kind`, `representation`, and the role and unit of each column. It answers a question the other three cannot: did the API label this result so a client can draw it (a number card, a stat strip, a ranking) rather than guess from column names?

**It never enters a campaign score.** Phase 20 aggregates only the three scored columns (§4.4) and never reads this one; the conversational harness (`harness/harness_lib.py`) scores `ASSERTIONS_QUERY_RESULT` alone. This column is read only by the out-of-score checker `check-result-shape.py`, which reads a campaign's execution exports (the hint is already in each `api_output`) and the bank's assertion, and prints a PASS/FAIL report:

```bash
uv run --no-project python check-result-shape.py \
  <.../evaluation_execution/001.001.020_en_gpt-6-sol_..._...>   # [--strict]
```

A question whose export predates -349 (no `result_kind` in `api_output`) is **recomputed offline** from the stored `sql_query` and result rows, with the same deterministic module the API uses (`fastapi-text2sql/result_shape.py`), so an old campaign is checked without any re-run or token cost (`--no-recompute` disables it; `--fastapi-dir` points at the clone). Only an export that also lacks the rows stays NOT-EMITTED, which genuinely needs re-execution. Adding or editing this assertion leaves every campaign number untouched and comparable: it evaluates the feature without perturbing accuracy.

**Grammar** (parser and checker in `result_shape_assertions.py`). One clause per line, or `;`- or ` AND `-separated, each `LHS OP RHS` with `OP` in `==` / `!=`:

| LHS | asserts |
|---|---|
| `result_kind == scalar` | the `result_kind` field (`entity_rows` \| `scalar` \| `count` \| `bound` \| `unknown`) |
| `representation == number-card` | the `representation` field (`entity-page` \| `card-grid` \| `number-card` \| `stat-strip` \| `ranked-bars` \| `table`) |
| `unit(TOTAL_RUNTIME) == minutes` | the unit of a named column (`minutes` \| `usd` \| `years` \| `count` \| `ratio` \| `null`) |
| `unit(*) == minutes` | the unit of the **single metric column**, the robust form when the aggregate alias is the model's choice; fails if there is not exactly one metric |
| `unit(any) == minutes` | **at least one column** carries the unit (`!=`: none does); the form for a grouped result where the metric sits next to other numeric columns, since a `GROUP BY` key such as `DECADE` is typed `metric` too and `*` cannot single the average out. `any` is a reserved word |
| `role(GENRE_NAME) == label` | the role of a column (`entity_id` \| `label` \| `metric` \| `date` \| `other`); `role(*)` and `role(any)` as for `unit` |
| `intent.task == compare` | the task read by the API's intent classifier (FASTAPI-TEXT2SQL-353): `list` \| `value` \| `rank` \| `count` \| `compare` \| `sequence` \| `trend`, any other value a parse error. On a response without `intent` (API before -353) the clause is NOT EMITTED, reported on its own line by `check-result-shape.py` and left out of the shape verdict |
| `answer !~ (tt\|nm)[0-9]{7}\|matching identifier\|identifiant` | the sentence the API writes above the result (`answer`, the banner a client shows first; FASTAPI-TEXT2SQL-368). `!~` passes when the regex does not match, `=~` when it does; case-insensitive search anywhere in the sentence; `answer` takes only these two operators, and the other keys never take them. The regex has no backslash (a MariaDB literal would eat it) and no `;` or ` AND ` (they split clauses). Not the bare word `identifier`: in French it is also the verb (2457, 2512). Always emitted; an absent answer reads as "". Tallied on its own line by `check-result-shape.py`, out of the shape figures. **The same clause is a bank-wide invariant** (Philippe, 2026-11-08): `check-result-shape.py` applies it to every execution whose question types no identifier (`question_types_id`: an IMDb, TMDb or Wikidata id, or the words ID / identifier), with nothing written in the bank, and reports it on its own line (`Answer invariant`); a question that types an id is skipped |
| `error !~ Complex entity resolution` | the `error` field, read as `answer` is (same two operators, same regex rules; FASTAPI-TEXT2SQL-295). The first use: the sentence the API wrote for whoever maintains the pipeline, "Complex entity resolution is required before SQL generation", which the web front printed to visitors until 2026-12-09, never comes back. An absent or empty `error` is matched as "", so a question that returns rows passes |
| `error_code == clarification_needed` | the stable code a client switches on (`clarification_needed`, `unanswerable_question`, `sql_timeout`, `429`, ...); `null` for "no code". Takes `==` / `!=` |
| `error_worded == true` | the compound one field cannot express: passes when `error` is empty, and otherwise only when the response carries an `error_code` **and** its `representation` is not `verdict` (with an error no query answered, so an empty result is not the answer "No": the demo drew a red No above a 60 s timeout). `true` or `false`, any other value a parse error. It never asks the question to fail |

**Two bank-wide invariants** run on every execution of the folder, with nothing written in the bank, each on its own line of the report: the answer invariant (`ANSWER_INVARIANT_SPEC`, no database identifier in the answer to a question that typed none, skipped when the question types one) and, since FASTAPI-TEXT2SQL-295, the error invariant (`ERROR_INVARIANT_SPEC`, `error_worded == true`, never skipped).

All clauses must hold. An empty assertion passes vacuously. Populate the column with `archive/result-shape-assertions.sql` (schema migration plus the first slice of assertions). Prefer `unit(*)`, or `unit(any)` on a grouped result, over a named column on a generated query, whose alias the bank does not control (2614 "average runtime by decade" was aliased `AVERAGE_RUNTIME_MINUTES`, `DUREE_MOYENNE_MINUTES` and `AVG_RUNTIME` by three arms of one campaign).

### 4.9 Image evaluations: `ASSERTIONS_VISION_IDENTIFICATION` (out of score, FASTAPI-TEXT2SQL-277)

An image evaluation starts from a picture, not from a sentence: `INPUT_KIND = 'image'`, `INPUT_IMAGE_PATH` = the picture relative to the fixtures folder (`vision/<file>`; on the VPS `shared_data/text2sql-eval/fixtures`, `/shared/fixtures` in the container, `EVAL_FIXTURES_DIR` overrides it), `QUESTION` and `QUESTION_FR` empty. The bank holds 83 of them since 2026-11-10 (2732 to 2814, categories 64 to 70 under 63 "Vision - Image Input", built from the judged upload history: `vision-evals-review.*`, `new-evaluations-vision.py`).

**Run.** `INPUT_KIND=image VISION_IDENTIFICATION_MODEL=claude-fable-5-2 ./text2sql-eval.sh` (CLI: `--input-kind image --vision-identification-model ...`, default `gpt-6.2-sol` since 2.22.12, `gpt-6-astra` before). Phase 11 then selects the image rows only, deposits each picture once on `POST /uploads/vision` (raw bytes), and asks `/search/text2sql` with `image_ref`, `llm_model_vision` and an empty question, in each language asked (the language changes `ui_language` only). `store_to_cache` is forced off: the API's recognition cache is keyed on the picture and the version, not the model. A failed deposit or an unreadable image stops the run as a configuration error, never a wrong answer; an echo of another `llm_model_vision` stops it too. A text run (the default) leaves image rows out.

**Namespace.** `VISION_MODEL` joins the run signature, through `late_models_clause()`: an image run on gpt-6-astra and one on claude-fable-5-2 with the same five text models are two runs, each skipping only its own rows; a text run reads, skips and rescores only rows with `VISION_MODEL` NULL. The export folder gets `_vis-<model>`.

**Scoring** (`score_vision_identification()`, phase 20). The assertion is JSON: `{"type": movie|serie|person|collection|book|location|none, "id", "title", "original_title", "year", "aliases": [...]}`. It is scored against the `vision_evidence` of the response, the selected candidate or else the most confident one: the type must be accepted (a book comes back as `other`), the value must name the title, original title or an alias (accents and punctuation ignored; the expected title may be followed by more words, as in "Heart of Darkness, a novella by Joseph Conrad", never the reverse), and the year must be within one year when both sides carry one. `none` passes when nothing was identified. A response without `vision_evidence` scores 0. The score goes to `ASSERTIONS_VISION_IDENTIFICATION_SCORE`, out of `ASSERTIONS_TOTAL_SCORE` like §4.8, and phase 20 prints it on its own line; `ASSERTIONS_QUERY_RESULT` (`ID_MOVIE IN (<id>)`, 64 of the 83) scores the rest of the pipeline into the ordinary score. `VISION_IDENTIFICATION_PROCESSING_TIME` is copied from the response. Offline check: `uv run --no-project --with pandas python test-vision-identification.py` (25 cases); replayed on gpt-6-astra's logged history, the scorer gives 64/83, the 19 misses being the 19 "no" of Philippe's review.

---

## 5. Entity Extraction DSL — Reference

Implemented in [entity_extraction_eval_functions.py](entity_extraction_eval_functions.py) (`ee_eval_two_layer`, helpers `_placeholders`, `_entity_keys`, `_keys_root`, `_nonempty`, `_eval_layer2`).

### Layer 1 gate — what it enforces
1. `question` key is a non-empty string
2. `sorted(placeholders(question)) == sorted(entity_keys(ee))`
3. Every entity value is a non-empty string

If any Layer 1 check fails, `ee_eval_two_layer` returns `False` immediately; Layer 2 is not evaluated.

### Layer 2 expression grammar
- Literals: `"..."` (double-quoted string), `[...]` (list literal for `seteq`)
- Root access: `$` refers to the entire `entity_extraction` dict; `$.<Key>` dereferences a top-level key
- Functions return booleans or values used by outer boolean operators
- `matches(x, /regex/flags)` — the regex delimiters are literal slashes; trailing flags supported: `i`, `m`, `s`

**Fail-closed** — any exception during parsing or evaluation produces a `0`, never a `1`.

---

## 6. Database Schema

### `T_WC_T2S_EVALUATION` (question bank)
Key columns:
- `ID_T2S_EVALUATION` (PK)
- `QUESTION`, `QUESTION_FR` — dual-language source text
- `ID_T2S_EVALUATION_CATEGORY` — taxonomy FK
- `IS_EVAL`, `IS_SAMPLE`, `DELETED`, `DISPLAY_ORDER`
- `ASSERTIONS_QUERY_RESULT`, `ASSERTIONS_ENTITY_EXTRACTION`, `ASSERTIONS_SQL_QUERY` — the three assertion strings
- `ASSERTION_REFRESH_SQL` (singular), `ASSERTION_REFRESH_LAST`, the living-assertion pair. The first holds a `SELECT` returning one `ID_*` column; `tmdb-movie-preprocess` process 70 re-runs it and **overwrites** `ASSERTIONS_QUERY_RESULT` with `<ID_COL> IN (...)`, stamping the second. See [§4.6](#46-living-assertions-assertion_refresh_sql) for the guardrails and for why a refresh SQL and a `NOT IN` assertion are mutually exclusive.
- Metadata: `LONG_DESC`, `MOT_CLE`, `MOT_CLE_AUTO`, `DAT_CREAT`, `TIM_UPDATED`

### `T_WC_T2S_EVALUATION_CATEGORY` (taxonomy)
`ID_T2S_EVALUATION_CATEGORY`, `DESCRIPTION`, `DESCRIPTION_FR`, `ID_PARENT`, `LANG`, soft-delete / audit columns.

### `T_WC_T2S_EVALUATION_EXECUTION` (results)
One row per execution. Key columns:
- `ID_ROW` (PK)
- `ID_T2S_EVALUATION` (FK to question)
- `LANG` — `en` or `fr`
- `API_VERSION` — stored in `XXX.YYY.ZZZ` form (via `t2s_eval.format_api_version()`)
- `RESOLUTION_MODE`, `RESOLUTION_MODE_RESPECTED`, `COMPLEX_MODEL_USED`, `ANSWER_SINGLE_VALUE_PROCESSING_TIME` — the escalation verdict (FASTAPI-TEXT2SQL-257). `RESOLUTION_MODE` is the mode the bank declared **at the time of that run**, copied rather than joined so that re-qualifying a question later does not rewrite the meaning of campaigns already played. `RESOLUTION_MODE_RESPECTED` is 1/0, and `NULL` when the mode is `any` or undeclared. **It is deliberately kept out of `ASSERTIONS_TOTAL_SCORE`**: that score is what makes one campaign comparable to the previous one, and folding a new failure reason into it would make 1.1.19 incomparable with 1.1.18. `COMPLEX_MODEL_USED` exists because `COMPLEX_QUESTION_PROCESSING_TIME` misses a quarter of the escalations (46 against 34 on campaign `001.001.018`), the gap being the direct scalar answer, which banks into its own timer
- `FIRST_PASS_FAILURE_CODE`, `QUERY_MODE` : the escalation **cause**, where the four columns above give only its existence (FASTAPI-TEXT2SQL-271). `FIRST_PASS_FAILURE_CODE` mirrors the response field of the same name, a closed vocabulary: `descriptive_identification`, `requires_complex_resolution`, `unbacked_entity_literal`, `text2sql_error`, `sql_guard_rejected`, `sql_execution_error`, `entity_fallback_unmatchable`, `no_results:<signal>[+<signal>]`. Those causes do not carry the same verdict, which is why lumping them was expensive: a question routed on purpose because the extraction classified it `descriptive_identification` is the dispositif working, while a `requires_complex_resolution` is Text2SQL admitting defeat, and the two used to share one label. **`NULL` with `COMPLEX_MODEL_USED = 1` is itself a cause**, the direct scalar answer, the one path that escalates without going through the retry. `QUERY_MODE` is read from `first_pass_entity_extraction` when present and from `entity_extraction` otherwise, never the other way round: on a retry the second holds the inner extraction of the **rewritten** question and reads `named_entity_query`, so reading it first would count nearly every descriptive routing as a named one (measured 2026-09-17 on 505 local logs: 30 first-pass `descriptive_identification`, of which 27 show `named_entity_query` in `entity_extraction`). It is also the only denominator available: `FIRST_PASS_FAILURE_CODE` exists only on retried rows, so a rate of "descriptive questions that escalated" needs `QUERY_MODE` on every row
- `ENTITY_EXTRACTION_MODEL`, `TEXT2SQL_MODEL`, `COMPLEX_MODEL` — the tuple that disambiguates executions. Since FASTAPI-TEXT2SQL-234 they are joined by `RESULT_ENTITY_MODEL` and `ANSWER_SINGLE_VALUE_MODEL`: the five together disambiguate executions. The two late columns are NULL on rows written before 2026-09-25, and NULL is matched as the default `gpt-4o`
- `LLM_PROMPT_TOKENS`, `LLM_CACHED_TOKENS`, `LLM_COMPLETION_TOKENS`, `LLM_REASONING_TOKENS` — the request's token totals, all tasks (FASTAPI-TEXT2SQL-296, `migrate-evaluation-execution-llm-tokens.sql`). Computed in phase 20 from the `llm_usage` block of `JSON_RESULT`, so a rescore fills them for any row whose API returned it; NULL on older rows, meaning **not measured**, never zero. Prompt includes cached, completion includes reasoning, as OpenAI bills. The split per task stays in `JSON_RESULT` (`JSON_EXTRACT(JSON_RESULT, '$.llm_usage.text2sql.reasoning_tokens')`), and phase 20 prints it as a table: uncached in, cached in, visible out, reasoning, per task
- `FLEX_PROCESSING`, `FLEX_FALLBACK_COUNT` : OpenAI Flex processing (TEXT2SQL-EVAL-002, `archive/migrate-evaluation-execution-flex-processing.sql`). `FLEX_PROCESSING = 1` when the campaign ran with `--flex-processing`, NULL or 0 at the standard tier; written only by Flex runs, so a standard campaign works before the migration. `FLEX_FALLBACK_COUNT` is the number of LLM calls of the request that exhausted their Flex attempts and ran once at the standard tier (full price). Not part of the namespace. Timings of Flex rows do not compare with standard rows; filter on this column. The tier served per task is in `JSON_RESULT` (`JSON_EXTRACT(JSON_RESULT, '$.llm_usage.text2sql.service_tier')`, with `flex_retries` and `flex_fallbacks`), and the export repeats the flag in `api_input.flex_processing` and `api_input.flex_fallback_count`
- `CACHE_PASS` : 1 on a `--cache-pass` row (TEXT2SQL-EVAL-007, `migrate-evaluation-execution-cache-pass.sql`), NULL or 0 otherwise. Part of the namespace through `late_models_clause()`; before the migration a normal run adds no clause
- `EMBEDDING_MODEL` : embeddings model of the run (PROVIDER-INDEP-004, `migrate-evaluation-execution-embedding-model.sql`), NULL = `text-embedding-3-large` (every row written before the column). Part of the namespace through `late_models_clause()`; before the migration a default run adds no clause
- `JSON_RESULT` — full API response (mediumtext)
- Timings: `ENTITY_EXTRACTION_PROCESSING_TIME`, `TEXT2SQL_PROCESSING_TIME`, `RESULT_ENTITY_PROCESSING_TIME`, `EMBEDDINGS_PROCESSING_TIME`, `EMBEDDINGS_CACHE_SEARCH_TIME`, `ENTITY_RESOLUTION_PLANNING_TIME`, `COMPLEX_QUESTION_PROCESSING_TIME`, `QUERY_EXECUTION_TIME`, `TOTAL_PROCESSING_TIME`

**On a request the entity identification model retried, every timing covers BOTH passes** (FASTAPI-TEXT2SQL-204). The endpoint runs twice and the durations are summed, `TOTAL_PROCESSING_TIME` being the real end-to-end elapsed rather than the sum of the steps. `COMPLEX_QUESTION_PROCESSING_TIME` is the simplification call itself and is non-zero only there, which makes it the cleanest filter for retried rows. The two counts are NOT summed: they describe the resolution that produced the returned result.
- Resolution signals: `ENTITY_RAW_FALLBACK_COUNT`, `NO_ENTITY_EXTRACTED`

**These columns are a deliberate duplicate.** `JSON_RESULT` already holds the entire API response, so every field is in the database whether or not it has a column, and the Phase 32 export copies that JSON verbatim into `api_output`. A column exists only so a campaign can be sliced in SQL without `JSON_EXTRACT` on every row, which is what the PHP graphs under [lib/](lib/) do. Adding a field to `Text2SQLResponse` therefore reaches the database and the export **on its own**; adding a column is the separate, optional step, and it needs both the DDL in fastapi-text2sql, [doc/sql/T2S_EVALUATION-tables.sql](https://github.com/vaugouin/fastapi-text2sql/blob/main/doc/sql/T2S_EVALUATION-tables.sql), and a migration `.sql` in this repo (`migrate-evaluation-execution-*.sql`, at the root or in [archive/](archive/) once applied).

**`ENTITY_RESOLUTION_PLANNING_TIME` is already included in `EMBEDDINGS_PROCESSING_TIME`.** The latter adds the overlapped work back in so it stays comparable with campaigns run before the fork-join (FASTAPI-TEXT2SQL-201). Never sum the two.

Rows written before an indicator existed keep `NULL`, which says "this campaign did not measure it" where `0` would claim "measured at zero". Average over the non-null rows.
- Scores: `ASSERTIONS_ENTITY_EXTRACTION_SCORE`, `ASSERTIONS_SQL_QUERY_SCORE`, `ASSERTIONS_RESULT_SCORE`, `ASSERTIONS_TOTAL_SCORE`
- Detail trace: `ASSERTIONS_RESULT_DETAILED` (human-readable)
- Costs (reserved): `ENTITY_EXTRACTION_COST`, `TEXT2SQL_COST`, `TOTAL_COST`
- Audit: `DELETED`, `DAT_CREAT`, `TIM_UPDATED`, `TIM_EXECUTION`

Schema DDL lives at [T2S_EVALUATION-tables.sql](https://github.com/vaugouin/fastapi-text2sql/blob/main/doc/sql/T2S_EVALUATION-tables.sql) in the fastapi-text2sql repo.

### Common queries

```sql
-- All failures for the current run
SELECT ID_ROW, ID_T2S_EVALUATION, LANG, ASSERTIONS_RESULT_DETAILED
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.015'
  AND ASSERTIONS_TOTAL_SCORE = 0;

-- Score rollup by model
SELECT TEXT2SQL_MODEL,
       SUM(ASSERTIONS_TOTAL_SCORE) / COUNT(*) AS pass_rate,
       COUNT(*) AS n
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0 AND API_VERSION = '001.001.015'
GROUP BY TEXT2SQL_MODEL;

-- Entity extraction regressions only
SELECT ID_ROW, ID_T2S_EVALUATION
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE ASSERTIONS_ENTITY_EXTRACTION_SCORE = 0;

-- Specific error patterns
SELECT ID_ROW FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE ASSERTIONS_RESULT_DETAILED LIKE '%Missing%required value%';
```

---

## 7. Error Reporting

### 7.1 Console output (Phase 20)

```
========================================
Evaluation Result: FAIL ✗
========================================

Assertions on result set: (COUNT(*) == 5 OR COUNT(*) == 6) AND
ID_MOVIE IN (488, 10178, 5996, 34689, 63618, 42880) AND
ID_MOVIE NOT IN (289, 3090, 11016, 910, 963, 27725)
DataFrame shape: 4 rows, 5 columns

========================================
Detailed Results:
========================================

Assertion #1: ✓ PASS
  Statement: COUNT(*) == 5
  Message: Row count check passed

Assertion #2: ✓ PASS
  Statement: ID_MOVIE IN (488, 10178, 5996, 34689, 63618, 42880)
  Message: All 4 values in 'ID_MOVIE' are in the required list

Assertion #3: ✗ FAIL
  Statement: ID_MOVIE NOT IN (289, 3090, 11016, 910, 963, 27725)
  Message: Found 1 value(s) in 'ID_MOVIE' that should NOT be in the list: 289
  Expected: ID_MOVIE NOT IN (289, 3090, 11016, 910, 963, 27725)
  Actual: Found violations: 289 (occurred 1 time(s))

========================================

ASSERTIONS_SQL_QUERY: PASS
Regex: ORDER\s+BY\s+IMDB_RATING_WEIGHTED
SQL query: SELECT ... ORDER BY IMDB_RATING_WEIGHTED DESC LIMIT 100

ASSERTIONS_ENTITY_EXTRACTION: PASS
```

### 7.2 Typical failure messages

| Cause | Message |
|---|---|
| Count mismatch | `Row count mismatch: Expected == 5, but got 3` |
| Missing IN values | `Missing 1 required value(s) in 'ID_MOVIE': 11016` |
| Forbidden NOT IN values | `Found 1 value(s) in 'ID_MOVIE' that should NOT be in the list: 289` |
| Comparison violation | `Found 2 value(s) in 'IMDB_RATING' that violate IMDB_RATING >= 7.0` |
| Unknown column | `Column 'NONEXISTENT_COL' does not exist in DataFrame` |
| SQL regex without sql_query | `Reason: sql_query is missing or empty in JSON_RESULT` |
| EE without entity_extraction | `ASSERTIONS_ENTITY_EXTRACTION: SKIPPED — entity_extraction dict is missing or empty in JSON_RESULT` |

---

## 8. Source Files

| File | Purpose |
|---|---|
| [text2sql-eval.py](text2sql-eval.py) | Main runner — phase dispatch, API calls, DB I/O, scoring loop |
| [text2sql_eval_functions.py](text2sql_eval_functions.py) | `evaluate_dataframe_assertions()`, `_evaluate_*_assertion()` helpers, `format_detailed_results_for_db()`, `safe_json_loads()`, `format_api_version()` |
| [test-subset-301.py](test-subset-301.py) | Offline checks of the subset helpers of FASTAPI-TEXT2SQL-301 (`parse_eval_ids`, `ids_in_clause`, `escalated_subset`, `head_to_head`), no database, no API: `uv run --no-project --with pandas test-subset-301.py` |
| [entity_extraction_eval_functions.py](entity_extraction_eval_functions.py) | `ee_eval_two_layer()` + DSL helpers (`_placeholders`, `_entity_keys`, `_eval_layer2`, …) |
| [citizenphil.py](citizenphil.py) | Shared DB / server-variable / SQL-update helpers (`f_getconnection`, `f_getservervariable`, `f_setservervariable`, `f_sqlupdatearray`, `convert_seconds_to_duration`, `paris_tz`) |
| [test-name-ambiguity.py](test-name-ambiguity.py) | Standalone non-regression battery for the `name_ambiguity` flag (FASTAPI-TEXT2SQL-157). Integration test: calls the live `/search/text2sql`, no DB. Reads `.env` (`TEXT2SQL_API_URL` + `TEXT2SQL_API_INSTANCES` + `TEXT2SQL_API_KEY`). Run `python test-name-ambiguity.py [--instance violet] [--base-url URL] [--verbose]` (`--color` kept as an alias); exit 0 = all pass. 20 cases: 1-row/list/narrowed → no flag; duplicate movie **and TV-series** titles & homonym persons (incl. high-count clusters) → flag with `count == distinct ID_IMDB`; comma/colon/apostrophe literals; page-1-only guard. Extend via the `CASES` list; the module docstring carries the `GROUP BY … HAVING COUNT(*)>1` queries used to find duplicate candidates per entity |
| [test-unified-schema-bridge.py](test-unified-schema-bridge.py) | Standalone regression test for the unified-schema column bridge (`ID_CONTENT` + `CONTENT_TYPE` → virtual `ID_MOVIE` / `ID_SERIE` / `ID_PERSON`); see [§4.3 Unified-schema column bridge](#unified-schema-column-bridge) |
| [Dockerfile](Dockerfile) | `python:3.11-slim` base; installs `requirements.txt`; entrypoint `python ./text2sql-eval.py` |
| [text2sql-eval.sh](text2sql-eval.sh) | Build image + run container (detached, host network). **Asks before spending anything** (2026-09-23): it builds the image, runs a read-only pre-flight inside it and prints the target instance (`API_INSTANCE`, or `API_BASE_URL`) and the version it answers, `bktrees_ready`, the language(s), the model of each of the five tasks, every option, how many calls are left per language after the skip rule, the rows phase 10 will hard-delete, an estimated wall-clock and cost, drift between `~/docker/text2sql-eval` and the git clone, and every scheduled task under `~/docker` that is still armed, that is without the flag file `CRON_OFF` its `off.sh` writes (since 2026-10-25; before, `off.sh` renamed the launcher) (tmdb-movie-preprocess, wikipedia-crawler, wikidata-crawler, movieparadise, sqlite, embedding-update and the others; `letsencrypt` is kept on). Stopping a container is not enough, cron relaunches it at its next tick. **One command each way** (2026-09-26): `bash ~/docker/off-all.sh` runs every `off.sh` before the campaign, `bash ~/docker/on-all.sh` every `on.sh` after it; the script says so at startup, recommends them in the pre-flight (falling back to the per-folder loop if either is missing, `OFF_ALL`/`ON_ALL` override the paths), and repeats the `on-all.sh` reminder at launch, since the run is detached and nothing else will remind you when it ends. Order: `off-all.sh` first, then `docker stop` for the containers still running, which `off.sh` does not stop; `on-all.sh` once the last campaign of the session has ended, not between the English and French halves. Only a typed `yes` launches the run; with no terminal attached it aborts unless `EVAL_CONFIRM=yes` is set. **Prompt-cache guard** (2026-09-28, PROMPT-CACHING-010): the evaluator stops the run, exit code 3, as soon as fewer than `CACHE_GUARD_MIN_HIT` (default 0.7) of the last 20 calls of a cacheable task read their prompt from the provider cache, after 3 warm-up calls per task. Rows already stored are kept and the same command resumes. Replayed on the 2026-09-27 gpt-6-sol run, it stops at question 23 instead of paying 869 calls at the cache-write price; `CACHE_GUARD_MIN_HIT=0` disables it. **Exception, the rescore-only run** (2026-09-25): when the pre-flight counts zero API calls left and zero bank rows to translate, no LLM token can be spent, and the script launches without asking. That is the run that follows an assertion correction: phase 10 purges the soft-deleted executions, phase 20 rescores, phases 30-32 re-export. Everything is overridable from the environment: `API_VERSION`, `API_INSTANCE`, `API_BASE_URL`, `EVAL_LANGUAGE` (not `LANGUAGE`, which is the gettext locale variable and may hold `en_US:en`), `ENTITY_EXTRACTION_MODEL`, `TEXT2SQL_MODEL`, `COMPLEX_MODEL`, `RESULT_ENTITY_MODEL`, `ANSWER_SINGLE_VALUE_MODEL`, `STORE_TO_CACHE`, `COMPLEX_QUESTION_PROCESSING` (the old name `COMPLEX_MODEL_USED` still works), `FLEX_PROCESSING`, `CACHE_GUARD_MIN_HIT`, and for a subset run `EVAL_SUBSET`, `EVAL_IDS`, `EVAL_IDS_FILE`, `SUBSET_BASELINE_COMPLEX_MODEL`. The last two model variables were added with FASTAPI-TEXT2SQL-232; since FASTAPI-TEXT2SQL-234 each has its own column, and a run that moves either one is announced as landing in its own folder (`_re-<model>`, `_asv-<model>`). **The defaults were the baseline run** (2026-09-14 to 2026-10-03): `API_VERSION=1.1.19` and gpt-4o on all five tasks. Since LLM-TASKS-010, `ENTITY_EXTRACTION_MODEL` and `TEXT2SQL_MODEL` default to `gpt-6-sol` like the API, so a bare run measures production; the baseline is `ENTITY_EXTRACTION_MODEL=gpt-4o TEXT2SQL_MODEL=gpt-4o RESULT_ENTITY_MODEL=gpt-4o ./text2sql-eval.sh` (`RESULT_ENTITY_MODEL` followed the API to `gpt-6-luna` on the same day, LLM-TASKS-003). That run is the prerequisite to any model comparison, because the prompts moved substantially after the `001.001.018` reference and its pass rates no longer describe the code. Example of the comparison that follows it: `TEXT2SQL_MODEL=gpt-5.6-terra API_VERSION=1.1.19 ./text2sql-eval.sh` |
| [requirements.txt](requirements.txt) | `requests`, `pymysql`, `pandas>=1.5`, `numpy>=1.21`, `pytest>=7`, `pytz`, `python-dotenv>=1`, `openai>=1` |
| [VERSION](VERSION) | Evaluator version (MAJOR.MINOR.PATCH), printed on the confirmation screen and on the evaluator's first line |
| [check-result-shape.py](check-result-shape.py) | Out-of-score checker of `ASSERTIONS_RESULT_SHAPE` against a campaign's execution exports, see [§4.8](#48-assertions_result_shape-the-rendering-hint-assertion-out-of-score) |
| [result_shape_assertions.py](result_shape_assertions.py) | Parser and checker of the result-shape assertion grammar, used by `check-result-shape.py` |
| [test-result-shape-intent.py](test-result-shape-intent.py) | Standalone check of the `intent.task` clause (parse refusals, not-emitted case, match and mismatch) |
| [test-result-shape-answer.py](test-result-shape-answer.py) | Standalone check of the `answer` clause (the -368 sentences before and after the fix, EN and FR, `=~` / `!~`, parse refusals) |
| [test-result-shape-error.py](test-result-shape-error.py) | Standalone check of the `error`, `error_code` and `error_worded` clauses and of the bank-wide error invariant (the bare internal sentence, a refusal with placeholders, the two worded codes, a verdict on a timeout, rows; parse refusals) |
| [test-cell-condition.py](test-cell-condition.py) | Small standalone check of `CELL(...)` assertions on a hand-built DataFrame |
| [harness/](harness/) + [harness-eval.sh](harness-eval.sh) | Conversational benchmark of the voice-agent, shipped in the same image; see [harness/README.md](harness/README.md) |
| [load/](load/) | Locust load bench and its launcher, see [§14](#14-load-bench-locust) |
| [archive/](archive/) | One-off `.sql` files (migrations, batches, fixes) whose operation is closed, with their dated results |
| [T2S_EVALUATION-tables.sql](https://github.com/vaugouin/fastapi-text2sql/blob/main/doc/sql/T2S_EVALUATION-tables.sql) | DDL for the three evaluation tables (fastapi-text2sql repo) |
| [how-many-samples-evals-by-category.ipynb](how-many-samples-evals-by-category.ipynb) | Coverage-by-category reporting notebook — reads the Phase 30/31 JSON exports under [data/evaluation_category/](data/evaluation_category/) and [data/evaluation/](data/evaluation/), aggregates `is_sample` / `is_eval` per category, and saves a dated horizontal bar chart `how-many-samples-evals-by-category-<YYYYMMDD>.png`. Figure height auto-scales with the number of categories. |
| [how-many-samples-evals-by-category.sql](how-many-samples-evals-by-category.sql) | Equivalent direct-DB query (legacy CSV source, kept for reference) |
| [assertions-year-bounds.sql](archive/assertions-year-bounds.sql) | One-shot batch (FASTAPI-TEXT2SQL-187): SQL-regex assertions on the 18 bank questions that name a year, a decade or an interval, plus two new person-decade evaluations. Written because `ID_MOVIE IN (...)` accepts extra rows and so cannot catch a widened year bound. Run once against the DB, then re-run the evaluator to refresh the JSON exports |
| [new-evaluations-person-role-collapse.sql](archive/new-evaluations-person-role-collapse.sql) | One-shot batch (FASTAPI-TEXT2SQL-211), NOT YET APPLIED: four bilingual evaluations for the case where a question designates its answer by a ROLE while naming a different person as a property of the work ("the costume designer of Capote with Philip Seymour Hoffman"). The bank's 15 existing role-plus-person questions all answer with MOVIES, so none of them could express the collapse, let alone catch it. Assertions carry no ID on purpose: `COUNT(*) &gt; 0` catches the defect head-on, and `PERSON_NAME NOT IN ('...')` states the invariant that ages well, the answer is never the person named in the question. Includes the counter-example ("who both directed and acted in Pulp Fiction?"), because one human in two roles is legitimate and must keep answering |
| [lib/](lib/) | PHP scripts that read the evaluation tables and render interactive graphs / drill-downs in a browser — see [§11 Interactive Web UI (PHP)](#11-interactive-web-ui-php) |
| [data/](data/) | Ancillary fixtures / export dumps |

---

## 9. Performance Metrics

At the end of Phase 20 the evaluator prints the run summary:

```
FastAPI Text2SQL API version: 1.1.15
Entity extraction model: gpt-4o
Text2SQL model: gpt-4o
Entity identification model: gpt-4o
Language: *
Global score: 87/120 = 72.50%

Sum entity_extraction_processing_time: 42.131s (00:00:42) (n=120)
Avg entity_extraction_processing_time: 0.351s (n=120)
Sum text2sql_processing_time: 185.904s (00:03:05) (n=120)
Avg text2sql_processing_time: 1.549s (n=120)
Sum embeddings_processing_time: 12.020s (00:00:12) (n=120)
Avg embeddings_processing_time: 0.100s (n=120)
Sum query_execution_time: 6.711s (00:00:06) (n=120)
Avg query_execution_time: 0.056s (n=120)
Sum total_processing_time: 248.422s (00:04:08) (n=120)
Avg total_processing_time: 2.070s (n=120)

Total runtime: 312 seconds (00:05:12)
```

Timings are read from the API response and stored per execution row — you can SQL-aggregate them any way you like.

### Efficiency analysis (correctness-conditioned)

The console rollup averages `total_processing_time` over **all** rows. For a large
production MariaDB the sharper question is: *when the answer is correct, is the
query also cheap to run?* — a correct query that full-scans a big table is useless
in production, and a plain pass rate hides it (this is the spirit of BIRD's VES,
which is defined only over correct queries).

[claude/compute_efficiency.py](claude/compute_efficiency.py) reads the
`claude/executions_<version>.csv` produced by [claude/load_executions.py](claude/load_executions.py)
(both are version-parameterized — pass `1.1.16` to the loader, the CSV path to the
analyzers) and reports efficiency **scored only on passing executions**, separating the **DB
execution time** (`query_execution_time`, the part a query plan / index controls)
from the **LLM/pipeline time** (everything else). There is no gold SQL in the
question bank, so a literal VES (predicted-time / reference-time) is not
computable; the script uses two transparent substitutes: a data-driven percentile
view (no constant) and an absolute-budget efficiency score (the single arbitrary
knob `BUDGET_QUERY_S`, isolated at the top of the file).

Outputs into `claude/` (suffixed by version, e.g. `_v1_1_16`):
- `efficiency_global_<tag>.txt` — time distributions (DB vs LLM vs end-to-end), the
  mean efficiency score, and the **correct-AND-fast** rate.
- `efficiency_by_category_<tag>.csv` — per-category DB-time percentiles, slowest first.
- `efficiency_slow_correct_<tag>.csv` — the **correct-but-slow** outliers: right
  answers whose SQL is expensive (the production-risk list). Surfaces concrete
  antipatterns — e.g. `ORDER BY RAND()` ("show me N random"), heavy geography/location
  (Wikidata) joins, and topic/genre scans returning 100 rows.

Run (version-parameterized):
`python claude/load_executions.py 1.1.16 && python claude/compute_efficiency.py claude/executions_v1_1_16.csv`, from the repo root (`claude/` is local only, not versioned).

**Key takeaway (latest run, v1.1.16, EN+FR).** DB execution is near-instant at the
median (~7 ms) — the read-model is well-indexed — so end-to-end cost is dominated by
**LLM time** (text2sql ≈ 3.8 s mean), not SQL efficiency *in general*. The value of
this report is the **correct-but-slow tail**, which **grew vs v1.1.15** (46 → 76
queries; worst-case DB time 25 s → 88 s). v1.1.16 trades accuracy (overall pass
78.5% → 83.7%, FR 74.9% → 81.3%) for latency and a heavier slow tail, concentrated
in geography/location (Wikidata) and topic queries plus `ORDER BY RAND()` — the
handful of correct queries that would be unusable at scale.

### Comparing two arms: `compare-arms.py` (TEXT2SQL-EVAL-013)

Two campaigns that differ by one change (a model, a prompt, an API version) are compared question by question, never by their two headline rates. At a pass rate near 80 %, the 95 % margin of a paired gap is about ±1.8 points over 1,804 cases: a one- or two-point gap can be noise.

```bash
PYTHONUTF8=1 uv run --no-project python compare-arms.py \
    --a "001.001.020_{lang}_gpt-6-sol_gpt-6-sol_gpt-6-1-sol_re-gpt-6-luna" \
    --b "001.001.020_{lang}_gpt-6-sol_gpt-6-1-terra_gpt-6-1-sol_re-gpt-6-luna" [--lang en|fr|both]
```

Arms are folders of the local execution mirror (`--exec-dir`, default `../shared_data/text2sql-eval/evaluation_execution`), latest `execution_row_id` per id. Per language it prints the paired table (both pass, A only, B only, both fail), the net with an exact McNemar test, its 95 % interval in points and a verdict (**gain**, **loss** or **within noise**, `--alpha 0.05`), the scorable rate (evaluations with at least one assertion score), the normalised gain `(B − A) / (1 − A)`, the categories that moved, and cost and text2sql latency per arm. The verdict that counts is the **adjusted** one: flips with byte-identical SQL (a rescore checks the stored result, so they are data drift between execution dates) and time-sensitive questions (`--time-sensitive` adds ids) are set apart. With both languages it adds a pooled test **by question** (EN and FR averaged per question), since the two runs of a question are not independent. Output: `claude/compare_arms_<A>_vs_<B>.json` (local only). Any comparison of arms reported in a campaign analysis quotes the discordant counts and the verdict, not only the two rates. **Compute and triage** (2.24.0): each arm also shows its escalations, LLM calls and tokens over all tasks and its cost per 1,000 passed questions, with a warning when the winner spent more than 10 % extra (a gain bought with compute is not the same gain); every failure is sorted by its first failing stage (`process`: API error or no SQL; `extraction`; `sql`; `result_empty`; `result_wrong`; `unscored`), per arm and for the real flips, to point a regression to the layer that broke.

### Assertion evaluation complexity
| Operation | Complexity | Notes |
|---|---|---|
| `COUNT(*)` | O(1) | `len(df)` |
| `COUNT(column)` | O(n) | `df[col].dropna().nunique()` |
| `CELL(r, c)` | O(1) | `df.iloc[r, c]` |
| `IN` / `NOT IN` | O(n) | Column scan |
| Comparison | O(n) | Column scan |
| Multiple assertions | O(n × m) | n rows, m assertions |
| EE Layer 1+2 | O(p + k + e) | p = placeholders, k = keys, e = expression size |
| SQL regex | O(|sql_query|) | Standard `re.search()` |

---

## 10. JSON Exports for LLM Analysis

Phases 30, 31, and 32 dump the three evaluation tables to `/shared/<subfolder>/` as one JSON file per row. The intended consumer is an LLM that performs **global analysis of the evaluator's output** (regression triage, failure-pattern clustering, prompt-quality reasoning, etc.) without needing direct DB access.

### Layout

```
/shared/
├── evaluation_category/
│   └── <evalcatid>_<englishDescriptionSlug>.json
├── evaluation/
│   └── <evalid>_<evalcatid>_<englishDescriptionSlug>.json
└── evaluation_execution/
    └── <api_version>_<lang>_<eemodel>_<t2smodel>_<complexmodel>/   # one subfolder per run signature
        └── <YYYYMMDD>_<evalid>_<api_version>_<lang>_<eemodel>_<t2smodel>_<complexmodel>.json
```

For example, an evaluator run with `--api-version 1.1.14 --language en --entity-extraction-model gpt-4o --text2sql-model gpt-4o --complex-model gpt-4o` writes its execution JSON files into `/shared/evaluation_execution/001.001.014_en_gpt-4o_gpt-4o_gpt-4o/`, while the same run with `--language fr` writes into `/shared/evaluation_execution/001.001.014_fr_gpt-4o_gpt-4o_gpt-4o/`. This isolates each combination of API version, language, and model triple so the parent folder remains navigable as more runs accumulate.

The base path is `/shared` by default; override with `TEXT2SQL_EVAL_EXPORT_DIR`.

### Filename slug rule

`englishDescriptionSlug` is derived from the English `DESCRIPTION` (categories) or `QUESTION` (evaluations). The slug rule:

1. Unicode NFKD normalize and strip combining marks (`é` → `e`, `ñ` → `n`)
2. ASCII-encode (drops anything still non-ASCII)
3. Lowercase
4. Replace any run of non-`[a-z0-9]` characters with a single `-`
5. Trim leading/trailing `-`
6. Truncate to 60 characters

Empty/missing inputs produce the literal slug `untitled`. For execution filenames, model names go through the same slug rule with a 40-char cap.

### File schemas

#### `evaluation_category/<evalcatid>_<slug>.json`
```json
{
  "evaluation_category_id": 12,
  "description": "Person disambiguation by year",
  "description_fr": "Désambiguïsation des personnes par année",
  "lang": "en",
  "id_parent": 3,
  "comment": "Created to cover the case where two persons share the same name and we need the year suffix to pick the right one.",
  "keywords": null,
  "keywords_auto": null,
  "display_order": 12,
  "dat_creat": "2026-02-01",
  "tim_updated": "2026-04-21T10:23:45"
}
```
The `comment` field is sourced from `LONG_DESC` and is the "why this category was created" explanation.

#### `evaluation/<evalid>_<evalcatid>_<slug>.json`
```json
{
  "evaluation_id": 487,
  "evaluation_category_id": 12,
  "question_en": "Who directed Tommy (1975)?",
  "question_fr": "Qui a réalisé Tommy (1975) ?",
  "translation_note": "Each evaluation carries an English (`question_en`) and a French (`question_fr`) form. One side is the original input typed by the user; the other is automatically translated by gpt-4o through Phase 5 (EN→FR) or Phase 6 (FR→EN) of the evaluator. Translations are generally high-quality but may differ in wording from a natively-typed equivalent — keep this in mind when comparing API outputs across languages.",
  "assertions": {
    "entity_extraction": "(eq($.question, \"{{Movie_title1}} ({{Release_year1}})\") AND eq($.Movie_title1, \"Tommy\") AND eq($.Release_year1, \"1975\"))",
    "sql_query": "JOIN\\s+T_WC_T2S_PERSON_MOVIE",
    "query_result": "COUNT(*) == 1 AND CELL(0, 0) == 'Ken Russell'"
  },
  "assertion_refresh_sql": null,
  "assertion_refresh_last": null,
  "comment": "Misspelling regression: original 'Tommi (1975)' was returning the wrong row before v1.1.10.",
  "keywords": null,
  "keywords_auto": null,
  "is_eval": 1,
  "is_sample": 0,
  "display_order": 487,
  "dat_creat": "2026-02-01",
  "tim_updated": "2026-04-21T10:23:45",
  "deleted": 0
}
```

`assertion_refresh_sql` / `assertion_refresh_last` are the living-assertion pair described in [§4.6](#46-living-assertions-assertion_refresh_sql). They are *not* inside `assertions`, because the first is a generator and not a scored check.

#### Every column is exported, including the ones added later

Phases 30 and 31 `SELECT *`. The fields named above keep their hand-chosen key, placement and normalisation; **every other column of the table is appended at the top level under its own lower-cased name**, in table order, by `add_extra_columns()` in [text2sql-eval.py](text2sql-eval.py). Empty strings become `null`, matching the curated fields.

This exists because of a failure worth remembering. `ASSERTION_REFRESH_SQL` and `ASSERTION_REFRESH_LAST` were live in the table and driving the refresh in `tmdb-movie-preprocess`, while the export listed its columns one by one, a list written before those columns existed, which nobody thought to extend. Anyone reading `data/evaluation/` to learn the schema concluded the feature did not exist, and at least one agent proposed an `ALTER TABLE` to create a column that had been there for weeks. **The JSON export is now complete by construction, but treat any generated artefact as a partial view of a schema and check the table itself before concluding a column is missing.**

Practical consequences when adding a column to `T_WC_T2S_EVALUATION`:

- Nothing to change here. The next export carries it, and a diff shows one new field with nothing reordered.
- Give it a curated key and placement only if the raw column name reads badly or the value needs shaping (unescaping, nesting). Add the column name to the `add_extra_columns()` tuple at the same time, otherwise it is exported twice.
- `json_default()` covers `datetime`, `date`, `Decimal` and `bytes`. A column of some other exotic type would fail serialisation for that one file, reported as an export error rather than a crash.
Use `comment` to capture the *reason* the evaluation was added — misspelling, API evolution, new data, known bug, education sample, entity-extraction edge case, etc.

#### `evaluation_execution/<date>_<evalid>_<version>_<lang>_<...>.json`
```json
{
  "evaluation_id": 487,
  "execution_row_id": 9821,
  "language": "en",
  "api_input": {
    "api_version": "001.001.015",
    "entity_extraction_model": "gpt-4o",
    "text2sql_model": "gpt-4o",
    "complex_model": "gpt-4o",
    "ui_language": "en"
  },
  "api_output": {
    "question": "Who directed Tommy (1975)?",
    "question_anonymized": "Who directed {{Movie_title1}} ({{Release_year1}})?",
    "entity_extraction": { "question": "Who directed {{Movie_title1}} ({{Release_year1}})?", "Movie_title1": "Tommy", "Release_year1": "1975" },
    "sql_query": "SELECT ...",
    "answer": "Tommy (1975) was directed by Ken Russell.",
    "result": [ { "index": 0, "data": { "PERSON_NAME": "Ken Russell" } } ],
    "messages": [ { "position": 0, "text": "..." }, { "position": 1, "text": "..." } ],
    "...": "all other Text2SQLResponse fields are present"
  },
  "scoring": {
    "assertions_entity_extraction_score": 1,
    "assertions_sql_query_score": 1,
    "assertions_result_score": 1,
    "assertions_total_score": 1,
    "assertions_result_detailed": "OVERALL: PASS\nAssertion #1: ✓ PASS\n  Statement: COUNT(*) == 1\n  ..."
  },
  "timings": {
    "entity_extraction_processing_time": 0.342,
    "text2sql_processing_time": 1.512,
    "embeddings_processing_time": 0.097,
    "query_execution_time": 0.041,
    "total_processing_time": 2.001,
    "result_entity_processing_time": 0.118,
    "embeddings_cache_search_time": 0.006,
    "entity_resolution_planning_time": 0.081,
    "complex_question_processing_time": 0.0,
    "entity_raw_fallback_count": 0,
    "no_entity_extracted": 0
  },
  "tim_execution": "2026-04-25T10:23:45",
  "tim_updated": "2026-04-25T10:23:50"
}
```

The `timings` block mirrors the **dedicated columns**, not `JSON_RESULT`, and it is kept by
hand: a new column appears here only if it is added to the export in `text2sql-eval.py`.
The last two entries are not durations; they sit in this block because it is the structured
mirror of those columns. `no_entity_extracted` is stored as `1`/`0` and exports as such, the
real boolean being in `api_output`. And `entity_resolution_planning_time` is already counted
inside `embeddings_processing_time`, so the two must never be added together.

The full `api_output` is the parsed `JSON_RESULT` from the DB — it echoes every API input plus the `messages` collection, so an LLM analysing the file can spot **when the entity identification retry path was taken** (typically a sign of trouble in the regular workflow). The `scoring` block tells the LLM whether the run passed or failed and gives the human-readable trace produced by Phase 20.

### Idempotence

All three export phases compare the serialized payload against what is on disk and **rewrite only when the content differs**; a file whose content is unchanged is reported as `skipped` and left untouched. The earlier wording here ("skip files that already exist") described a behaviour `write_json_if_changed()` never had, and it matters: after a schema or payload change, a plain re-run is enough to refresh every file, and deleting the exports first is neither needed nor useful. To force a rewrite of one execution row regardless, delete its JSON under `/shared/evaluation_execution/<api_version>_<lang>_<eemodel>_<t2smodel>_<complexmodel>/` and re-run.

### Per-phase summary line

At the end of each export phase, the runner prints a one-line summary:

```
Export summary (process 32): wrote=37, skipped=58, errors=0
```

### Downstream consumers

[how-many-samples-evals-by-category.ipynb](how-many-samples-evals-by-category.ipynb) is the canonical local consumer of the Phase 30/31 exports. It walks [data/evaluation_category/](data/evaluation_category/) and [data/evaluation/](data/evaluation/), keeps leaf categories (`id_parent == 1`), aggregates `is_sample` / `is_eval` per `evaluation_category_id`, computes per-category share-of-total weights, and saves a dated horizontal bar chart (`how-many-samples-evals-by-category-<YYYYMMDD>.png`) with the figure height auto-scaling to the category count. Re-run the notebook after any new Phase 30/31 export to refresh coverage statistics without touching the DB.

---

## 11. Interactive Web UI (PHP)

The [lib/](lib/) folder ships a small PHP application that reads the same three evaluation tables as the Python evaluator (`T_WC_T2S_EVALUATION_CATEGORY`, `T_WC_T2S_EVALUATION`, `T_WC_T2S_EVALUATION_EXECUTION`) and renders **interactive comparison graphs and drill-down views** in a browser. It complements the Python harness — same DB, different consumer — and is the easiest way to compare runs across API versions, languages, and model triples without writing SQL by hand.

### Source files

| File | Role |
|---|---|
| [lib/global-light.inc.php](lib/global-light.inc.php) | Shared bootstrap. Provides a Composer-free `.env` loader (`env_load`, `env`), exposes DB credentials (`$dbhost`, `$dbname`, `$dbuser`, `$dbpwd`), the allowed-model lists (`$arrallowedmodels`, `$arrallowedcomplexmodels`) used by the layer dropdowns, and shared helpers. Must be `include`d first by every other script in this folder. |
| [lib/t2sevalexecgraph.inc.php](lib/t2sevalexecgraph.inc.php) | **Multi-layer comparison graph** (entry point). Categories on the X axis; the Y axis is selectable from `avg_ee_score`, `avg_sql_score`, `avg_result_score`, `avg_total_score`, `avg_total_time`, `avg_total_cost`, `avg_ee_cost`, `avg_t2s_cost`, `avg_ee_time`, `avg_t2s_time`, `avg_embed_time`, `avg_query_time`. Each *layer* is a `(lang, api_version, entity_extraction_model, text2sql_model, complex_model, color, name)` tuple stored in `$_SESSION['t2s_layers']` and added/removed/recolored via POST actions (`add_layer`, `remove_layer`, `update_layer_color`, `reset_layers`). Optional filters: `only_eval=1` (`IS_EVAL=1` rows only), `min_n` (minimum executions per category). Canvas height auto-scales with the number of categories. |
| [lib/t2sevalexecdetails.inc.php](lib/t2sevalexecdetails.inc.php) | **Drill-down list**. Reached by clicking a bar in the graph. Reads the layer definition from session + a `cat_id` from query string, then lists every execution in that category for that layer with PASS/FAIL badges, sortable columns (`tim_execution`, `score`, `total_time`, `cost`, `t2sevalexecid`) and pagination (`per_page` 10–200). Each row links to the JSON viewer. |
| [lib/t2sevalexecjson.inc.php](lib/t2sevalexecjson.inc.php) | **JSON viewer** for the raw `JSON_RESULT` of one execution (`?t2sevalexecid=<ID_ROW>`). Default response is a styled HTML view of the pretty-printed payload; pass `?format=json` to get the parsed JSON directly. Falls back to the raw column value when it is not valid JSON. |

### Endpoints / query parameters

```
t2sevalexecgraph.php?x=cat&y=avg_result_score&only_eval=1&min_n=3
t2sevalexecdetails.php?layer=0&cat_id=12&y=avg_total_score&sort=score&dir=DESC&per_page=50
t2sevalexecjson.php?t2sevalexecid=9821[&format=json]
```

The graph is the entry point: define one or more layers via the form, click a bar to open the drill-down for that `(layer, category)` pair, click an execution row to view its full JSON response.

### Configuration

The PHP app loads `.env` via `global-light.inc.php` and expects:
- `DB_HOST` (with optional `:port` suffix), `DB_NAME`, `DB_USER`, `DB_PASSWORD` — same MariaDB instance as the Python evaluator
- `$arrallowedmodels` / `$arrallowedcomplexmodels` — defined inside `global-light.inc.php`; populate the layer dropdowns

Runs on PHP 8.1+ behind any web server (Apache, Nginx + php-fpm, or `php -S` for local dev). PHP sessions must be enabled (the layer list lives in `$_SESSION['t2s_layers']`). All DB queries use prepared statements via `mysqli`.

---

## 12. Troubleshooting

### Evaluator exits immediately with "API version mismatch"
Your `--api-version` (and/or `--*-model`) does not match what the server actually returned in `response_json["api_version"]` / `llm_model_*`. The guard prevents spending tokens on a wrong configuration. Either rebuild the API container with the expected version or pass `--api-version` matching the running server.

### Assertion syntax pitfalls
```python
"ID_MOVIE IN 910, 22584"    # wrong — missing parentheses
"ID_MOVIE IN (910, 22584)"  # correct

"COUNT(*) = 5"              # wrong — single =
"COUNT(*) == 5"             # correct

"NONEXISTENT_COL >= 5"      # error message will list available columns
```

### EE expression eval returns 0 but looks correct
- The expression must be a single logical line — wrap multi-line text in `(...)` or concatenate
- The assertion engine is fail-closed: any `re.error`, `SyntaxError`, or missing key yields `0`
- Placeholder names in `question` must match entity keys exactly (case-sensitive; `{{Movie_title1}}` ↔ `Movie_title1`)

### Phase 11 skips everything
- Every `(api_version, model triple, language)` combination is already present in `T_WC_T2S_EVALUATION_EXECUTION` — this is the intended re-entrant behaviour
- To force a re-run, soft-delete the matching executions (`UPDATE ... SET DELETED = 1`) and run Phase 10 first, or bump the API version

### `Column 'ID_MOVIE' does not exist in DataFrame` despite the right movies appearing
The Text2SQL prompt emitted the unified `ID_CONTENT` + `CONTENT_TYPE` result shape but the assertion used a per-table column name (`ID_MOVIE` / `ID_SERIE` / `ID_PERSON`). The evaluator resolves this automatically via the unified-schema bridge documented in [§4.3 Unified-schema column bridge](#unified-schema-column-bridge) — if you still see this message, check that the API response actually contains both `ID_CONTENT` and `CONTENT_TYPE` columns (a malformed SQL that aliased `ID_CONTENT` without emitting `CONTENT_TYPE`, or vice versa, will not trigger the bridge).

### Phase 20 produces no output
- No executions match the CLI filter tuple — check `API_VERSION` is stored in `XXX.YYY.ZZZ` form
- `JSON_RESULT` may be empty or unparseable — `safe_json_loads()` will raise

### Questions without assertions
Phase 11 only selects questions where at least one assertion column is non-empty. Rows with all three assertion columns null are ignored — that's how the question bank distinguishes "sample" entries from "evaluation" entries (also controlled by `IS_EVAL`).

---

## 13. Version History

| Version | Date | Changes |
|---|---|---|
| 2.24.38 | 2026-12-08 | Result of the corrected `check-evals-not-run-1-1-21.sql`: of the 589 evaluations per language without a 1.1.21 run, 548 date from 2025 (outside the campaigns), the 41 new ones are 2971 to 3000 (categories 73 and 74) and 3001 to 3011 (category 75, screenplays). No evaluator code change. |
| 2.24.39 | 2026-12-08 | New `report-new-evals-2971-3011-api-1-1-21.sql`: baseline scores of the new evaluations 2971 to 3011 (categories 73, 74, 75) on API 1.1.21, per evaluation and per category. No evaluator code change. |
| 2.24.40 | 2026-12-08 | Result `report-new-evals-2971-3011-api-1-1-21-20261208.txt`: 3 of 41 evaluations pass fully in each language (2985, 3000, 3011, the control questions on data already served). No evaluator code change. |
| 2.24.41 | 2026-12-09 | New lot `new-evaluations-feedback-20261207.sql`: three questions closing user feedback #18 ("Films directed by a woman in 1975?" listed Jaws and Dersu Uzala, through a second unit director and a script supervisor), category 4, EN and FR, NOT IN counter-examples in `ASSERTIONS_QUERY_RESULT`. FASTAPI-TEXT2SQL-427. No evaluator code change. |
| 2.24.42 | 2026-12-09 | Result `new-evaluations-feedback-20261207-20261209.txt` (evaluations 3012 to 3014 created) and new `report-feedback-18-evals-api-1-1-21.sql`: their baseline on API 1.1.21. No evaluator code change. |
| 2.24.43 | 2026-12-10 | New lot `new-evaluations-riddles-campaign-20261210.sql`: fourteen questions, EN and FR, closing the six defects and the data row found by the riddles campaign of 2026-12-10 on API 1.1.21 (a quoted tagline never looked up in `TAGLINE`, a second call to the stronger model after it declined, a described topic or award dropped, a namesake title preferred to the one of the exact year, no supported path for a text search in taglines, announced films under "most recent"). FASTAPI-TEXT2SQL-433 to -438, DATA-CONTRIBUTION-004. No evaluator code change. |
| 2.24.44 | 2026-12-10 | **`error`, `error_code` and `error_worded` clauses in the result-shape grammar, and a second bank-wide invariant** (`result_shape_assertions.py`, §4.8), to close FASTAPI-TEXT2SQL-295 by an evaluation. Until that ticket a question the API declined came back with `error` "Complex entity resolution is required before SQL generation" and no `error_code`, printed as it was by the web front (3 of 100 questions of the public demo on 2026-12-07). `check-result-shape.py` now applies `error_worded == true` to every execution, asserted or not, on its own line (`ERROR INVARIANT FAIL`, counted by `--strict`): an `error` always carries an `error_code` and no `verdict` stands on it. Baseline on the two 1.1.21 campaigns: 5 executions with an error in English, 4 fail (2458 and 2998, Text2SQL's refusal with its `{{placeholders}}`; 2988 and 2989, the internal sentence), 3 of 4 in French (2458, 2977, 2989); the `sql_timeout` passes. New `test-result-shape-error.py` (36 cases). New lot `new-evaluations-declined-question-20261209.sql`: the five questions of the demo (three internal errors, two timeouts), EN and FR, assertions in `ASSERTIONS_RESULT_SHAPE` only, none of which asks the question to fail. Not run yet. |
| 2.24.45 | 2026-12-10 | New `check-wikipedia-facts-tables-for-api.sql`: rows of the T2S tables behind evaluations 2971 to 3011 (casting, production labels, influence, versions, songs, screenplays) and their dictionary ids, before the API learns them. Result of `report-feedback-18-evals-api-1-1-21.sql` (3012 to 3014 fail on 1.1.21). No evaluator code change. |
| 2.24.37 | 2026-12-08 | `check-evals-not-run-1-1-21.sql`: the list counts an evaluation with no execution at all (a SUM over no row is NULL, which `= 0` did not catch). Result `-20261208.txt`: 589 evaluations per language without a 1.1.21 run, among them 2971 to 3011. No evaluator code change. |
| 2.24.36 | 2026-12-08 | `check-evals-not-run-1-1-21.sql`: compares with the stored form of the version, `001.001.021` (with `1.1.21` every evaluation looked unrun). No evaluator code change. |
| 2.24.35 | 2026-12-08 | **`check-evals-not-run-1-1-21.sql`** (voie 1, read-only): the live evaluations with no live execution on API 1.1.21 per language, and their ids ready for `EVAL_IDS`. No evaluator code change. |
| 2.24.33 | 2026-12-07 | Bank export sync of `data/evaluation_category/`: categories 73 (Movies - Production history) and 74 (Movies - Influence, versions and songs), which hold evaluations 2971 to 3000. No evaluator code change. |
| 2.24.32 | 2026-12-06 | Bank export sync of `data/evaluation/`: 129 evaluations with refreshed assertions (`assertion_refresh_last`, 58 new `query_result` lists from the dynamic refresh of 2026-12-04, one `sql_query`), and 34 new evaluation files 2967 to 3000 (longest films, production history in category 73, influences, versions and songs in category 74). No evaluator code change. |
| 2.24.31 | 2026-12-06 | Result of `reorganize-sample-categories.sql`: `reorganize-sample-categories-20261206.txt`. 66 categories in their sections as planned, no sample left outside the new tree; "Movies - Screenplay Queries" (added the same day) placed in Movies. Five emptied categories still hold evaluations and sit under "Former sample categories (bench only)"; the ten others are soft-deleted. No evaluator code change. |
| 2.24.30 | 2026-12-06 | **`reorganize-sample-categories.sql`** (voie 1), reviewed with `reorganize-sample-categories.html`: the sample questions shown under the t2s-front search box move from 68 flat categories (1 to 79 samples each) to 66 categories (5 to 20) in six sections: Movies, TV Series, People, Across movies, series and people, Answers beyond a list (the representation questions grouped by the shape of the answer: fact, count, yes/no, comparison, ranking, timeline, time series, histogram, share, scatter, map, hierarchy, chain), Pictures and videos. 49 categories keep their id and are renamed, 17 are new, 17 duplicate samples get `IS_SAMPLE = 0`, the 15 emptied categories are soft-deleted or moved under a hidden holder. Only sample evaluations change category. No evaluator code change. |
| 2.24.29 | 2026-12-06 | **`new-evaluations-screenplays-20261206.sql`** (voie 1): new category "Movies - Screenplay Queries" (display order 102), 11 pairs, evaluations **3001 to 3011**, written before the API reads the IMSDb screenplay statistics (`T_WC_T2S_MOVIE_SCRIPT`, `T_WC_T2S_MOVIE_SCRIPT_CHARACTER`, imsdb-scripts-to-tmdb, DATA-DISTRIBUTION-005): most lines, speaking characters, scenes, night scenes, share of dialogue, length, an actor's speaking roles, and a regression guard ("who wrote X" stays the TMDb Writing credits). Measures in `check-screenplay-evals-20261206.txt`. Baseline to run on 1.1.21: `EVAL_IDS=3001,3002,3003,3004,3005,3006,3007,3008,3009,3010,3011 API_VERSION=1.1.21 ./text2sql-eval.sh`, expected to fail. No evaluator code change. |
| 2.24.24 | 2026-12-04 | Result of `explainer-5-wall-per-question.sql` re-run after the image campaign on API 1.1.21 (64 picture questions, English and French): `explainer-5-wall-per-question-20261204.txt`. No evaluator code change. |
| 2.24.21 | 2026-12-02 | Result of `new-evaluations-work-facts-songs-20261201.sql` (evaluations 2986 to 3000). The status, label, relation and version ids assumed by evaluations 2971 to 3000 checked against the loaded tables on 2026-12-02: all match, no correction. |
| 2.24.20 | 2026-12-01 | **`new-evaluations-work-facts-songs-20261201.sql`** (voie 1): new category "Movies - Influence, Versions and Songs Queries" (display order 82), 15 pairs written before the API learns three more facts read from Wikipedia: influence and homage between works (wikipedia-crawler WIKIPEDIA-CRAWLER-034, five questions), versions of a film (WIKIPEDIA-CRAWLER-035, five), songs used in a film (TMDB-MOVIE-PREPROCESS-077, four) and a regression guard (a composer's films must not read the song tables). New entity keys `Influence_relation`, `Version_type`, `Song_name`. Also the result of the production facts batch, `new-evaluations-production-facts-20261201-20261201.txt` (evaluations 2971 to 2985). |
| 2.24.19 | 2026-12-01 | **`new-evaluations-production-facts-20261201.sql`** (voie 1): new category "Movies - Production History Queries" (display order 81) with 15 questions and their French twins, written before the API learns the production facts of movies (wikipedia-crawler WIKIPEDIA-CRAWLER-032 casting candidates, -033 production events): six on casting (roles turned down, actors considered, auditioned, first cast then replaced), eight on production events (death during production, director replaced, reshoots, troubled production, development hell, practical effects, shot in sequence, improvised dialogue) and a regression guard (a plain filmography must not read the new tables). New closed-vocabulary entity keys `Casting_status` and `Production_label`; status and label ids as the migration gives them; result floors from the pilot, to re-measure once the tables are loaded. |
| 2.24.11 | 2026-11-30 | **`retire-executions-1-479-20261130.sql`** (voie 2): soft-deletes the English 1.1.21 executions of evaluations 1 and 479, which the full English campaign of 2026-11-30 ran before the fix of `highest-grossing` in the API's entity-extraction prompt (it was read as a box-office reception label instead of a sort on revenue). Replay with `EVAL_IDS=1,479 EVAL_LANGUAGE=en API_VERSION=1.1.21 ./text2sql-eval.sh`. No evaluator code change. |
| 2.24.6 | 2026-11-29 | **TEXT2SQL-EVAL-008, phase 20 no longer loses a score to the 2,000-character detail.** New `fit_detail_for_db()` in `text2sql_eval_functions.py`: before the phase-20 UPDATE, `ASSERTIONS_RESULT_DETAILED` (varchar(2000)) is brought within the column by shortening the `SQL query:` lines first (the SQL stays in `JSON_RESULT`), then by cutting the end, so MariaDB no longer refuses the row (error 1406) and drops its score, timings and tokens. **TEXT2SQL-EVAL-009 accepted by Philippe** (2026-11-18): `update-evaluations-20261115-proposal.sql` run (voie 1, result `-20261118.txt`), the assertions of 2832, 2861 and 2867 loosened as proposed. Rescore with `EVAL_IDS=2830,2832,2861,2867 API_VERSION=1.1.20 ./text2sql-eval.sh`. |
| 2.24.0 | 2026-11-26 | **TEXT2SQL-EVAL-014, `compare-arms.py` reports compute and a failure triage.** Compute per arm: escalations to the complex model, LLM calls per question and tokens over all tasks (uncached prompt, completion, reasoning), cost per 1,000 passed questions; a flag when the adjusted winner spent more than 10 % extra on escalations, calls, reasoning or cost, and the real flips that coincide with an escalation on one side only. Failure triage: each failure sorted by its first failing stage (`process`, `extraction`, `sql`, `result_empty`, `result_wrong`, `unscored`), per arm and for the real flips. Terra against Sol 1.1.20: same escalations (79 against 80 EN), no flip tied to escalation, 94 and 100 `result_wrong` failures EN. See §9. |
| 2.24.46 | 2026-12-10 | Result `new-evaluations-declined-question-20261209-20261210.txt`: the five evaluations of FASTAPI-TEXT2SQL-295 are 3029 to 3033 (categories 85, 35, 27, 27, 52). No evaluator code change. |
| 2.24.47 | 2026-12-10 | New `check-wikipedia-facts-sql-patterns.sql`: the SQL patterns written into the API prompt for the Wikipedia facts and songs, run with the values of evaluations 2971 to 2999, before deployment. Result of `check-wikipedia-facts-tables-for-api.sql`: every table loaded, dictionary ids as the assertions name them, Guardians of the Galaxy has no matched song item (its songs are in `T_WC_T2S_WIKIPEDIA_SONG` only). No evaluator code change. |
| 2.24.48 | 2026-12-10 | New `update-evaluations-riddles-campaign-baseline.sql`: four assertions of the riddles campaign lot corrected after their first run (baseline of 2026-12-10 on Green 1.1.21, stronger model `gpt-6.1-sol`). 3021 was a false red in English: its two anchors belong to one of the catalogue's two causes of death for AIDS and the API answered with the other; the result keeps `COUNT(*) > 5` and `ASSERTIONS_SQL_QUERY` asks for a filter on a cause holding AIDS or SIDA. 3023 was a false green: the two namesakes of "Premature (2014)", 242632 and 1694703, join 821153. 3027 was a false green and 3026 shared its blind spot: 1176953, a film marked Released and dated 2028, joins the three announced films. Each new assertion was replayed on the exports of the baseline with the evaluator's own functions. Result of `new-evaluations-riddles-campaign-20261210.sql` added (evaluations 3015 to 3028). No evaluator code change. |
| 2.24.49 | 2026-12-10 | **Default complex model `gpt-6.2-sol`** (`--complex-model`, `COMPLEX_MODEL`), following the API's own default. The API moved from `gpt-6.1-sol` on 2026-11-25 and the evaluator had not followed: the full campaign of 1.1.21 (2026-11-30) and the baseline of the riddles lot (2026-12-10) ran on a stronger model the clients no longer get, and on the riddles `gpt-6.1-sol` guessed where `gpt-6.2-sol` declined. Runs made on `gpt-6.1-sol` keep their `COMPLEX_MODEL` namespace and export folder; no execution of 1.1.21 exists on `gpt-6.2-sol`, so the first campaign without the variable runs the bank in full. To resume or compare the older runs: `COMPLEX_MODEL=gpt-6.1-sol`. README header version synced with `VERSION` (it had stayed at 2.22.3). Result `update-evaluations-riddles-campaign-baseline-20261210.txt` added (4 rows changed on pv7). |
| 2.24.50 | 2026-12-11 | New `clear-cache-evals-2971-3011-api-1-1-21.sql`: deletes the API 1.1.21 cache rows (raw and anonymized) of evaluations 2971 to 3011, because the Wikipedia facts, songs and screenplays features went live on green under the same version 1.1.21 and the cache of the 2026-12-08 run would have served the old SQL. No evaluator code change. |
| 2.24.51 | 2026-12-11 | `clear-cache-evals-2971-3011-api-1-1-21.sql`: explicit `COLLATE utf8mb4_unicode_ci` on the question match and the API version written as a literal instead of a session variable, whose collation clashed with the column (error 1267 on the first two runs, nothing deleted). No evaluator code change. |
| 2.24.52 | 2026-12-11 | `clear-cache-evals-2971-3011-api-1-1-21.sql`: API version as a literal (see 2.24.51). No evaluator code change. |
| 2.24.53 | 2026-12-11 | Result `clear-cache-evals-2971-3011-api-1-1-21-20261211.txt`: 111 cache rows of API 1.1.21 deleted (72 raw, 39 anonymized, all from the 2026-12-08 run of evaluations 2971 to 3011), 0 left. No evaluator code change. |
| 2.24.54 | 2026-12-11 | New `update-evaluations-declined-question-20261211.sql` (voie 1): `ASSERTIONS_ENTITY_EXTRACTION = nonempty($.question)` on evaluations 3029 to 3033 (FASTAPI-TEXT2SQL-295). Phase 11 only runs a question with at least one scored assertion, and the lot of 2026-12-09 had its checks in `ASSERTIONS_RESULT_SHAPE` alone, so the pre-flight counted 0 eligible. The new clause passes whenever entity extraction ran and settles nothing about the answer; the real checks stay out of score. No evaluator code change. |
| 2.24.55 | 2026-12-11 | New `report-new-evals-2971-3011-api-1-1-21-features.sql`: evaluations 2971 to 3011 after the Wikipedia facts, songs and screenplays features went live on green under 1.1.21, against the 2026-12-08 baseline (runs told apart by TIM_EXECUTION), with the assertion detail of every failure. No evaluator code change. |
| 2.24.56 | 2026-12-11 | Result `report-new-evals-2971-3011-api-1-1-21-features-20261211.txt`: with the features live on green, 70 of 82 runs pass fully (39 of 41 in English, 31 of 41 in French), against 6 at the 2026-12-08 baseline. No evaluator code change. |
| 2.24.57 | 2026-12-11 | New `update-evaluations-2971-3011-assertions-20261211.sql`: result check of 2978 and 3009 from "> 100" to ">= 100" (list answers are capped at 100 rows), entity-extraction regex of 2974 and 2998 also accepts the French title. No evaluator code change. |
| 2.24.58 | 2026-12-11 | Results: `update-evaluations-2971-3011-assertions-20261211-20261211.txt` (4 assertions fixed), and `clear-cache-evals-2971-3011-api-1-1-21-20261211.txt` rerun with `-f` after the API fixes went live on brown: 148 cache rows of the afternoon run deleted (78 raw, 70 anonymized, all from these evaluations), 0 left. The morning result (111 rows, 2.24.53) is replaced by this one. No evaluator code change. |
| 2.24.59 | 2026-12-11 | Result `report-new-evals-2971-3011-api-1-1-21-features-20261211.txt` rerun: the second campaign re-ran nothing (phase 11 skips an existing execution of the same tuple) and only re-scored, so 2978 en and 3009 pass with the corrected assertions (75 of 82). New `retire-executions-2971-3011-fr-20261211.sql` (route 2): soft-deletes the 7 failing French executions (2978, 2981, 2982, 2984, 2990, 3003, 3004) so they run again on 1.1.21 with the API fixes. No evaluator code change. |
| 2.24.60 | 2026-12-11 | Result `update-evaluations-declined-question-20261211-20261211.txt` (5 rows). Run of 3029 to 3033 on API 1.1.21 (green, Flex): `check-result-shape.py` passes all ten executions, error invariant 50 checked, 0 FAIL in EN and FR; FASTAPI-TEXT2SQL-295 closed. No evaluator code change. |
| 2.24.61 | 2026-12-11 | Result `report-new-evals-2971-3011-api-1-1-21-features-20261211.txt` after the French rerun of 2978, 2981, 2982, 2984, 2990, 3003 and 3004 on API 1.1.21 with the fixes of fastapi-text2sql `30ed3d4`: 82 of 82 full passes (EN 41/41, FR 41/41), against 6 of 82 at the 2026-12-08 baseline. No evaluator code change. |
| 2.24.62 | 2026-12-11 | New `new-evaluations-naples-riddle-typed-20261211.sql` (route 1): the Naples riddle of a film that does not exist as typed on the private page ("Sorsese"), `COUNT(*) == 0`, typed twin of 3018; on gpt-6-sol the stronger model guessed *Mean Streets* while its own justification ruled it out (FASTAPI-TEXT2SQL-442). No evaluator code change. |
| 2.24.64 | 2026-12-11 | New `new-evaluations-screenplay-facts-20261211.sql` (route 1): 11 questions with French twins for LLM-TASKS-015, written before any of it is implemented. Five need the two new columns of `T_WC_T2S_MOVIE_SCRIPT` (`NIGHT_SCENE_SHARE`, `LOCATION_COUNT`) and fail on API 1.1.21; two guard what the API already computes (share of interiors, a character's share of the dialogue); four assert facts that only reading the screenplays gives (*Gladiator* among the films with gladiator fights, *JFK* among the political assassinations, Dublin for *Flora and Son*, Indianapolis for *The Fault in Our Stars*) and fail until the extraction is loaded. Baseline asked to the live API on 2026-12-11. No evaluator code change. |
| 2.24.65 | 2026-12-11 | Result `new-evaluations-screenplay-facts-20261211-20261211.txt`: the 11 questions of LLM-TASKS-015 inserted as evaluations 3035 to 3045 (3035 to 3041 in *Movies - Screenplay Queries*, 3042 and 3043 in *Movies - Topics Queries*, 3044 and 3045 in *Movies - Where the story takes place*). No evaluator code change. |
| 2.24.66 | 2026-12-12 | New `update-evaluations-screenplay-facts-20261212.sql` (route 1): evaluation 3043 of LLM-TASKS-015 moves from "a political assassination" to "a government cover-up". The pilot had given *JFK* the theme political assassination; the full reading of the 1,195 screenplays names it otherwise, so the question could never pass on what will be loaded. The new one fails on API 1.1.21 (28 films, *JFK* absent) and passes once the themes read in the screenplays reach the topics. No evaluator code change. |
| 2.24.67 | 2026-12-12 | Result `update-evaluations-screenplay-facts-20261212-20261212.txt`: 1 row updated, evaluation 3043 now asks "Which films are about a government cover-up?". No evaluator code change. |
| 2.24.69 | 2026-12-12 | New `check-song-performer-evals-ground-truth.sql` (route 1): ground truth for the evaluations of the song performers and usages (TMDB-MOVIE-PREPROCESS-077, process 77), read from Wikidata P175 and the Wikipedia song rows before the process runs. No evaluator code change. |
| 2.24.70 | 2026-12-12 | README repaired: 2.24.69 inserted its history row after every line of the file; restored from 2.24.68 with the row in its place. Result `check-song-performer-evals-ground-truth-20261212.txt`. |
| 2.24.71 | 2026-12-12 | New `new-evaluations-song-performers-20261212.sql` (route 1): 6 questions EN and FR on song performers and usages (Queen, David Bowie, The Beatles, Le Freak over the end credits, the performers of Wayne's World, and a guard on Bowie's acting credits), written before the API learns process 77 of tmdb-movie-preprocess (TMDB-MOVIE-PREPROCESS-077). No evaluator code change. |
| 2.24.72 | 2026-12-12 | `new-evaluations-song-performers-20261212.sql`: the category is taken from evaluation 2996 (its description was renamed after the batch of 2026-12-01, so the first run inserted nothing). |
| 2.24.73 | 2026-12-12 | Result `new-evaluations-song-performers-20261212-20261212.txt`: evaluations 3046 to 3051 in category 74. The API change is fastapi-text2sql PR #53, to serve once process 77 of tmdb-movie-preprocess has run. |
| 2.24.74 | 2026-12-12 | New `check-song-performer-evals-ids.sql` (route 1): the TMDb movie ids and Wikidata song ids for the query-result assertions of 3046-3051 (an assertion names ids, never a text value). |
| 2.24.75 | 2026-12-12 | Result `check-song-performer-evals-ids-20261212.txt`. New `update-evaluations-song-performers-ids-20261212.sql` (route 1): the query-result assertions of 3047-3050 name TMDb movie ids or Wikidata song ids instead of counts (rule of Philippe: an assertion tests an id, never a text value); 3047 becomes a list question. |
| 2.24.76 | 2026-12-12 | Result `update-evaluations-song-performers-ids-20261212-20261212.txt`: 3046-3051 all assert ids. |
| 2.24.77 | 2026-12-12 | New `check-song-performer-evals-after-077.sql` (route 1): the ids asserted by 3046-3050 checked against the tables after the first run of process 77. |
| 2.24.78 | 2026-12-12 | Result `check-song-performer-evals-after-077-20261212.txt`: every id asserted by 3046-3050 holds after the first run of process 77 (Queen 63 films, David Bowie 116, The Beatles 143, items and page text together). |
| 2.24.79 | 2026-12-12 | New `check-character-evals-ground-truth-20261212.sql` (route 1, read only): the T2S movies, series and persons Wikidata ties to the characters the next lot will name (the Joker, Q, Sherlock Holmes, Batman, Dracula, Maigret, Darth Vader, Napoleon, Moneypenny), with the TMDb spelling of each credit and the homonym films a bare-name comparison returns today. TMDB-MOVIE-PREPROCESS-079. No evaluator code change. |
| 2.24.80 | 2026-12-12 | Result `check-character-evals-ground-truth-20261212-20261212.txt`. New `new-evaluations-characters-20261212.sql` (route 1): 11 questions EN and FR on characters as an entity (the Joker and its homonyms, Q in the Bond films under "Major Boothroyd", every Sherlock Holmes in films and series, Batman credited "Bruce Wayne / Batman", Count Dracula, Maigret, Darth Vader and "Dark Vador", Napoleon, Miss Moneypenny), categories 15 and 32, written before the character entity exists (TMDB-MOVIE-PREPROCESS-079). No evaluator code change. |
| 2.24.81 | 2026-12-12 | Result `new-evaluations-characters-20261212-20261212.txt`: evaluations 3052 to 3062, every asserted id present with an image. Baseline on the live API 1.1.21 (22 questions through `verify_api.py`, 100 rows per page, cache write off): 0 pass of 22, each for the expected reason (homonyms of the Joker returned, "Major Boothroyd" and "Bruce Wayne / Batman" credits missed, "Dark Vador" and "comte Dracula" return nothing). |
| 2.24.82 | 2026-12-12 | New `check-screenplay-campaign-20261212.sql` (route 1, read only): before the campaign on the screenplay questions on API 1.1.21 (evaluations 3035 to 3045, and 3001 to 3011 as regression), the eligibility of each evaluation, the live executions per namespace (the evaluator skips a question that already holds one), the soft-deleted rows and the cache rows of these questions. No evaluator code change. |
| 2.24.83 | 2026-12-12 | Result `check-screenplay-campaign-20261212-20261212.txt`: the 22 evaluations are eligible in both languages; 3035 to 3045 have no execution; 3001 to 3011 hold 22 live runs in the production namespace (entity identification on gpt-6.2-sol, 2026-12-11, all passing) and 22 in the 2026-12-08 baseline namespace (gpt-6.1-sol). New `retire-executions-3001-3011-20261212.sql` (route 2): soft-deletes those 22 production runs so the campaign asks 3001 to 3011 again on 1.1.21, as a regression of the prompt that gained `LOCATION_COUNT` and `NIGHT_SCENE_SHARE`; the baseline rows stay. New `report-screenplay-campaign-api-1-1-21.sql` (route 1, read only): runs found against the 44 expected, scores per evaluation and language, totals per lot, assertion detail of the failures. Campaign: `EVAL_IDS=3001,3002,3003,3004,3005,3006,3007,3008,3009,3010,3011,3035,3036,3037,3038,3039,3040,3041,3042,3043,3044,3045 API_VERSION=1.1.21 ./text2sql-eval.sh`. No evaluator code change. |
| 2.24.84 | 2026-12-13 | New lot `new-evaluations-characters-resolver-20261213.sql` (route 1): three evaluations for the character resolver, in service since 2026-12-13 (FASTAPI-TEXT2SQL-444): a misspelled name ("Sherlok Holmes", corrected at ratio 96.6), two characters in one film (Batman and the Joker), and the absence of a character (the James Bond films without Q). IS_EVAL = 1, not samples. Each form passed in English and French on the serving instance before the lot was written. Measured the same day through `verify_api.py` (cache read off): evaluations 3052 to 3062 pass 21 of 22 (0 of 22 on the code before); the one failure, "Bond films where Q appears" in English, comes from the collection resolver, which reads "Bond films" as "Boon Collection". |
| 2.24.85 | 2026-12-13 | Result `new-evaluations-characters-resolver-20261213-20261213.txt`: evaluations 3063 (misspelled name), 3064 (two characters) and 3065 (absence of a character) created, every asserted id exists, and no cast credit is spelled "Sherlok Holmes". |
| 2.24.86 | 2026-12-13 | Screenplay campaign on API 1.1.21 run (evaluations 3001 to 3011 as regression, 3035 to 3045 new, English and French): result `report-screenplay-campaign-api-1-1-21-20261213.txt`, 44 runs of 44, 42 full passes. Regression 3001 to 3011: 10 of 11 in English, 11 of 11 in French. New 3035 to 3045: 11 of 11 in English, 10 of 11 in French. Failures: 3003 en (scene count of The Godfather read from the right column but on five rows of technical attributes) and 3038 fr (the places where the story of Le Parrain is set, listed in place of the screenplay's `LOCATION_COUNT`). New `clear-cache-screenplay-failures-20261213.sql` (route 1, writes `T_WC_T2S_CACHE` only): deletes the raw and anonymized cache rows of those two wrong answers, which the campaign had stored and which the anonymized row would have served for any film. No evaluator code change. |
| 2.24.87 | 2026-12-13 | Result `clear-cache-screenplay-failures-20261213-20261213.txt`: 4 cache rows deleted (the raw and the anonymized row of 3003 en and of 3038 fr), none left; the passing rows of the campaign stay. Cause of both failures, read in the API logs and replayed: the SQL step reads the right column on the film's row, then the answer-entity classifier expects `technical` (3003 en) or `location` (3038 fr) and its guard makes the query regenerate on the wrong table. The fix belongs to the API (one example in the classifier rules), not to the evaluations. No evaluator code change. |
| 2.24.88 | 2026-12-13 | New `retire-executions-3003-3038-20261213.sql` (route 2): retires the 4 live runs of evaluations 3003 and 3038 on API 1.1.21 (production namespace, English and French) so the evaluator asks them again after the API fix of the answer-entity classifier (fastapi-text2sql `e5ca0de`, one example in the classifier rules, version unchanged). Replayed on the green instance with the fix before the rerun: 3038 fr right 3 times of 3, 3003 en 2 of 2, the English twin of 3038 once, and two controls unchanged (story setting answered by locations, most talkative character by persons). No evaluator code change. |
| 2.24.89 | 2026-12-13 | New `check-446-447-evaluation-ids.sql` (route 1, SELECT only), before the evaluations of FASTAPI-TEXT2SQL-446 ("Bond films" resolved to "Boon Collection") and -447 (a character name typed without its accents not resolved): checks the ids of the James Bond and Boon collections and their films, picks the films of the character Cleopatra whose credit is spelled "Cleopatra", and counts the resolvable aliases with accents and the names borne by two characters that differ by accents alone. No evaluator code change. |
| 2.24.90 | 2026-12-13 | Result `check-446-447-evaluation-ids-20261213.txt`: collection 84 James Bond (27 films), 3457 Boon (Boon, Red Stone); the character Cleopatra (wd:Q635) has 14 films credited "Cleopatra"; 14,272 of 139,461 resolvable aliases carry a character outside ASCII; 7 names are borne by two characters and differ by accents alone ("Irène Adler" 12 works, "Irene Adler" 34). New `new-evaluations-446-447-20261213.sql` (route 1, writes `T_WC_T2S_EVALUATION` only): "List the Bond films" (646, 657, 658, never Boon), the guard "Films of the Boon collection", "Films avec Cleopatre comme personnage" with its English twin (8095, 330627, 98632), and an SQL assertion on 3061 requiring the literal 'Napoleon'. Written before the fix of FASTAPI-TEXT2SQL-446 and -447. No evaluator code change. |
| 2.24.91 | 2026-12-13 | Result `new-evaluations-446-447-20261213-20261213.txt`: evaluations 3066 (List the Bond films), 3067 (Films of the Boon collection) and 3068 (Films with Cleopatra as a character / Films avec Cleopatre comme personnage) created, SQL assertion set on 3061. Baseline on API 1.1.21 (blue, cache off), before the fix of FASTAPI-TEXT2SQL-446 and -447 (fastapi-text2sql pull request 57): 3054 en, 3066 en and fr, 3068 fr and 3061 fr (SQL assertion, the SQL says 'Napoléon') fail; 3067 passes in both languages. No evaluator code change. |
| 2.24.92 | 2026-12-13 | **`retire-executions-442-category-52-20261213.sql`** (voie 2): soft-deletes the live 1.1.21 executions (production namespace, entity identification on gpt-6.2-sol) of category 52 and of 3034, so the evaluator replays them on the same version after the `unsupported_clues` guard of FASTAPI-TEXT2SQL-442 (fastapi-text2sql pull request 55, main 2727dd9, live on green 2026-12-13): 3018 and 3034 must now decline in French too, and the riddles of category 52 that have a film must still return it. Section 5 prints the `EVAL_IDS` list for the rerun. No evaluator code change. |
| 2.24.93 | 2026-12-14 | Result `report-screenplay-campaign-api-1-1-21-20261214.txt`: after the retirement of the 4 runs of 3003 and 3038 and their rerun on green (fix of the answer-entity classifier, fastapi-text2sql `e5ca0de`), the screenplay campaign on API 1.1.21 reaches **44 full passes of 44**: regression 3001 to 3011 at 11/11 en and 11/11 fr, new 3035 to 3045 at 11/11 en and 11/11 fr (42 of 44 on 2026-12-13). No evaluator code change. |
| 2.24.94 | 2026-12-14 | New `check-cache-screenplay-answers-20261214.sql` (route 1, read-only): lists the screenplay answers cached under API 1.1.21 since 2026-12-12 whose SQL skips `T_WC_T2S_MOVIE_SCRIPT` or whose answer entity is `technical` or `location` (the shape of the two failures fixed by fastapi-text2sql `e5ca0de`), to read before any cleanup. No evaluator code change. |
| 2.24.95 | 2026-12-14 | Result `check-cache-screenplay-answers-20261214-20261214.txt`: 36 raw and 20 anonymized screenplay rows cached under 1.1.21 since 2026-12-12, all from the campaign, all reading `T_WC_T2S_MOVIE_SCRIPT` with a right answer entity: no suspect, nothing to delete. LLM-TASKS-015 and DATA-DISTRIBUTION-005 being closed, their 20 one-off files (screenplay evaluations, checks, retirements, cache clear, campaign report and results) move to `archive/`. No evaluator code change. |
| 2.24.96 | 2026-12-14 | Correction of the 2.24.95 row: 20 files moved to `archive/`, not 23. No evaluator code change. |
| 2.25.0 | 2026-12-14 | **Any provider for any task, embeddings included** (PROVIDER-INDEP-004). `--embedding-model` (`EMBEDDING_MODEL`): `text-embedding-3-large` or `gemini-embedding-2`, in the run signature (`EMBEDDING_MODEL` column, NULL = OpenAI; `_emb-` export suffix), echo-checked; `migrate-evaluation-execution-embedding-model.sql` (voie 2). `--translation-model` (`TRANSLATION_MODEL`) routes `gemini-*` to Google. The API's 401 `provider_key_required` stops the run with the missing provider named. JSON export `api_input` gains `vision_model` and `embedding_model`. `google-genai` in `requirements.txt`. Needs the API with PR #59 for anything but the defaults. |
| 2.23.1 | 2026-11-24 | `compare-terra-1-1-20.py` moved to `archive/` (GPT-6-008 closed, superseded by `compare-arms.py`); its `ROOT` now points to the repo root, so it still runs as `archive/compare-terra-1-1-20.py`. |
| 2.23.0 | 2026-11-24 | **TEXT2SQL-EVAL-013, `compare-arms.py`**: paired comparison of any two campaigns, with an exact McNemar test, a 95 % interval and a verdict (gain, loss, within noise), per language and pooled by question; scorable rate, normalised gain, per-category flips, cost and latency per arm. Generalises `archive/compare-terra-1-1-20.py`, whose discordant counts it reproduces on Terra against Sol 1.1.20 (EN raw +10, adjusted +1; FR raw +6, adjusted −1): within noise in both languages and pooled (p = 0.85 adjusted). See §9. |
| 2.22.12 | 2026-11-23 | **Default vision model `gpt-6.2-sol`** (`--vision-identification-model`, `VISION_IDENTIFICATION_MODEL`), following the API's own default. Vision campaign on 1.1.20, 83 images per language: `gpt-6.2-sol` 53/83 EN and 53/83 FR, `gpt-6.2-astra` 53 and 51, `gpt-6-astra` 50 and 51, `claude-fable-5-2` 36 and 38; vision cost for both languages $2.28 against $9.13 and $11.82. Older image runs keep their own `VISION_MODEL` namespace. |
| 2.22.10 | 2026-11-17 | **`retire-executions-gpt-6-2-flex-20261117.sql`** (voie 2): soft-deletes the 438 rows of the first GPT-6.2 complex-slot runs (EN 99 + 99, FR 120 + 120). OpenAI refuses Flex on the 6.2 line with a 400, the evaluator asks for Flex on any GPT-6 model, and the API did not retry a 400, so no complex call ever ran. The API now sends `gpt-6.2-*` at the standard tier. No evaluator code change. |
| 2.22.9 | 2026-11-17 | GPT-6.2 campaign against the 6.1 line: `text2sql-eval.sh` lists the six runs of the three arms (complex slot on the escalated subset against `gpt-6.1-sol`, first pass on the full bank, vision against `gpt-6-astra`), each on `gpt-6.2-sol` and `gpt-6.2-astra`. The API prices both models from the same day (`llm_costs.py`). No evaluator code change. |
| 2.22.3 | 2026-11-15 | `cache-pass-report.sql`: `served_from_cache` is read as `'true'` or `'1'` (MariaDB's `JSON_VALUE` returns 1 for JSON true), so a cached answer is no longer reported as "not served from cache". Carries `cache-pass-report-20261115.txt`, first report on 2935, 2937, 2938 (API 1.1.20). |
| 2.22.2 | 2026-11-15 | `cache-pass-report.sql`: `SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci` first, the agent connection defaulted to `utf8mb4_general_ci` and the report stopped on ERROR 1267. |
| 2.22.1 | 2026-11-15 | `cache-pass-report.sql`: "no fresh row to compare" is tested after the representation and chain-anchor checks, so a cache pass on questions never run normally still shows those differences from the warm-call summary. Carries `migrate-evaluation-execution-cache-pass-20261115.txt` (column `CACHE_PASS` added). |
| 2.22.0 | 2026-11-15 | **`--cache-pass`** (TEXT2SQL-EVAL-007, `CACHE_PASS=1` in `text2sql-eval.sh`), off by default: phase 11 asks each question warm then from the cache and stores the cached answer under `CACHE_PASS = 1` (export `_cache`), with `JSON_RESULT.cache_pass` (both calls summarised by `cache_pass_summary()`, `served_from_cache`). The phase-11 request loop moved into `post_text2sql()`, unchanged. `migrate-evaluation-execution-cache-pass.sql` (voie 2) adds the column; `cache-pass-report.sql` (voie 1) compares fresh and cached rows. Written for FASTAPI-TEXT2SQL-389 (the chain loses its anchor on an exact cache hit). |
| 2.21.6 | 2026-11-11 | `AGENTS.md`: the PHP pages that read the evaluation tables moved from `tmdb-front` to `t2s-front`. No code change. |
| 2.21.3 | 2026-11-10 | **`migrate-screens-evaluation-fields.sql`** (voie 2, writes two rows of `T_WC_FORM`): the back-office screens `t2seval.php` and `t2sevalexec.php` declare the columns their tables gained (vision, resolution mode, tokens, Flex, models, costs, timings), in the record view and in the list. No evaluator code change. |
| 2.20.8 | 2026-11-08 | **`retire-executions-372-20261108.sql`** (voie 2): soft-deletes the 1.1.20 rows of 2692 to 2704 so the person side of the homonym evaluations is re-run on the same version with FASTAPI-TEXT2SQL-372 (fastapi-text2sql `0038f39`); baseline persons 0/24, expected 24/24 with the control 2704 still two rows. No evaluator code change. |
| 2.20.9 | 2026-11-10 | **`new-evaluations-373-misattributed-crew-role.sql`** (voie 1): seven questions with French twins (category 4) where the question gives a person a crew role they do not hold on the work meant (Tarantino "directed" the Cliff Booth sequel, Spielberg Poltergeist and Gremlins, Burton The Nightmare Before Christmas), plus a no-role 2026 question and a right-role control; `answer =~ <actual director>` on four of them. **`check-373-crew-credits.sql`** (voie 1) confirms the credits first. For FASTAPI-TEXT2SQL-373. No evaluator code change. |
| 2.20.10 | 2026-11-10 | Results of `check-373-crew-credits.sql` (every credit confirmed: Tarantino Writing only on 1457866, Directing on 466272; Spielberg Writing and Production on 609, Production on 927; Burton Production and Writing on 9479) and of `new-evaluations-373-misattributed-crew-role.sql` (2705 to 2711 inserted). No evaluator code change. |
| 2.20.11 | 2026-11-10 | Archive of the closed -355 extension, -368 and -372 one-off files with their results (`check-355-homonyms-series-persons`, `new-evaluations-355-series-persons`, `retire-executions-368-20261108`, `update-evaluations-368-answer-identifier`, `retire-executions-372-20261108`) into `archive/`; FASTAPI-TEXT2SQL-372 closed by evaluation (persons 24/24). No evaluator code change. |
| 2.20.13 | 2026-11-10 | **`new-evaluations-367-340.sql`** (voie 1, not yet applied): four descriptive identifications naming an actor (Cast Away, The Devil Wears Prada, The Truman Show, Breaking Bad) for FASTAPI-TEXT2SQL-367 first shape, and two character questions (Spider-Man, Peter Parker) asserting Holland, Maguire and Garfield for FASTAPI-TEXT2SQL-340. Ids read in `check-367-340-ids.sql` (result committed). No evaluator code change. |
| 2.20.14 | 2026-11-10 | README repair: the 2.20.13 commit had appended its history row after every line of this file (a `sed` with an empty address); restored from 2.20.12 with the row once. |
| 2.20.16 | 2026-11-10 | **`new-evaluations-preprocess-071-award-wins.sql`** (voie 1): three questions with French twins for TMDB-MOVIE-PREPROCESS-071 (award wins one row per win, with year and work): the Best Actress Oscar of 1982 (category 49), the films of Katharine Hepburn's Best Actress Oscars (49), the César for Best Film of 2010 (11); `RESOLUTION_MODE = 'standard'`, `ASSERTIONS_SQL_QUERY` on the new columns (`AWARD_YEAR`, `ID_MOVIE_FOR`). Written before the build, failing by design until the first build of process 44. The family side is measured by 2313 and 2349, already in the bank. Header version line realigned on `VERSION` (it had stayed at 2.20.14 through 2.20.15). |
| 2.20.17 | 2026-11-10 | Result of `new-evaluations-preprocess-071-award-wins.sql` (`new-evaluations-preprocess-071-award-wins-20261110.txt`): evaluations **2712**, **2713**, **2714**, each with its French twin. Baseline of the same day on Blue 1.1.20, cache off, before the migration: all three fail in both languages, as intended. 2712 EN has no year in its SQL (50 rows); 2714 returns 26 rows without a year; 2713 EN reaches the four films by an indirect join; 2712 FR and 2713 FR resolve "Oscar de la meilleure actrice" to `AWARD_NAME_FR = 'Ophir de la meilleure actrice'` although the exact French name exists on award 269, an entity-resolution defect with its own FASTAPI-TEXT2SQL ticket. No evaluator code change. |
| 2.20.18 | 2026-11-10 | `new-categories-vision.sql` (FASTAPI-TEXT2SQL-277): the parent category "Vision - Image Input" under 1 and its eight children (Posters and Printed Media, Film and Series Frames, Screen Photos, Physical Media, Source Books and Adaptations, Faces, Iconic Objects, Unidentifiable), for the image-input evaluations that will compare gpt-6-astra and claude-fable-5-2. Voie 1, not yet run. No evaluator code change. |
| 2.20.19 | 2026-11-10 | Vision evaluation candidates (FASTAPI-TEXT2SQL-277): `vision-evals-review.csv` (96 unique images of the upload history, one per identified work), `vision-evals-review.py` and the local judge page `vision-evals-review.html` it builds (yes / no, category, valid answer, clues, remove, autosave, CSV export and import); Philippe's judgments `vision-evals-review-judged-20261110.csv` (87 kept, then 4 unsettled rows removed: 83); `check-vision-evals-ids.sql` (voie 1) resolves their expected TMDb ids. Result of `new-categories-vision.sql`: categories 63 to 71. No evaluator code change. |
| 2.20.20 | 2026-11-10 | FASTAPI-TEXT2SQL-277: `migrate-evaluation-vision.sql` (voie 2, not yet applied) adds INPUT_KIND, INPUT_IMAGE_PATH and ASSERTIONS_VISION_IDENTIFICATION to the bank, VISION_MODEL, VISION_IDENTIFICATION_PROCESSING_TIME and ASSERTIONS_VISION_IDENTIFICATION_SCORE to the executions. `new-evaluations-vision.py` writes `new-evaluations-vision.sql` (voie 1, after the migration): 83 image evaluations, expected identification checked in the base by `check-vision-evals-ids.sql` (result `-20261110.txt`), IS_EVAL = 0 until the runner reads images; `fixtures-vision-files.txt` lists the 83 pictures to copy into the evaluator fixtures. No evaluator code change. |
| 2.20.21 | 2026-11-10 | FASTAPI-TEXT2SQL-277 applied: `migrate-evaluation-vision.sql` run by Philippe (`-20261110.txt`: six columns, 1697 bank rows and 18805 executions all NULL); `new-evaluations-vision.sql` (voie 1, `-20261110.txt`): evaluations **2732 to 2814**, 83 image evaluations in categories 64 to 70, IS_EVAL = 0 until the runner reads images. The 83 pictures are in `shared_data/text2sql-eval/fixtures/vision` on the VPS (md5 checked on the local mirror). Category exports 63 to 71 added under `data/evaluation_category/`. No evaluator code change. |
| 2.21.0 | 2026-11-10 | **Image evaluations (FASTAPI-TEXT2SQL-277), §4.9.** `--input-kind image` and `--vision-identification-model` (`INPUT_KIND`, `VISION_IDENTIFICATION_MODEL` in `text2sql-eval.sh`): phase 11 runs the image rows only, deposits each fixture on `POST /uploads/vision` and asks with `image_ref` and `llm_model_vision` (cache write forced off; deposit failure, unreadable image or a vision-model echo mismatch stop the run). `VISION_MODEL` joins the run signature through `late_models_clause()` (text runs: NULL), the export folder gets `_vis-<model>`. Phase 20 scores `ASSERTIONS_VISION_IDENTIFICATION` into `ASSERTIONS_VISION_IDENTIFICATION_SCORE`, out of the total score, and copies `VISION_IDENTIFICATION_PROCESSING_TIME`. The pre-flight counts image rows, checks the fixtures and the vision columns. `test-vision-identification.py` (25/25); replay of gpt-6-astra history 64/83. `update-evaluations-vision-is-eval.sql` (voie 1, not yet run) opens 2732 to 2814 to the campaigns. |
| 2.20.19 | 2026-11-10 | Result of `new-evaluations-367-340.sql`: inserted as **2715 to 2718** (FASTAPI-TEXT2SQL-367, actor plus role description) and **2719, 2720** (FASTAPI-TEXT2SQL-340, Spider-Man and Peter Parker). |
| 2.20.20 | 2026-11-10 | **`new-evaluations-timeline-20261110.sql`** (voie 1): ten "when" questions with French twins for the `timeline` representation of phase 2 lot A (result representations): eight film series (category 47) and two directors' filmographies (category 4), `ASSERTIONS_RESULT_SHAPE = 'representation == timeline; intent.task == value'`, `ASSERTIONS_SQL_QUERY` on the expected ids (Harry Potter on the row count). Answers checked on Blue 1.1.20; failing by design until the API emits `timeline` (today value-cards). No evaluator code change. |
| 2.20.21 | 2026-11-10 | `new-evaluations-timeline-20261110.sql` applied (voie 1); it ends without a SELECT, so **`check-timeline-20261110.sql`** (voie 1) reads the ten rows back. No evaluator code change. |
| 2.20.22 | 2026-11-10 | Result of `check-timeline-20261110.sql`: the timeline evaluations are **2721 to 2730**. **`update-evaluations-phase2-lot-a.sql`** (voie 1, approved by Philippe): the representation clause of the sequence questions 2600 to 2609 moves from `card-grid` to `sequence-strip`, that of the trend questions 2610 to 2619 from `table` to `trend-columns` (phase 2 lot A); other clauses untouched. No evaluator code change. |
| 2.20.23 | 2026-11-10 | Result of `update-evaluations-phase2-lot-a.sql` committed: 2600 to 2609 assert `sequence-strip`, 2610 to 2619 `trend-columns` (2614 keeps `unit(any) == minutes`). No evaluator code change. |
| 2.20.23 | 2026-11-10 | **`check-374-ids.sql`** (voie 1, read-only): the ids for the control evaluation of FASTAPI-TEXT2SQL-374 (an exact French award name resolved to another award), the winners of the Academy Award and of the Ophir Award for Best Actress. No evaluator code change. |
| 2.20.24 | 2026-11-10 | **`new-evaluations-374-award-exact-name.sql`** (voie 1): one control evaluation with its French twin for FASTAPI-TEXT2SQL-374, "Who won the Academy Award for Best Actress?" / "Qui a remporté l'Oscar de la meilleure actrice ?" (category 49): Katharine Hepburn present, three winners of the Ophir Award absent, more than 50 rows. `check-374-ids.sql`: category column corrected. No evaluator code change. |
| 2.20.25 | 2026-11-10 | `new-evaluations-374-award-exact-name.sql` applied (voie 1): the control evaluation of FASTAPI-TEXT2SQL-374 is **2731**. Baseline on Blue 1.1.20, direct calls, cache off: English passes (82 winners, Katharine Hepburn among them), French fails as intended (`AWARD_NAME_FR = 'Ophir de la meilleure actrice'`, 21 rows, the three excluded winners present). Result of `check-374-ids.sql` (82 persons and 100 win rows for the Oscar, 21 and 24 for the Ophir, no winner of both). No evaluator code change. |
| 2.20.26 | 2026-11-10 | **`new-evaluations-371-character-nicknames.sql`** (voie 1): eight questions with French twins (categories 42 and 32) naming a character by a nickname absent literally from every credit (the Bionic Woman, the Bionic Man, the Little Tramp, the Caped Crusader, the Man of Steel, the Merc with a Mouth, the Web-Slinger, Hannibal the Cannibal), for FASTAPI-TEXT2SQL-371 step 4: a raw `Character_name` substitution meeting 0 rows is today read as an authoritative empty (5 of the 89 authoritative empties of 1.1.20, all wrong, from 2220 and 2666). Ids measured in fastapi-text2sql `doc/sql/check-371-character-nicknames*-20261110.txt`. `VERSION` restored above 2.20.25 (the 2.20.19 and 2.20.20 commits of the vision session had set it back). No evaluator code change. |
| 2.20.27 | 2026-11-10 | Archive: FASTAPI-TEXT2SQL-374 is closed, so `check-374-ids.sql`, `new-evaluations-374-award-exact-name.sql` and their `-20261110.txt` results move to `archive/`. No evaluator code change. `VERSION` and the header line are realigned on this table: concurrent sessions had left `VERSION` at 2.20.23 and the header at 2.20.25 while the rows reached 2.20.26. |
| 2.21.1 | 2026-11-10 | **`retire-executions-374-20261110.sql`** (voie 2): soft-deletes the French 1.1.20 rows of 2712 and 2713 (FASTAPI-TEXT2SQL-374, written before the fix, score 0), so `EVAL_IDS=2712,2713 EVAL_LANGUAGE=fr` replays them on the same version. No evaluator code change. The header line, left at 2.20.27 by the 2.21.0 commit, follows `VERSION` again. |
| 2.21.2 | 2026-11-10 | **`check-vision-campaign.sql`** (voie 1, read-only): scores of the two image campaigns (FASTAPI-TEXT2SQL-277), per vision model and language, then per image with gpt-6-astra and claude-fable-5-2 side by side. Also carries `update-evaluations-vision-is-eval-20261110.txt` (83 rows switched to `IS_EVAL = 1`). |
| 2.21.4 | 2026-11-10 | **Prompt-cache guard ignores the vision task** (FASTAPI-TEXT2SQL-277). Each image is a new prompt of about 7,000 tokens, so `vision_identification` never reads from cache; counted as a cacheable task, it stopped both image campaigns of 2026-11-10 (gpt-6-astra and claude-fable-5-2) at call 23, 3 warm-up plus 20 misses, after 2732 to 2743 in English and 2732 to 2742 in French and before phase 20, so no row was scored. Text tasks are still guarded. `check-vision-campaign-20261110.txt`: the 23 unscored rows per model. |
| 2.21.5 | 2026-11-11 | Result of `retire-executions-374-20261110.sql` (run by Philippe on 2026-11-10: `fr`, 2 executions, 2 evaluations, nothing left live). The replay `EVAL_IDS=2712,2713 EVAL_LANGUAGE=fr` on 1.1.20 passes both (rows 20577 and 20578, total score 1.0): 2712 FR returns `ID_PERSON` 6598 alone, 2713 FR the four films. FASTAPI-TEXT2SQL-374 being closed, the file and its result go straight to `archive/`. No evaluator code change. |
| 2.21.7 | 2026-11-11 | **Image campaign results, gpt-6-astra vs claude-fable-5-2** (FASTAPI-TEXT2SQL-277 and -375). `check-vision-campaign-20261111.txt`: 83 images per language on API 1.1.20, Astra 63/83 en and 64/83 fr, Fable 49/83 and 51/83; Fable answers "nothing identified" 48 times out of 166 against 18 for Astra, and names a wrong work 18 times against 21. **`vision-campaign-misses.py`** re-scores without the Faces category (Astra 57/74 and 58/74, Fable 48/74 and 50/74) and without any expected person (54/70 and 55/70 against 47/70 and 49/70), and writes `vision-misses-review.csv`, the 22 images both models missed (36 image-language pairs) with the answers of both models in both languages. `vision-evals-review.py` takes `--csv` and `--title`, so the same judge page builds `vision-misses-review.html` (own localStorage key, export `vision-misses-review-judged-YYYYMMDD.csv`, images read from the fixtures mirror); the candidates page shows the expected answer even when Astra had none. |
| 2.21.8 | 2026-11-11 | **`new-evaluations-376-378.sql`** (voie 1): ten questions with French twins, ids 2830 to 2839 set explicitly, for phase 2 lot A. 2830 to 2834 for FASTAPI-TEXT2SQL-376 (a "when" or "in order" question orders by date, never by rating; "movies" next to a collection queries the films alone; 2834 is the control, a saga with no type word keeps the series), 2835 for -377 (the Star Wars Skywalker saga), 2836 to 2839 for -378 (a per-year trend stops at the current year; 2839 the counter-example, announced films after 2026). Order read by `CELL(0, 0)` / `CELL(1, 0)`, film scope and current-year cap by `ASSERTIONS_SQL_QUERY` regexes (no hard-coded year). Baseline on Blue 1.1.20, cache off: 13 of 20 calls fail. No evaluator code change. |
| 2.21.9 | 2026-11-11 | Result of `new-evaluations-376-378.sql` (`new-evaluations-376-378-20261111.txt`): evaluations **2830** to **2839** inserted with their French twins. **`update-evaluations-376-378-proposal.sql`**, a proposal not run: `CELL(0, 0)` order checks on the sequences 2601 to 2609 (2605 left out) and the current-year regex on the trends 2611, 2613, 2617 and 2619; on the 1.1.20 exports it would turn 2604 and the four trends red. No evaluator code change. |
| 2.21.10 | 2026-11-11 | **`retire-executions-376-378-20261111.sql`** (voie 2, not yet run): soft-deletes the 1.1.20 rows of 2600 to 2619 and 2721 to 2730, so the campaign re-runs them on the same version once Blue carries the prompt fix of FASTAPI-TEXT2SQL-376 to -378 (fastapi-text2sql `45bacfa`); the header gives the `EVAL_IDS` list of the forty questions with 2830 to 2839. No evaluator code change. |
| 2.21.25 | 2026-11-12 | **`new-evaluations-355-heroes.sql`** (voie 1, not yet run): one question with its French twin, category 62, for the Heroes tagline riddle of *Guess before my AI* (GUESS-192, episode 53), `"Save the cheerleader, save the world." Name the series.`, asserting `COUNT(*) == 1 AND ID_SERIE IN (1639)` (the 2026-10-31 takes returned Heroes 2006 and the Chilean Heroes 2007, TMDb 5365) plus the -368 answer clause; IS_SAMPLE and IS_SHOWCASE. Guards FASTAPI-TEXT2SQL-355 (series side) against regression; passes on Blue 1.1.20 (API call of 2026-11-11, `picked`, one row). No evaluator code change. |
| 2.21.26 | 2026-11-12 | Result of `new-evaluations-355-heroes.sql` (`new-evaluations-355-heroes-20261112.txt`): evaluation **2940** inserted with its French twin (Heroes riddle, GUESS-192); the base holds both namesakes, 1639 (tt0813715, 267 663 votes) and 5365 (tt1042704, 112 votes). No evaluator code change. |
| 2.20.7 | 2026-11-08 | **`retire-executions-371-20261108.sql`** (voie 2): soft-deletes the 1.1.20 rows of 2669 to 2678 so the series and bare-surname pairs are re-run with the person rescue of FASTAPI-TEXT2SQL-371 (fastapi-text2sql `1cb4345`). Baseline 14/20: series 10/10, bare surnames 4/10. No evaluator code change. |
| 2.20.6 | 2026-11-08 | Results committed: `new-evaluations-355-series-persons.sql` (evaluations **2679 to 2704** inserted: series 2679 to 2690, control 2691; persons 2692 to 2703, control 2704) and `retire-executions-368-20261108.sql` (the targeted re-run then closed FASTAPI-TEXT2SQL-368: answer clause 13/13 and answer invariant 0 FAIL in EN and FR). No evaluator code change. |
| 2.20.5 | 2026-11-08 | **`new-evaluations-355-series-persons.sql`** (voie 1, tag `355-EXT`), written before any code at Philippe's request: the FASTAPI-TEXT2SQL-355 homonym evaluations extended from movies to series and persons, same volume (twelve descriptions plus a control each, EN with FR twins). Series (category 62): eleven descriptions and the reverse Heartland (TNT, 289 votes against 23 K), control `Serie Heartland (2007)`. Persons (category 61): twelve descriptions, three where the namesake is more popular (Alan Parker, Michael Gordon, David Grossman) and the reverse Michael Jackson (the television executive), control `Person John Hughes born in 1950`. The -355 code covers `Movie|Serie` rewrites only; the person side is expected red. Result of `check-355-homonyms-series-persons.sql` committed (283 series groups, 93 person groups). No evaluator code change. |
| 2.20.4 | 2026-11-08 | **`check-355-homonyms-series-persons.sql`** (read-only, voie 1): census of series sharing title and first air year, and of persons sharing name and birth year, to extend the FASTAPI-TEXT2SQL-355 evaluations beyond movies (Philippe, 2026-11-08: eleven movie descriptions, one series, no person). No evaluator code change. |
| 2.20.3 | 2026-11-08 | FASTAPI-TEXT2SQL-369 closed (closing campaign 10/10): `new-evaluations-369-partial-title-person.sql` with its result and `retire-executions-369-20261108.sql` moved to `archive/`. Result of `new-evaluations-371-co-constraint-series-persons.sql` committed (2669 to 2678). No evaluator code change. |
| 2.20.2 | 2026-11-08 | **`new-evaluations-371-co-constraint-series-persons.sql`** (voie 1): ten pairs for the co-constrained rescue beyond movie titles. Five series (category 31: Breaking + Bryan Cranston, Thrones + Emilia Clarke, Wire + Dominic West, Bureau + Mathieu Kassovitz against the exact homonym *Le Bureau*, control Lupin + Omar Sy) cover the series path of FASTAPI-TEXT2SQL-369, never evaluated; five reverse cases (category 30: a full title plus a bare surname, Grant, Foster, Phoenix, Clavier, Jackson) are the person branch of FASTAPI-TEXT2SQL-371. Ids measured in fastapi-text2sql `doc/sql/check-371-series-persons-20261108.txt`. No evaluator code change. |
| 2.20.1 | 2026-11-08 | **`retire-executions-368-20261108.sql`** (voie 2): soft-deletes the 1.1.20 rows of 2630 to 2642 so FASTAPI-TEXT2SQL-368 is closed by a re-run on the same version with `d692ad3`; expected answer clause 13 PASS per language and answer invariant 0 FAIL. Result of `update-evaluations-368-answer-identifier.sql` committed (13 rows). No evaluator code change. |
| 2.20.0 | 2026-11-08 | **`answer` clause in the result-shape grammar, and a bank-wide answer invariant** (`result_shape_assertions.py`, §4.8), to close FASTAPI-TEXT2SQL-368 by an evaluation. `answer !~ <regex>` / `answer =~ <regex>` asserts on the sentence the API writes above the result, out of score, tallied apart by `check-result-shape.py` (which reads `answer` from `api_output` even when it recomputes or lacks the shape), so the shape figures do not move (1.1.20: 82 checked, 60 PASS, 22 FAIL per language, unchanged). The invariant `answer !~ (tt\|nm)[0-9]{7}\|matching identifier\|identifiant` runs on every execution whose question types no identifier (Philippe's choice of 2026-11-08: a property of the API, not of one question, so new questions are covered on arrival). On the 1.1.20 exports of 2026-11-06, before `d692ad3`: 993 checked per language, FAIL 11 in EN and 12 in FR, all on the -355 re-entries 2630 to 2641, 25 skipped; no other question of 1.1.15 to 1.1.20 ever leaked an id it was not given. New `test-result-shape-answer.py`. **`update-evaluations-368-answer-identifier.sql`** (voie 1) also writes the clause on 2630 to 2642, the explicit trace of the ticket. |
| 2.19.2 | 2026-11-08 | **`retire-executions-369-20261108.sql`** (voie 2): soft-deletes the 1.1.20 rows of 2664 to 2668 so the five pairs of FASTAPI-TEXT2SQL-369 are re-run on the same version with the collection branch of the co-constrained rescue (fastapi-text2sql `2a4230c`). The targeted campaign of the afternoon scored 9/10: 2666 FR failed, "Astérix" read as a collection and the Animation collection picked; the API logs show the same reading on one English call in three. Result of `new-evaluations-369-partial-title-person.sql` committed. |
| 2.19.1 | 2026-11-08 | README only: five duplicated history rows removed (2.18.16 to 2.18.18, pasted twice by a parallel session); the two 2.18.15 and two 2.18.16 rows that remain are distinct commits of two sessions that used the same numbers on 2026-11-05. Result of `update-evaluations-intent-task.sql` committed (82 rows labelled). No evaluator code change. |
| 2.19.1 | 2026-11-08 | **`new-evaluations-369-partial-title-person.sql`** (voie 1), written before the fix of FASTAPI-TEXT2SQL-369 (a partial title plus a named person resolves the title alone to an exact homonym the person is not credited on, and the empty result is taken as authoritative): five questions with French twins, category 29, `IS_SAMPLE` and `IS_SHOWCASE`. "Raid", "Ch'tis" and "Astérix" with Dany Boon, "Rings" with Viggo Mortensen, and the control "Taxi" with Samy Naceri, whose exact homonym is the right film (its `NOT IN` names the sequels and the remake, so a fallback that widens a correct hit fails). Ids measured in `fastapi-text2sql/doc/sql/check-369-partial-title-person-20261108.txt`. No evaluator code change. |
| 2.19.0 | 2026-11-08 | **`intent.task` clause in the result-shape grammar** (`result_shape_assertions.py`, §4.8), phase 1 of the result-representations epic: asserts the task the API's intent classifier reads (FASTAPI-TEXT2SQL-353), closed vocabulary validated by Philippe (`list`, `value`, `rank`, `count`, `compare`, `sequence`, `trend`), anything else a parse error. On a response without `intent` (any API before -353) the clause is NOT EMITTED: it neither passes nor fails, and `check-result-shape.py` tallies intent clauses on their own line, so the shape figures do not move (1.1.20: 82 checked, 60 PASS, 22 FAIL per language, unchanged). New `test-result-shape-intent.py`. **`update-evaluations-intent-task.sql`** (voie 1, labels validated by Philippe) labels the 82 shape-asserted questions, `list` for the plain list 3 and the id lookups 79 and 80. **Archive** (rule of 2026-10-12, Philippe's OK of 2026-11-08): 27 root files whose operation is closed move to `archive/` (the -349, -355 and -365 batches and checks, GPT-6-007, the 1.1.20 Flex retire and its check, the campaign-speed, export-only-ids, award-nomination and MCU checks, the 1.1.15 analysis); the live mentions in README §4.8, `new-evaluations-20261029.sql` and `new-evaluations-20261031.sql` are repointed. Results of the targeted campaign `EVAL_IDS=2591,2663` (`retire-executions-2591-20261107-20261108.txt`, `new-evaluations-20261107-20261107.txt`): 2663 passes in EN and FR, 2591 fails in both (FASTAPI-TEXT2SQL-362 stays open). |
| 2.18.26 | 2026-11-07 | **Bank refresh and two one-off files, no evaluator code change.** `data/evaluation/` refreshed by the sync of 2026-11-07 (173 files: the assertions of `update-evaluations-20261105.sql`, the evaluations 1119 and 2626 to 2662 of the other session, the samples flags); result of `retire-executions-360names-20261106.sql` committed. **`new-evaluations-20261107.sql`** (voie 1): "How many minutes of Star Wars films are there in total?" with its French twin, the sibling of 2554 and 2556 for FASTAPI-TEXT2SQL-364 (`COUNT(*) == 1 AND CELL(0, 0) > 1000`, `number-card`, minutes; Blue answers 1675 minutes in both languages). **`retire-executions-2591-20261107.sql`** (voie 2): soft-deletes the two 1.1.20 rows of 2591 so the French comparison of FASTAPI-TEXT2SQL-362 is re-run on the same version with the prompt fix `ec56c9d`; the file ends with the targeted campaign command (`EVAL_IDS=2591,<new>`). `check-result-shape.py` of 2026-11-07 on the two 1.1.20 exports: 81 asserted, 59 PASS and 22 FAIL per language, the five rankings of -350 and -351 pass, the 22 misses are 1.2.0 targets. |
| 2.18.25 | 2026-11-06 | **`retire-executions-360names-20261106.sql`** (voie 2): soft-deletes the 1.1.20 executions of the 114 evaluations that mention a company, a network or a collection, to re-run them on the same version with the second wave of FASTAPI-TEXT2SQL-360 (API `9485a1f`). Baseline exports archived locally under `001.001.020_baseline-360names_20261106`. No evaluator code change. |
| 2.18.24 | 2026-11-05 | Result of `new-evaluations-360-companies-networks.sql` (voie 1): evaluations **2653 to 2662** inserted. No evaluator code change. |
| 2.18.23 | 2026-11-05 | **`new-evaluations-360-companies-networks.sql`** (voie 1): ten company and network lookups with their French twins, written before the move of companies and networks from ChromaDB to the RapidFuzz lexicon (FASTAPI-TEXT2SQL-360, second wave): legal tail left out (Paramount, Columbia, Warner Bros, Universal, Hammer), exact homonyms with few credits (Paramount+, Columbia), same-name entities (Gaumont, HBO, Canal+), capitals (TOHO), a typo. Result of `update-evaluations-1119-charles-chaplin.sql`. No evaluator code change. |
| 2.18.22 | 2026-11-05 | **`update-evaluations-1119-charles-chaplin.sql`** (voie 1): evaluation 1119 "Charles Chaplin", typed 2025-12-30 but never run (no category, no assertion), gets category 30 and `ID_PERSON IN (13848)`, the live case of FASTAPI-TEXT2SQL-365 (exact alias of Charlie Chaplin against a fuzzy hit on Charles Champlin). No evaluator code change. |
| 2.18.21 | 2026-11-05 | Result of `new-evaluations-lexicon-robustness.sql` (voie 1): evaluations **2643 to 2652** inserted. No evaluator code change. |
| 2.18.20 | 2026-11-05 | **`new-evaluations-lexicon-robustness.sql`** (voie 1): ten title lookups with their French twins on the tricky wordings of the title lexicon (alias tier, year guard counter-case, several fuzzy mentions in a list, short titles and series among homonyms, Se7en / Seven), plus two written to fail until FASTAPI-TEXT2SQL-366 (a sequel number, an episode number). Every wording probed on Blue 1.1.20 first. Result of `check-lexicon-robustness-ids.sql`. No evaluator code change. |
| 2.18.19 | 2026-11-05 | `check-lexicon-robustness-ids.sql` (voie 1, read-only): ids, titles and title aliases behind the coming lexicon robustness evaluations (FASTAPI-TEXT2SQL-360, -363, -366). No evaluator code change. |
| 2.18.18 | 2026-11-05 | **`retire-executions-365-20261105.sql`** (voie 2): soft-deletes the 1.1.20 executions of the 60 evaluations whose person name was accepted on a fuzzy main-name match, every question FASTAPI-TEXT2SQL-365 can change, so they re-run on the same version; section 0 prints the popularities the guard compares. Result of `check-exact-alias-over-fuzzy-name.sql` (61 pairs: 30 no alias, 27 same person, 4 another person). No evaluator code change. |
| 2.18.17 | 2026-11-05 | `check-exact-alias-over-fuzzy-name.sql` corrected: the sought forms are normalized in Python before the query; the SQL regex on the CTE literals emptied some of them, which then matched the punctuation-only aliases whose `PERSON_NAME_NORM` is a single space (7 false DIFFERENT in the first result). No evaluator code change. |
| 2.18.16 | 2026-11-05 | Result of `new-evaluations-355-homonyms.sql` (voie 1): evaluations **2630 to 2642** inserted (2630-2641 categories 60 and 62, sample and showcase; 2642 the bare-title control, category 29). The committed result is a later re-run of the file, whose NOT EXISTS guard inserted nothing: each id appears once in the pre-flight and once in the check. No evaluator code change. |
| 2.18.16 | 2026-11-05 | `check-exact-alias-over-fuzzy-name-diag.sql` (read-only): why seven unrelated names matched the same three alias owners in the 2.18.15 check; that check's result. No evaluator code change. |
| 2.18.15 | 2026-11-05 | **`new-evaluations-355-homonyms.sql`** (voie 1, FASTAPI-TEXT2SQL-355): thirteen questions, EN and FR, written before the code. Twelve descriptions of a work whose title and year are shared by other rows (Taxi Driver 1976 both ways, Crash, Aladdin, Hercules, Arrival, Prometheus, Scream, the two Leo of 2023, the Arabic The Message, the series The Diplomat), each asserting `COUNT(*) == 1 AND ID_<TYPE> IN (<id>)`, since the defect returns the right work plus its namesakes; one control, the bare `Movie Taxi Driver (1976)`, which must keep both films. Baseline on Blue 1.1.20 without cache, 2026-11-05: 4/26 (the reverse Taxi Driver case passes on the original title, the control passes), the namesakes come back on every other call. No evaluator code change. |
| 2.18.15 | 2026-11-05 | **`check-exact-alias-over-fuzzy-name.sql`** (read-only): regression risk of letting an exact person alias win over a fuzzy main-name match, on the 61 fuzzy person hits of the 1.1.20 campaigns (EN and FR). No evaluator code change. |
| 2.18.14 | 2026-11-05 | **`retire-executions-293-20261105.sql`** (voie 2): soft-deletes the 14 baseline executions on 1.1.20 of the person alias evaluations (2478-2480, 2626-2629, EN and FR), so the evaluator re-runs them on the same version once TMDB-MOVIE-PREPROCESS-070 and the exact-match tie-break of FASTAPI-TEXT2SQL-293 are live (Philippe keeps 1.1.20). Baseline in both languages: 2479, 2480, 2626, 2628 green, all through the complex model; 2478, 2627, 2629 red. Exports archived on the PC under `evaluation_execution_archive/001.001.020_baseline-293_20261105/`. No evaluator code change. |
| 2.18.13 | 2026-11-05 | Results of the two person alias files: 2626 to 2629 inserted; `new-evaluations-person-alias.sql` found 2478 to 2480 already in the bank (its "NOT YET APPLIED" header is stale) and inserted nothing. No evaluator code change. |
| 2.18.12 | 2026-11-05 | **`new-evaluations-person-alias-wikidata.sql`** (voie 1, FASTAPI-TEXT2SQL-293 / TMDB-MOVIE-PREPROCESS-070): four category-30 questions, EN and FR, asking for a person by a name only Wikidata knows (Patricia Annette Olson, Maud Holt Tree, Charles Curtis Watkins III) and by an exact alias two persons share (Chu Kong, the most popular must win); ids from `harvest-person-alias-wikidata-20261105.txt`. `new-evaluations-person-alias.sql` (written 2026-08-26) applied the same day. No evaluator code change. |
| 2.18.11 | 2026-11-05 | **`harvest-person-alias-wikidata.sql`** (read-only, FASTAPI-TEXT2SQL-293 / TMDB-MOVIE-PREPROCESS-070): ids and exact alias strings for the person alias evaluations (names only Wikidata knows, exact-match tie-break on a shared alias). No evaluator code change. |
| 2.18.10 | 2026-11-05 | **Archive** (rule of 2026-10-12, Philippe's OK of 2026-11-05): `retire-executions-20261103.sql` and `retire-executions-001.001.020-all.sql` move to `archive/` with their results of 2026-11-03 and 2026-11-04, both retire operations being played and replaced by the full campaign on 1.1.20; their own run comments repointed. The result of `update-evaluations-20261105.sql` (7 rows, played 2026-11-05 by vps-agent) is committed beside it. No evaluator code change. |
| 2.18.9 | 2026-11-05 | **`update-evaluations-20261105.sql`** (voie 1, TEXT2SQL-EVAL-003, decisions of 2026-11-05 after the full campaign on 1.1.20): shape assertions `ranked-bars` on the five rankings that carry the ordered metric column since FASTAPI-TEXT2SQL-350/-351 (1125, 2214, 2513 with `unit(any)`; 2558, 2559 with `unit(*) == count`); the French question of 2513 repaired (it read "Liste les séries télévisées Анимация avec The Most saisons"); 2554 and 2556 require one row and a floor on the true value (`COUNT(*) == 1 AND CELL(0, 0) > 1000` minutes, `> 1000000000` dollars), so the entity rows with a window total or the collection row with a subquery total fail in score (FASTAPI-TEXT2SQL-364). No evaluator code change. |
| 2.18.8 | 2026-11-05 | **`check-result-shape.py`** keeps the latest execution row per question: the export folder also holds the files of retired rows and of replayed questions, which doubled the count on 1.1.20 (136 checks for 76 questions) and judged stale responses. |
| 2.18.7 | 2026-11-04 | **`check-retire-flex-result-entity.sql`** (read-only, voie 1): 1.1.20 rows by state and by the tier of their `result_entity` call, to check the targeted retire. No evaluator code change. |
| 2.18.6 | 2026-11-04 | **`retire-executions-001.001.020-flex-result-entity.sql`** (voie 2): soft-deletes the 1.1.20 rows whose `result_entity` call ran at the Flex tier (`llm_usage.result_entity.service_tier`), whose times are inflated by the Flex retries of that evening, so a second English pass replays them with coherent timings. Scores were sound. No evaluator code change. |
| 2.18.5 | 2026-11-04 | **No pause before each API call by default** (`TEXT2SQL_EVAL_API_CALL_DELAY_SECONDS` 2 to 0): the questions run one after the other, and the 429 retries already pace the run when a provider throttles. The value in `.env` still wins. With it, `check-campaign-speed-001.001.020.sql` found the slow 1.1.20 campaign was the Flex tier on `result_entity` (20.6 s per question against 1.4 s), now kept at the standard tier by the API (fastapi-text2sql `5c4c99f`). |
| 2.18.4 | 2026-11-04 | **`check-campaign-speed-001.001.020.sql`** (read-only, voie 1): mean time per pipeline stage for 1.1.19 and 1.1.20, flex counts, wall-clock gap between consecutive executions, and the twenty slowest 1.1.20 rows, to find why the 1.1.20 campaign runs slow. No evaluator code change. |
| 2.18.3 | 2026-11-03 | **`retire-executions-001.001.020-all.sql`** (voie 2): soft-deletes every live 1.1.20 execution, so the full campaign replays the bank on 1.1.20 with the title lexicon of FASTAPI-TEXT2SQL-360 switched on, compared with 1.1.19 (ChromaDB embeddings). Exports of the retired rows archived on the PC (`evaluation_execution_archive/001.001.020_run1_20261103`, `_run2_20261103`). No evaluator code change. |
| 2.18.2 | 2026-11-03 | **Default `API_VERSION` moves to 1.1.20 (Blue)** in `text2sql-eval.sh`, the version kept in production after the rerun of TEXT2SQL-EVAL-003 (query_result 56/60 EN, 53/60 FR; shape 37/60 and 36/60). **`retire-executions-20261103.sql`** (voie 2): soft-deletes the 40 first-run 1.1.20 executions of groups B and D (2570-2579, 2590-2599, EN and FR) so the evaluator re-runs them on the same version after the prompt fixes of FASTAPI-TEXT2SQL-356 and -362; their exports are archived on the PC. Bank JSON refreshed by the sync of 2026-11-03 (131 files, the nightly `assertion_refresh_last` stamps). No evaluator code change. |
| 2.18.1 | 2026-11-02 | `new-evaluations-360.sql`: six title lookups (EN and FR) for the lexical resolver of FASTAPI-TEXT2SQL-360, written before the change; inserted 2026-11-03 as 2620 to 2625 (result file committed). No evaluator code change. |
| 2.18.0 | 2026-11-01 | **`unit(any)` / `role(any)` in the result-shape grammar** (`result_shape_assertions.py`, §4.8): `==` passes when at least one column carries the value, `!=` when none does; the form for a grouped result whose metric sits next to other numeric columns, where `*` fails. **Bank corrections after the 1.1.19 baseline** (TEXT2SQL-EVAL-003): `update-evaluations-20261101.sql` names the column in the `query_result` assertion of 2582 and 2588 (`NUMBER_OF_EPISODES > 700`, `NUMBER_OF_SEASONS == 8`): the API answers both with the series row, so `CELL(0, 0)` read `ID_SERIE`; their shape assertion becomes `entity_rows` / `entity-page` (an attribute of one entity, not a count); 2614 asserts `unit(any) == minutes` instead of a model-chosen alias. 2584 keeps its true value of 6 James Bond actors as a failing evaluation (FASTAPI-TEXT2SQL-359). Bank JSON refreshed by the sync of 2026-11-01. |
| 2.17.4 | 2026-10-31 | `AGENTS.md`: Canary section. No code change. |
| 2.17.3 | 2026-10-31 | **Run log kept on the host**: `text2sql-eval.sh` starts the campaign container through `f_runlogged` instead of `docker run -d --rm`, so its whole output stays in `shared_data/logs/text2sql-eval/<date>.log` and `latest.log` (30 days), ending with its exit status; `docker logs -f text2sql-eval` still follows it. No evaluator code change. |
| 2.17.2 | 2026-10-31 | **Phase 1 evaluations of the result representations** (TEXT2SQL-EVAL-003): `new-evaluations-20261031.sql` adds sixty questions, ten per answer form (value per item, ranking, count, comparison, sequence, trend), English with a French twin, each with a scored `query_result` assertion and an out-of-score `result_shape` assertion that names the 1.2.0 target, all `IS_SAMPLE`, thirty-six `IS_SHOWCASE`, three with an `ASSERTION_REFRESH_SQL`. Two read-only checks document findings of the Green pass: `check-mcu-collection.sql` (the MCU collection holds every Marvel film, Howard the Duck first) and `check-award-nomination-data.sql` (the Best Picture nomination query returned no rows). Bank refreshed from the 2026-10-30 export. No evaluator code change. |
| 2.17.1 | 2026-10-31 | **README matched to the code**: header version synced with `VERSION`; `--complex-question-processing` (aliases `--complex-model-used`) documented with its real default (`true`) and payload field; cache-guard flags and the launcher's subset, Flex and cache-guard variables listed; phase 6 `LIMIT 10` noted; result-shape section renumbered §4.8 and its scoring sentence corrected (phase 20 aggregates the three scored columns); dead links (`T2S_EVALUATION-tables-with-data.sql`, `../maintenance/`) removed; source files table completed. No code change. |
| 2.17.0 | 2026-10-29 | **Result-shape check without re-running (FASTAPI-TEXT2SQL-349)**: `check-result-shape.py` now recomputes the hint offline, from the stored `sql_query` and result rows, with the same deterministic module the API uses (`fastapi-text2sql/result_shape.py`), so a pre-349 campaign is checked with no re-execution and no token cost. Flags `--no-recompute` and `--fastapi-dir`; an export lacking the rows stays NOT-EMITTED. Also corrected the budget/revenue/profit assertion (id 2550) to `entity_rows / card-grid`: the first Green run showed the model answers it with a window aggregate over entity rows, not a bare stat strip. §4.8. |
| 2.16.1 | 2026-10-25 | **Scheduled tasks switched off by a flag file**: the pre-flight of `text2sql-eval.sh` and of `load/run_load.py` reads `CRON_OFF`, which each task's `off.sh` now writes next to its launcher (on.sh deletes it), instead of the `mv` lines of the old renaming `off.sh`. A leftover `<name>-off.sh` still counts as off. |
| 2.16.0 | 2026-10-24 | **One-command launcher for the load bench** (LOAD-TESTING-004/-005): `load/run_load.py` mirrors the evaluator's pre-flight for the bench. From the PC it prints a recap (scenario, shape, targets, cache regime, question count, results path), probes the API `GET /` (version, `bktrees_ready`), reaches the VPS over SSH to check every scheduled task is off, that nothing competes and that swap/disk have room, refuses the forbidden windows (00:00, 06:00-07:30) and scenario B without `--allow-cold`, asks to confirm, then launches Locust locally. Section 14. The locustfile and the evaluator are unchanged. |
| 2.15.1 | 2026-10-22 | **Load bench, the session step by step** in section 14 (VPS preparation, cache warm-up, measured run, wrap-up), so the procedure needs no other document. |
| 2.15.0 | 2026-10-21 | **Load bench** (LOAD-TESTING-004): `load/locustfile.py`, Locust scenarios A to E (warm and cold search, detail routes, voice-agent, tmdb-front) with a one-second probe of `GET /`, load by steps (1, 2, 4 users) or endurance, and a per-step CSV with failures, 429s and percentiles. The cold scenario is refused without `LOAD_ALLOW_COLD=yes`. Section 14. The evaluator is unchanged. |
| 2.14.0 | 2026-10-21 | **Campaign cost at list prices** (FASTAPI-TEXT2SQL-337): phase 20 prints a cost block after the token table, per task, embeddings and total, with the cost per question and per 1,000. It sums `llm_cost` and `embedding_usage`, which the API computes on each response from its price table `llm_costs.py`; rows answered by an API without them are left out and counted. A model without a price is named, never priced at zero. No column added: the figures live in `JSON_RESULT` and the exports. |
| 2.13.2 | 2026-10-19 | **Location coverage** (EVALUATIONS-024): `harvest-location-coverage.sql` reads the facts, `update-evaluations-location-coverage.sql` repairs the location evaluations and adds the cases never tested (country through the hierarchy, homonym, French place name, fictional places, no upward containment). No evaluator code change. |
| 2.13.1 | 2026-10-19 | **Episode locations in the bank** (EVALUATIONS-025): `harvest-episode-locations.sql` reads the facts, `new-evaluations-episode-locations.sql` adds the questions. No evaluator code change. |
| 2.13.0 | 2026-10-19 | **Flex by default for OpenAI models:** without a flag, a run asks for OpenAI Flex when one of its models is GPT-5.x or GPT-6 (the models the API sends to Flex), and stays at the standard tier otherwise, so a Claude or Gemini run is not labelled Flex. `FLEX_PROCESSING=--no-flex-processing` forces the standard tier. The confirmation screen says whether the setting is automatic. **`VERSION` file** introduced: the version is now MAJOR.MINOR.PATCH, printed on the confirmation screen and on the evaluator's first line. The one-off SQL of TEXT2SQL-EVAL-002 moved to `archive/`. |
| 2.25.16 to 2.25.18 | 2026-12-15 | New `update-evaluations-359-20261215.sql`: evaluation 2584 asks for the list of the James Bond actors instead of their count, and asserts the six Eon actors are in it (FASTAPI-TEXT2SQL-359, decision of 2026-12-15). |
| 2.26.0 | 2026-12-17 | **The API instance is named, not derived from the version parity (TEXT2SQL-EVAL-011).** New `api_target.py`: `--instance <name>` (ports from `TEXT2SQL_API_INSTANCES`, default blue 8186, green 8187, violet 8188, brown 8189) or `--api-url`; phase 11 first reads `GET /` of the target and stops before the first question on an `api_version` or `instance` mismatch; `JSON_RESULT.eval_target` and `api_input.instance` record the instance that answered (no migration). Without either flag the parity rule still applies, with a warning. `text2sql-eval.sh` gets `API_INSTANCE` and `API_BASE_URL` and shows the instance in its pre-flight; `latency-text2sql-models.py --instance`, `LOAD_INSTANCE` for the load bench, `test-name-ambiguity.py --instance` (`--color` kept as an alias), and `check-result-shape.py` also looks for the `-violet` and `-brown` clones. |
| 2.26.2 to 2.26.4 | 2026-12-19 | New `check-llm-tasks-017-shining-narnia.sql` and `new-evaluations-llm-tasks-017-20261219.sql` (route 1): the screenplay settings of The Shining (Overlook Hotel) and the Narnia films, given a Wikidata item by the judge, are T2S places since 2026-12-18; evaluations ask where these stories take place and which films are set there (LLM-TASKS-017). All four pass on API 1.1.21 (brown, cache off, EN and FR): they are guards against a facts reload that would drop the judged items. Loaded as evaluations 3122 to 3125. |
| 2.26.13 | 2026-12-22 | **One-off files archived.** Every `retire-executions-*.sql` and its result moved to `archive/`, with the one-off checks, harvests, bank batches and reports whose tickets are closed or whose operation is finished (lots 2971 to 3011, explainers 5 and 6, phases 2 and 3, the -446, -447, -355, -386, -359 and declined-question batches), and the older result of `explainer-5-wall-per-question.sql`. The root keeps the living queries, the files the code reads and those of open tickets. Earlier rows of this table keep the old paths. No evaluator code change. |
| 2.26.62 | 2027-01-01 | `retire-executions-463-ceremonies-20270101.sql`: the 104 award answers of 2026-12-31 are asked again on violet, with the ceremony filter (FASTAPI-TEXT2SQL-463). `doc/sql/check-463-live-executions.sql` counts them. No code change. |
| 2.26.61 | 2027-01-01 | `doc/sql/check-463-ceremonies.sql`: the ceremonies named by the award link tables, their names and their families (FASTAPI-TEXT2SQL-463). |
| 2.26.60 | 2026-12-31 | `update-evaluation-39-oscar-films.sql`: question 39 no longer expects 41 films outside the first 100 rows. `doc/sql/check-037-ceremony-years.sql`. No code change. |
| 2.26.59 | 2026-12-31 | `doc/sql/check-037-ceremonies-and-39.sql`: facts for question 39 and two API tickets on awards (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.58 | 2026-12-31 | `doc/sql/check-037-award-families.sql` and the scores of the award questions asked again after the corrected merge (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.57 | 2026-12-31 | `retire-executions-037-awards-rerun-20261231.sql`: the 104 award answers of 16:39 to 16:53 retired, to ask them again after the corrected merge (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.56 | 2026-12-31 | `update-evaluations-037-awards.sql`: expectations of award questions 75, 883, 2311 and 2486 corrected (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.55 | 2026-12-31 | `doc/sql/check-037-four-expectations.sql`: facts to correct the expectations of 75, 883, 2311 and 2486 (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.54 | 2026-12-31 | `doc/sql/check-037-double-wins.sql`: person wins added from Wikipedia while the same award is already held for another work (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.53 | 2026-12-31 | `doc/sql/check-037-known-prizes-2.sql`: matched results that name a variant of a prize the matched award does not name (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.52 | 2026-12-31 | `doc/sql/check-037-known-prizes.sql`: the winners added from Wikipedia for prizes whose full list is known (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.51 | 2026-12-31 | `doc/sql/check-037-award-failures.sql`: scores of the 58 award questions before and after the Wikipedia award rows, and the failures in full (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.50 | 2026-12-31 | `retire-executions-037-awards-20261231.sql` retires the production-arm answers of the award questions given before the Wikipedia award rows (6 rows); `award-evaluations-ids.txt` lists the 58 questions for `EVAL_IDS_FILE` (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.49 | 2026-12-31 | `doc/sql/check-037-award-evaluations.sql`: the live executions of the 58 award questions, by arm and language (WIKIPEDIA-CRAWLER-037). No code change. |
| 2.26.48 | 2026-12-31 | `retire-executions-2538-true-story.sql` (route 2, not run yet): retires the 9 live 1.1.21 runs of 2538, all from before the prompt fix (TMDB-MOVIE-PREPROCESS-087). |
| 2.26.47 | 2026-12-31 | `check-2538-live-executions.sql` (read-only) and its result: the live 1.1.21 runs of evaluation 2538, before they are retired (TMDB-MOVIE-PREPROCESS-087). |
| 2.26.46 | 2026-12-27 | Result `fix-french-question-2297-20261227-20261227.txt`: row 2297 corrected. |
| 2.26.45 | 2026-12-27 | New `fix-french-question-2297-20261227.sql` (route 1): the French text of 2297 names the list Danny Peary's Cult Movies again; it asked for the films Danny Peary worked on. |
| 2.26.44 | 2026-12-26 | Result `new-evaluations-podcast-t2s-20261226-20261226.txt`: evaluations 3146 to 3148 created, French answers in the exact cache, the three questions answered without a key on the public demo. |
| 2.26.43 | 2026-12-26 | New `new-evaluations-podcast-t2s-20261226.sql` (route 1): the three questions of the French podcast episode as samples in category 4, so a viewer replays them on the demo without a key; the third (Belmondo "with" Godard) fails on purpose on API 1.1.21. No evaluator code change. |
| 2.26.42 | 2026-12-26 | New `check-podcast-t2s-questions.sql` (route 1, SELECT only): ground truth of the three questions of the French two-voice podcast episode, and today's size and score of the bench. No evaluator code change. |
| 2.26.41 | 2026-12-26 | Result `update-evaluations-feedback-pv7-019-20261226-20261226.txt`: 1 row, 3135 now asserts `representation == card-grid`. |
| 2.26.40 | 2026-12-26 | `update-evaluations-feedback-pv7-019-20261226.sql`: shape assertion `representation == card-grid` on 3135, from user feedback pv7 #19 (the French question is drawn as bars, FASTAPI-TEXT2SQL-458). |
| 2.26.39 | 2026-12-26 | Result `fix-french-question-2326-20261226-20261226.txt`: row 2326 corrected, 121 of 121. |
| 2.26.38 | 2026-12-26 | Result `fix-french-questions-20261226-20261226.txt`: 120 of 121 rows corrected; `fix-french-question-2326-20261226.sql` for the last one, whose apostrophe was stored as an HTML entity. |
| 2.26.37 | 2026-12-26 | `fix-french-questions-20261226.sql`: French side of the bank proofread, 121 questions damaged by the automatic translation corrected (`QUESTION_FR` only, guarded on the former text). |
| 2.26.36 | 2026-12-25 | Result `update-evaluations-456-sample-2323-20261225-20261225.txt`: 5 samples set, 2323 updated. |
| 2.26.35 | 2026-12-25 | `update-evaluations-456-sample-2323-20261225.sql` (FASTAPI-TEXT2SQL-456): 3126, 3128, 3129, 3131 and 3133 become samples, and 2323 "List all professions" now asserts a list of occupations (it passed with technical formats). |
| 2.26.34 | 2026-12-24 | Result `update-evaluations-2538-true-story-20261224-20261224.txt`: 2538 updated, 1 row. |
| 2.26.33 | 2026-12-24 | `update-evaluations-2538-true-story-20261224.sql`: the guard accepts an empty string, which is what the admin form stores. |
| 2.26.32 | 2026-12-24 | First run of `update-evaluations-2538-true-story-20261224.sql`: 0 rows, the guard expected NULL. |
| 2.26.31 | 2026-12-24 | `update-evaluations-2538-true-story-20261224.sql` (TMDB-MOVIE-PREPROCESS-087): 2538 "Movies based on a true story" now asserts the topic "based on true story" in the extraction, and Schindler's List and GoodFellas in the result. A Bench v1 question, so its fingerprint changes. |
| 2.26.30 | 2026-12-24 | Result `update-evaluations-457-sample-20261224-20261224.txt`: 3141 and 3142 are samples. |
| 2.26.29 | 2026-12-24 | `update-evaluations-457-sample-20261224.sql` (FASTAPI-TEXT2SQL-457): IS_SAMPLE = 1 on 3141 "Movies like Inception" and 3142 "Movies similar to The Matrix", now answered from the like table. |
| 2.26.28 | 2026-12-23 | Result `new-evaluations-457-movie-like-20261223-20261223.txt`: 3119 strengthened, questions 3141 to 3145 inserted. |
| 2.26.27 | 2026-12-23 | `new-evaluations-457-movie-like-20261223.sql`: the 3119 rationale goes to `LONG_DESC` (the table has no `COMMENT` column; the first run stopped on it and wrote nothing). |
| 2.26.26 | 2026-12-23 | `new-evaluations-457-movie-like-20261223.sql` (FASTAPI-TEXT2SQL-457): 3119 "good movies like Inception" strengthened (like table read, The Matrix and Memento in, films under IMDb 7 out), 5 new questions in category 50 (like, saga left out, saga asked, fallback on a film under 10,000 votes, "I just watched" guard). Result `check-457-movie-like-ground-truth-20261223.txt`. |
| 2.26.25 | 2026-12-23 | `check-457-movie-like-ground-truth.sql` (FASTAPI-TEXT2SQL-457): read-only ground truth for the "movies like X" evaluations, heads of `T_WC_T2S_MOVIE_LIKE`, same-saga rows, floor at IMDb 7, fallback candidates. |
| 2.26.24 | 2026-12-23 | `new-evaluations-456-occupations-20261223.sql` ready to insert (FASTAPI-TEXT2SQL-456): category People - Occupations under 78 and 15 questions, 11 that fail until the API reads the occupations and 4 guards, all with IS_SAMPLE = 0 until then. Result `check-456-painters-wrestlers-20261223.txt`. |
| 2.26.23 | 2026-12-23 | New `check-456-painters-wrestlers.sql` (read-only, FASTAPI-TEXT2SQL-456): the directors who are painters, and the films with a professional wrestler by billing order. In the draft `new-evaluations-456-occupations-20261223.sql`, painters replace photographers, since a still-photography credit is a fair answer to the latter. Still a draft, not inserted. |
| 2.26.22 | 2026-12-23 | Result `check-456-occupations-ground-truth-20261223.txt`, and the draft `new-evaluations-456-occupations-20261223.sql` corrected from it (FASTAPI-TEXT2SQL-456): Kubrick and Varda become anchors of the photographers question, the wrestler question must limit the billing order and no longer excludes The Wrestler, evaluation 2288 stays as it is because none of its four persons has a circus occupation in Wikidata. Still a draft, not inserted. |
| 2.26.21 | 2026-12-23 | `check-456-occupations-ground-truth.sql`: read-only ground truth for the evaluations on the occupations of persons (FASTAPI-TEXT2SQL-456), with the ranks of the anchor persons, the counts that set the floors and the full list of occupation names. `new-evaluations-456-occupations-20261223.sql`: draft of 15 questions in English and French, 11 that need the occupations and 4 guards that must not read them. The draft is not to be run before its floors are measured. |
| 2.26.20 | 2026-12-22 | `retire-executions-2971-3011-fr-gpt-6-1-sol-20261222.sql`: the French counterpart of 2.26.19, soft-deletes the 41 stale French executions of categories 73 to 75 in the gpt-6-sol reference arm of 1.1.21 (3 of 41 passed on 2026-12-08) so they can be asked again before the French Sonnet 5.6 comparison. No code change. |
| 2.26.19 | 2026-12-22 | `retire-executions-2971-3011-en-gpt-6-1-sol-20261222.sql`: soft-deletes the 41 English executions of categories 73 to 75 in the gpt-6-sol reference arm of 1.1.21 (escalation on gpt-6.1-sol), run on 2026-12-08 before their data was in place (3 of 41 passed, Gemini and Sonnet 5.6 pass them later), so they can be asked again with the same models. No code change. |
| 2.26.18 | 2026-12-22 | Docstring and 2.26.17 row corrected from the run log: the Sonnet 5.6 run was stopped by the 50-call window at 1,270.5 tokens (ceiling 1,200) after evaluation 2527, not left at 960 as a replay of the API logs suggested. No code change. |
| 2.26.17 | 2026-12-22 | **Reasoning guard: the 50-call window only watches the first 100 calls (PROVIDER-INDEP-004).** The bank's hard questions come in blocks (movies and series together, aggregates per decade), so a 50-call median late in a run measures the block, not the model: Gemini's worst window reached 4.2 times its run median, and the healthy Sonnet 5.6 run (median 607 tokens over 897 calls) was stopped at 1,270 on ids 2500 to 2527. A misconfigured thinking level shows from the start, so the window still stops the Gemini medium runs at call 53; past call 100 the run median (900 tokens / 8 s on claude-*, 600 / 5 elsewhere) takes over. Resume a run already proven healthy with `REASONING_GUARD_MAX_TOKENS=0 REASONING_GUARD_MAX_SECONDS=0`: a resumed run starts its medians on the bank's tail, 1.7 times harder than its head on Gemini. |
| 2.26.16 | 2026-12-22 | **Prompt-cache guard: result_entity on Claude no longer counted (PROMPT-CACHING-010).** The API puts a Claude cache breakpoint only on prompts that carry the CACHE_BOUNDARY marker; the classifier's (about 2,300 tokens on Haiku 5.5) has none, so it is never cached and a miss costs the plain input price ($0.0003 a call). Counted, it stopped the first Claude 5.6 campaign at evaluation 24. Replayed on the Sonnet 5.6 smoke run: entity_extraction, text2sql and complex_question stay guarded and pass. |
| 2.26.15 | 2026-12-22 | `check-018-progress.sql` filters on the stored form of the version, `001.001.021`, not `1.1.21` (its first run returned no execution row). |
| 2.26.14 | 2026-12-22 | `doc/sql/check-018-progress.sql`: progress of the Claude 5.6 campaign (TEXT2SQL-EVAL-018), rows and pass rate per language and kind, and the evaluator's server variables. No evaluator code change. |
| 2.26.12 | 2026-12-22 | **Reasoning guard per provider (PROVIDER-INDEP-004).** The 2.26.11 ceilings (800 tokens or 7 s over 30 calls) would have stopped the healthy Opus 5.5 run of 1.1.19, whose median over 30 calls reached 1,034 tokens and 8.5 s: Claude's tokenizer counts about twice as many tokens. Now 50 calls, and two medians: over the last 50 calls (claude-* 1,200 tokens / 10 s, other models 800 / 7) and over the whole run from 100 calls (900 / 8 and 600 / 5). Replayed on the exports: every gpt-6-sol and Opus 5.5 run passes, both Gemini medium runs stop at question 53, and Opus 5.5 with its tokens multiplied by 1.5 stops at question 160. `REASONING_GUARD_MAX_TOKENS` / `_SECONDS` now default to `auto`; a number replaces the window ceiling of every provider (run ceiling 3/4 of it), 0 disables. |
| 2.26.11 | 2026-12-22 | **Reasoning guard (PROVIDER-INDEP-004).** New `ReasoningBudgetGuard`: stops a campaign when, over the last 30 text2sql calls (after 3 warm-up calls), the median of completion tokens per call exceeds 800 or the median `text2sql_processing_time` exceeds 7 s, i.e. a thinking level set too high. Calibrated on 1.1.21: gpt-6-sol at low sits at 310 tokens and 3.2 s (p99 737 tokens) and never trips it over 1,303 questions per language; gemini-3.8-flash at its `medium` default (1,349 tokens, 9.8 s) would have been stopped at question 33 in EN and FR instead of costing $52. Cache hits and direct lookups (no text2sql call) are skipped; the time ceiling is off under OpenAI Flex. Options `--reasoning-guard-max-tokens`, `--reasoning-guard-max-seconds`, `--reasoning-guard-window`; with `text2sql-eval.sh`, `REASONING_GUARD_MAX_TOKENS` and `REASONING_GUARD_MAX_SECONDS` (0 disables). |
| 2.26.10 | 2026-12-22 | The evaluator and the load bench name themselves to the API (header `X-T2S-Client`), which records it on the cache rows it stores (FASTAPI-TEXT2SQL-454). |
| 2.26.9 | 2026-12-22 | README §9: link to `claude/ANALYSIS_v1_1_16.md` removed (the campaign analyses no longer live in `claude/`). No code change. |
| 2.26.7 | 2026-12-21 | **Prompt-cache guard: Gemini 4 models are not guarded.** `PromptCacheGuard.UNGUARDED_MODEL_PREFIXES = ("gemini-4",)`. Google offers no explicit cache for Gemini 4, so the API creates none and these models rely on the implicit cache alone, which is not guaranteed. `complex_question` on gemini-4-neon (about 4,380 tokens) read 0 % from cache and stopped the all-Gemini EN campaign at evaluation 2484, though a Gemini miss is billed at the plain input price. The gemini-3.x tasks on the explicit cache (entity extraction, text-to-SQL) and every OpenAI task are guarded as before. |
| 2.26.6 | 2026-12-20 | **Prompt-cache guard: the floor depends on the provider.** `PromptCacheGuard.min_prompt_per_call()`: 4,096 tokens per call for `gemini-*` models (Gemini's implicit-cache minimum on the 3.x and 4 models), 1,024 otherwise. With the single 1,024 floor, `result_entity` on gemini-3.5-flash-lite (about 1,570 tokens, under Google's floor, so never cached) stopped the first all-Gemini campaign at evaluation 31. A Gemini miss is billed at the plain input price, with no write premium. OpenAI tasks and the large Gemini prompts (entity extraction, text-to-SQL) are guarded as before. |
| 2.26.5 | 2026-12-20 | New `retire-executions-all-gemini-smoke-provider-indep-004.sql` (route 2): soft-deletes the 16 live executions of the all-Gemini configuration on 1.1.21 (gemini-3.8-flash, gemini-4-neon, gemini-3.5-flash-lite, gemini-embedding-2; 13 en, 3 fr), the smoke test of 2026-12-15, which ran before the per-model embedding thresholds and the t2scharacters strategy shipped without a version bump. Without it the full Gemini campaign would skip those questions and keep their old results. No evaluator code change. |
| 2.12 | 2026-10-18 | **OpenAI Flex processing** (TEXT2SQL-EVAL-002): `--flex-processing` / `FLEX_PROCESSING=--flex-processing` runs a campaign at Batch API rates, half the OpenAI price, through the API's new `flex_processing` field. Shown on the wrapper's confirmation screen (with two pre-flight checks: the API declares the field, the columns exist) and on the end screen (calls served in Flex, standard-tier fallbacks, retries); stored in `FLEX_PROCESSING` and `FLEX_FALLBACK_COUNT`; exported in `api_input`. Not part of the namespace. The API call timeout became a setting, and in Flex mode a timed-out question is resent instead of skipped. |
| 2.11 | 2026-10-14 | **Cinéphile Bench v1 frozen:** 902 questions × 2 languages, manifest `cinephile-bench-v1-20261014.txt` (IDs, categories, content fingerprints) from `cinephile-bench-v1.sql`. A Cinéphile score now names its version. |
| 2.10 | 2026-10-14 | **The benchmark gets a name: the Cinéphile Bench.** The bank run in English and French measures the API's cinema and TV knowledge; its headline figure, the Cinéphile score, pools the scored executions of both languages, always shown with the EN and FR pass rates. Definition at the top of this README. |
| 2.9 | 2026-10-12 | **The evaluator is its own repository.** It left `fastapi-text2sql/eval/` for [github.com/vaugouin/text2sql-eval](https://github.com/vaugouin/text2sql-eval), with its git history, since it is an API client like `voice-agent` or `tmdb-front`. The VPS folder `~/docker/text2sql-eval` becomes a git clone instead of a hand copy, and the pre-flight of `text2sql-eval.sh` now checks that clone against `origin/main`. The scripts that import the API's own modules (benches, `verif-*`, `check-*`, `eval-309`, ChromaDB checks, ex-§14) stayed in the API repo, under [`fastapi-text2sql/checks/`](https://github.com/vaugouin/fastapi-text2sql/tree/main/checks). |
| 2.8 | 2026-09-09 | **The assertion DSL is not SQL, and §4.3 now says so where it will be read.** Two assertions written for FASTAPI-TEXT2SQL-238 used `AWARD_NAME NOT LIKE '%Academy Awards'`. `LIKE` is not in the language: the expression matches neither the `IN` branch nor the comparison pattern, falls through to `_evaluate_comparison_assertion` and returns *Invalid comparison syntax*, so both would have scored 0 with the fixed prompt exactly as with the broken one, in red, indistinguishable from a real failure. Caught before they reached the bank; replaced with the counter-example form `NOT IN ('exact value')` of §4.5 and verified against the evaluator on hand-built DataFrames. §4.3 gains the list of SQL-isms that do not exist (`LIKE`, `BETWEEN`, `IS NULL`, bare `NOT`, `%`) plus `<>`, which is the dangerous one because the comparison pattern reads its `<` and takes `> 'x'` as the expected value, mis-evaluating in silence rather than reporting. A sweep of all 866 result assertions, through the evaluator and by text search, found zero occurrences of any of the six. |
| 2.7 | 2026-08-27 | **Documented the blind spot of living assertions** (4.6): a refresh SQL must mirror the evaluated query's `ORDER BY`, so a defect in that shared expression is recomputed rather than caught, and the rewritten assertion certifies it in green. Case in point: eval 44 absorbed the `ID_CRITERION_SPINE` sentinel-to-`NULL` change of `TMDB-MOVIE-PREPROCESS-043` hours after it landed. Adds the practical rules, keep a permanent anchor per subject, treat a semantics change as invalidating every refresh SQL on the columns it moves, and the sweep query to find them. |
| 2.6 | 2026-08-22 | **Exports are now complete by construction.** Phases 30 and 31 `SELECT *` and pass the row through the new `add_extra_columns()` helper: curated fields keep their key and placement, every other column lands at the top level under its lower-cased name, and a column added to the table later needs no code change. `json_default()` gained `bytes` handling, since selecting every column widens the type surface. The trigger: `ASSERTION_REFRESH_SQL` and `ASSERTION_REFRESH_LAST` had been live in `T_WC_T2S_EVALUATION` for weeks, driving the living-assertion refresh in `tmdb-movie-preprocess` process 70, while the hand-listed export never mentioned them, so `data/evaluation/` read as if the feature did not exist. Both columns now have curated keys. Section 4 was renamed **Assertion Types & Authoring** and gained §4.5 (the three assertion levels: floor, anchor, counter-example), §4.6 (living assertions and their guardrails), and §4.7 (authoring checklist: category, bilingual question, rationale, the answerable/discriminating go-no-go, known traps, batch template). Written after campaign 1.1.18, where 21 of 22 new evaluations scored 1.0 on entity extraction while four returned zero rows. |
| 2.5 | 2026-05-06 | Added the **unified-schema column bridge** to `evaluate_dataframe_assertions()` in [text2sql_eval_functions.py](text2sql_eval_functions.py): when a result DataFrame carries both `ID_CONTENT` and `CONTENT_TYPE` (the unified movie/serie/person shape prescribed in [data/text_to_sql.md](https://github.com/vaugouin/fastapi-text2sql/blob/main/data/text_to_sql.md)), virtual `ID_MOVIE` / `ID_SERIE` / `ID_PERSON` columns are synthesized so legacy `ID_MOVIE IN (...)` / `ID_SERIE IN (...)` / `ID_PERSON IN (...)` assertions resolve without any question-bank migration. Existing columns are never overwritten; non-matching rows become NaN. Fixed the systemic regression where ~621 evaluation rows scored 0 with `Column 'ID_MOVIE' does not exist in DataFrame`. Added [test-unified-schema-bridge.py](test-unified-schema-bridge.py) (12 cases: movies-only, mixed movies+series, ID_PERSON, mixed-case `Movie`, no-op when column already exists, no-op when `CONTENT_TYPE` is absent, `NOT IN` semantics). Documented the bridge in [§4.3 Unified-schema column bridge](#unified-schema-column-bridge) and the matching troubleshooting entry in §12. |
| 2.4 | 2026-04-27 | Documented the [lib/](lib/) PHP web UI — `global-light.inc.php` (shared bootstrap), `t2sevalexecgraph.inc.php` (multi-layer comparison graph with selectable Y axis and per-layer color), `t2sevalexecdetails.inc.php` (per-`(layer, category)` drill-down with pagination and sort), and `t2sevalexecjson.inc.php` (`JSON_RESULT` viewer with `?format=json` switch). Added [§11 Interactive Web UI (PHP)](#11-interactive-web-ui-php) and a `lib/` row in the source files table; renumbered Troubleshooting (§12) and Version History (§13). Also rewrote [how-many-samples-evals-by-category.ipynb](how-many-samples-evals-by-category.ipynb) to read the Phase 30/31 JSON exports (replacing the legacy CSV source) and updated its source-files entry plus a downstream-consumer note in §10. |
| 2.3 | 2026-04-25 | Phase 32 now writes execution JSON files into a per-run subfolder `<api_version>_<lang>_<eemodel>_<t2smodel>_<complexmodel>/` under `/shared/evaluation_execution/`, so successive runs across versions, languages, and model triples stay isolated instead of piling up in a single folder. |
| 2.2 | 2026-04-25 | Added Phases 30/31/32 — JSON exports of `T_WC_T2S_EVALUATION_CATEGORY`, `T_WC_T2S_EVALUATION`, and `T_WC_T2S_EVALUATION_EXECUTION` to `/shared/<subfolder>/` (one file per row, skip-if-exists, ASCII-folded slug filenames, eval ID embedded in execution filenames to avoid same-day collisions). The exports power downstream LLM analysis of the question bank, taxonomy, and execution results without requiring DB access. |
| 2.1 | 2026-04-21 | Added `ui_language` parameter to API calls (one call per question×language pair); response now includes `answer`, `answer_anonymized`, `ui_language` in `JSON_RESULT`; removed EN/FR question-text deduplication since the `answer` field is language-specific |
| 2.0 | 2026-04-21 | Documented multi-phase pipeline, CLI, `ASSERTIONS_SQL_QUERY` regex scoring, `ASSERTIONS_TOTAL_SCORE` aggregation, EN/FR dedupe, language filter, complex-question processing flag, timing rollup |
| 1.2 | 2026-02-20 | Added `CELL(row, col)` and `COUNT(column)` unique-value assertions |
| 1.1 | 2026-02-10 | Added two-layer entity extraction DSL (`ee_eval_two_layer`) |
| 1.0 | 2025-02-07 | Initial DataFrame assertion evaluator |

---

**Last Updated:** 2026-10-31
**Maintainer:** See repository owner
**Primary entry point:** [text2sql-eval.py](text2sql-eval.py)

---

## 14. Load bench (Locust)

`load/locustfile.py` measures how many simultaneous users the stack holds before a public demo (LOAD-TESTING-004 in the T2S backlog, `topics/load-testing.md`). It is separate from the evaluator: it reads the question bank in `data/evaluation/` and this folder's `.env` (`TEXT2SQL_API_URL`, `TEXT2SQL_API_INSTANCES`, `TEXT2SQL_API_KEY`), nothing else. The target is `LOAD_API_BASE` (full URL) when set, else `LOAD_INSTANCE` (blue, green, violet, brown; default green). Run it **from the PC**, never from the VPS, whose CPU it would then measure.

### The launcher, `load/run_load.py` (recommended)

The launcher does for the bench what `text2sql-eval.sh` does for a campaign: in one command it prints a recap of what the run will do, probes the target API, checks the VPS state over SSH, refuses the unsafe cases, confirms, then starts Locust locally.

```powershell
cd C:\Users\vaugo\Code\text2sql-eval
uv run --no-project --with paramiko python load/run_load.py A            # scenario A, steps 1,2,4
uv run --no-project --with paramiko python load/run_load.py A --warmup   # A at 1 user for 10 min (warm the cache)
uv run --no-project --with paramiko python load/run_load.py E --shape endurance
uv run --no-project --with paramiko python load/run_load.py B --allow-cold   # paid, announce the budget first
```

It reads the API target and key from this folder's `.env`, and the VPS SSH settings (`VPS_HOST`, `VPS_USER`, `VPS_KEY_FILE`, `VPS_PORT`) from `voice-agent/doc/logs-download/.env` by default (override with `--vps-env <path>`). The SSH key is encrypted, so the launcher may prompt for the passphrase: **run it in your own terminal**, as with the sync script. It reaches the VPS with the full SSH key, not the restricted `vps-agent` gate (which only runs `.sql`), because it must read the `CRON_OFF` flags and run `docker ps`.

What the recap and checks cover: scenario and user classes, API version and `bktrees_ready`, load shape, cache regime, how many bank questions the run samples, the results path; then every scheduled task's armed/off state, any competing container still running, swap/mem/disk, and the forbidden windows (00:00 and 06:00-07:30, aborted unless `--force`). Scenario B is refused without `--allow-cold`, and the launch is refused without an API key. Useful flags: `--lang en|fr|both`, `--steps`, `--step-seconds`, `--users`, `--endurance-minutes`, `--question-limit`, `--csv <prefix>`, `--with-chat` (scenario D), `--no-vps` (skip the SSH check), `--yes` (skip the prompt). The launcher does not touch the VPS state: you still run `off-all.sh`, the watcher and `on-all.sh` yourself, as it reminds you.

The launcher still expects the VPS prepared by hand around it. **Before a run**, on the VPS: `bash ~/docker/off-all.sh` (and `docker stop` what still runs), no run at 00:00 or between 06:00 and 07:30, then start `~/docker/tools/watch-load.sh` (LOAD-TESTING-005) in its own terminal. **After the last run**: Ctrl-C the watcher, `bash ~/docker/on-all.sh`, and bring `~/load-watch/<date>/` back into `load/results/`.

**A session, step by step** (scenario A shown; the other scenarios change only the class names and the file prefix):

1. On the VPS, wait until no long job runs (a Wikidata load, a monthly Wikipedia ingest), outside 00:00 and 06:00-07:30.
2. On the VPS: `cd ~/docker/tools && git pull --ff-only`, then `bash ~/docker/off-all.sh`, then `docker ps` and `docker stop` any crawler container still running.
3. On the VPS, in a second terminal: `~/docker/tools/watch-load.sh` (leave it running).
4. On the PC, warm the cache once, 1 user for 10 minutes (pays the 30 showcase questions once, roughly 0.25 to 1.50 USD):

   ```powershell
   cd C:\Users\vaugo\Code\text2sql-eval
   $env:LOAD_STEPS="1"; $env:LOAD_STEP_SECONDS="600"
   uv run --no-project --with locust locust -f load/locustfile.py --headless --only-summary ProbeUser ApiWarmUser --csv load/results/<YYYYMMDD>-A-warmup
   Remove-Item Env:LOAD_STEPS, Env:LOAD_STEP_SECONDS
   ```

5. On the PC, the measured run (steps of 1, 2 and 4 users, 15 minutes):

   ```powershell
   uv run --no-project --with locust locust -f load/locustfile.py --headless --only-summary ProbeUser ApiWarmUser --csv load/results/<YYYYMMDD>-A --html load/results/<YYYYMMDD>-A.html
   ```

6. Other scenarios in the same session, if wanted: C (`ApiDetailUser`), D (`VoiceToolUser`), E (`TmdbSearchUser TmdbPageUser`), then the endurance run (`$env:LOAD_SHAPE="endurance"`). B only after announcing its budget.
7. On the VPS: Ctrl-C the watcher, then `bash ~/docker/on-all.sh` (it re-enables only what `off-all.sh` switched off).
8. Copy `~/load-watch/<date>/` from the VPS into `load/results/`, next to the run's files, and hand both to the session that reads them; the results then go, one line per step, into the T2S backlog topic `topics/load-testing.md` (LOAD-TESTING-004, -005, -008).

**One run, one scenario**, named by its user classes; always add `ProbeUser`, which asks the API's `GET /` every second (if it slows down, the event loop is blocked, LOAD-TESTING-006):

| Scenario | Classes | Measures |
|---|---|---|
| A | `ApiWarmUser` | `/search/text2sql` on showcase questions, cache on: a prepared demo. Run it once at 1 user first, so the cache is warm |
| B | `ApiColdUser` | the same route, cache off both ways: a question from the floor, and the OpenAI ceiling. **Paid**: refused unless `LOAD_ALLOW_COLD=yes`, announce the budget first |
| C | `ApiDetailUser` | `GET /movies`, `/persons`, `/series/{id}`, the synchronous routes |
| D | `VoiceToolUser` (`VoiceChatUser` adds an OpenAI turn) | voice-agent, the fronts' real path |
| E | `TmdbSearchUser` + `TmdbPageUser` | tmdb-front: PHP-FPM, curl to the API, and whether pages without a search keep answering |

```powershell
cd C:\Users\vaugo\Code\text2sql-eval
uv run --no-project --with locust locust -f load/locustfile.py --headless --only-summary ProbeUser ApiWarmUser --csv load/results/20261022-A --html load/results/20261022-A.html
```

**Shape** (`LOAD_SHAPE`): `steps` (default) holds `LOAD_STEPS` users (`1,2,4`) for `LOAD_STEP_SECONDS` (300) each; `endurance` holds `LOAD_USERS` (2) for `LOAD_ENDURANCE_MINUTES` (45). Other knobs: `LOAD_LANG` (`en`, `fr`, `both`), `LOAD_THINK_SECONDS` (`5,15`, the reading time between two questions of one user), `LOAD_QUESTION_LIMIT` (30), `LOAD_SEED`, `LOAD_INSTANCE`, `LOAD_API_BASE`, `LOAD_SITE_BASE`, `LOAD_API_KEY` (a key of its own, added to `API_KEYS`, keeps the bench apart in the API logs), `LOAD_MOVIE_IDS`, `LOAD_PERSON_IDS`, `LOAD_SERIE_IDS`.

**Results**: Locust's own CSV and HTML aggregate the whole run. `<prefix>_steps.csv` splits it: one line per step and request name, with count, failures, HTTP 429s, p50, p90, p99 and max in seconds. A 200 whose body carries `error` counts as a failure, and so does a tmdb-front page showing its search error line. Keep the results, dated, in `load/results/`, and report one line per step in the topic.
