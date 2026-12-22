import argparse
import time
import statistics
import requests
import pymysql.cursors
import json
import openai
import citizenphil as cp
from datetime import datetime, timedelta, date
from decimal import Decimal
import shutil
import os
import unicodedata
from urllib.parse import urlparse
from dotenv import load_dotenv
import pandas as pd
import pytest
import re
import html
import sys

import entity_extraction_eval_functions as ee_eval
import api_target
import text2sql_eval_functions as t2s_eval

# Load environment variables from .env file
load_dotenv()

openai.api_key = os.getenv("OPENAI_API_KEY")

EVAL_API_CALL_DELAY_SECONDS = float(os.getenv("TEXT2SQL_EVAL_API_CALL_DELAY_SECONDS", "0"))
EVAL_API_429_MAX_RETRIES = int(os.getenv("TEXT2SQL_EVAL_API_429_MAX_RETRIES", "6"))
EVAL_API_429_FALLBACK_DELAY_SECONDS = float(os.getenv("TEXT2SQL_EVAL_API_429_FALLBACK_DELAY_SECONDS", "30"))
EVAL_API_429_BUFFER_SECONDS = float(os.getenv("TEXT2SQL_EVAL_API_429_BUFFER_SECONDS", "3"))
# TEXT2SQL-EVAL-002. One API call can chain four or five LLM calls; in Flex mode each may wait
# minutes for capacity and is retried inside the API, so the wait is far longer, and a timeout
# is retried instead of skipping the question.
EVAL_API_TIMEOUT_SECONDS = float(os.getenv("TEXT2SQL_EVAL_API_TIMEOUT_SECONDS", "120"))
EVAL_API_FLEX_TIMEOUT_SECONDS = float(os.getenv("TEXT2SQL_EVAL_API_FLEX_TIMEOUT_SECONDS", "3600"))
EVAL_API_FLEX_TIMEOUT_MAX_RETRIES = int(os.getenv("TEXT2SQL_EVAL_API_FLEX_TIMEOUT_MAX_RETRIES", "3"))


def _extract_retry_after_seconds(response=None, response_json=None, error_text: str = ""):
    """Extract retry-after seconds from HTTP headers, structured JSON, or provider error text."""
    candidates = []

    if response is not None:
        retry_after = response.headers.get("Retry-After")
        if retry_after:
            try:
                candidates.append(float(retry_after))
            except (TypeError, ValueError):
                pass

    if isinstance(response_json, dict):
        for key in ["retry_after_seconds", "retry_after", "suggested_retry_after_seconds"]:
            value = response_json.get(key)
            if value is not None:
                try:
                    candidates.append(float(value))
                except (TypeError, ValueError):
                    pass

        retry_hint = response_json.get("retry_info")
        if isinstance(retry_hint, dict):
            value = retry_hint.get("retry_after_seconds")
            if value is not None:
                try:
                    candidates.append(float(value))
                except (TypeError, ValueError):
                    pass

    raw_text = error_text or ""
    patterns = [
        r"Please retry in\s+([0-9]+(?:\.[0-9]+)?)s",
        r"retryDelay['\"]?\s*[:=]\s*['\"]?([0-9]+(?:\.[0-9]+)?)s",
        r"retry after\s+([0-9]+(?:\.[0-9]+)?)s",
    ]
    for pattern in patterns:
        match = re.search(pattern, raw_text, flags=re.IGNORECASE)
        if match:
            try:
                candidates.append(float(match.group(1)))
            except (TypeError, ValueError):
                pass

    if not candidates:
        return None
    return max(candidates)


def _is_retryable_quota_error(response=None, response_json=None, error_text: str = "") -> bool:
    """Return True when the response/error indicates a retryable provider quota/rate-limit failure."""
    if response is not None and response.status_code == 429:
        return True

    if isinstance(response_json, dict):
        if response_json.get("is_retryable") is True and str(response_json.get("error_code") or "") == "429":
            return True
        if response_json.get("error_code") == "429":
            return True

    haystack = error_text or ""
    upper = haystack.upper()
    return (
        "RESOURCE_EXHAUSTED" in upper
        or "RATE_LIMIT" in upper
        or "QUOTA EXCEEDED" in upper
        or "ERROR CODE: 429" in upper
        or "429" in upper and "RETRY" in upper
    )


# FASTAPI-TEXT2SQL-234. The two tasks added by -232 (result_entity, answer_single_value)
# now have their own columns in T_WC_T2S_EVALUATION_EXECUTION. Rows written before the
# columns existed carry NULL there. NULL does not mean gpt-4o, it means "written before the
# question arose", so those rows are never backfilled; a run at the default model matches
# them (the three-model form of every campaign up to 1.1.19), a run at any other model does
# not. That single rule keeps the old runs readable and gives every new setting its own
# namespace.
DEFAULT_TASK_MODEL = "gpt-4o"


def task_model_clause(column: str, value: str, prefix: str = "") -> str:
    """SQL predicate for one of the two late model columns: the default model also matches
    the NULL of the rows written before the column existed, any other model matches itself."""
    safe = str(value).replace("'", "''")
    col = f"{prefix}{column}"
    if value == DEFAULT_TASK_MODEL:
        return f"({col} = '{safe}' OR {col} IS NULL)"
    return f"{col} = '{safe}'"


# FASTAPI-TEXT2SQL-277. The vision model of an image run joins the run signature: an image
# campaign on gpt-6-astra and one on claude-fable-5-2, same five text models, are two
# namespaces. Set once from the command line (`--input-kind image`), None on a text run, whose
# rows carry VISION_MODEL NULL: a text run never reads, skips or rescores an image row.
VISION_RUN_MODEL = None


def vision_model_clause(prefix: str = "") -> str:
    """VISION_MODEL predicate of the run: the model on an image run, NULL on a text run."""
    col = f"{prefix}VISION_MODEL"
    if VISION_RUN_MODEL is None:
        return f"AND {col} IS NULL "
    safe = str(VISION_RUN_MODEL).replace("'", "''")
    return f"AND {col} = '{safe}' "


# TEXT2SQL-EVAL-007 (FASTAPI-TEXT2SQL-389). `--cache-pass` asks every question twice: a warm
# call (cache read off, cache write on, as a normal campaign) then the same text with the cache
# read on, and stores the SECOND answer. Those rows carry CACHE_PASS = 1 and form their own
# namespace (export folder `_cache`), so a normal campaign never reads, skips or rescores them.
# CACHE_PASS_COLUMN is set at startup from the live table: before
# migrate-evaluation-execution-cache-pass.sql has run, a normal run adds no clause at all and
# works as before, and a --cache-pass run stops with the migration to apply.
CACHE_PASS_RUN = False
CACHE_PASS_COLUMN = False


def cache_pass_clause(prefix: str = "") -> str:
    """CACHE_PASS predicate of the run: 1 on a --cache-pass run, NULL or 0 on any other."""
    if not CACHE_PASS_COLUMN:
        return ""
    col = f"{prefix}CACHE_PASS"
    if CACHE_PASS_RUN:
        return f"AND {col} = 1 "
    return f"AND ({col} IS NULL OR {col} = 0) "


# PROVIDER-INDEP-004 (2026-12-14). The embeddings model the API searches ChromaDB with
# (`embedding_model`: text-embedding-3-large or gemini-embedding-2) joins the run signature in its
# own column, EMBEDDING_MODEL. NULL is the OpenAI model: every row written before the column
# existed was searched with it, so a run at the default matches them and keeps its folder name;
# a run on Gemini embeddings gets its own namespace and the `_emb-` suffix. Same startup probe as
# CACHE_PASS: before migrate-evaluation-execution-embedding-model.sql has run, a default run adds
# no clause and a Gemini-embeddings run stops with the migration to apply.
DEFAULT_EMBEDDING_MODEL = "text-embedding-3-large"
EMBEDDING_RUN_MODEL = DEFAULT_EMBEDDING_MODEL
EMBEDDING_MODEL_COLUMN = False


def embedding_model_clause(prefix: str = "") -> str:
    """EMBEDDING_MODEL predicate of the run; the default model also matches NULL."""
    if not EMBEDDING_MODEL_COLUMN:
        return ""
    col = f"{prefix}EMBEDDING_MODEL"
    safe = str(EMBEDDING_RUN_MODEL).replace("'", "''")
    if EMBEDDING_RUN_MODEL == DEFAULT_EMBEDDING_MODEL:
        return f"AND ({col} = '{safe}' OR {col} IS NULL) "
    return f"AND {col} = '{safe}' "


def late_models_clause(result_entity_model: str, answer_single_value_model: str, prefix: str = "") -> str:
    """Both late columns, ready to append after the three historical ones, and the vision
    column of -277, so every place that builds the run signature gets it at once. The
    cache-pass column of TEXT2SQL-EVAL-007 joins the signature the same way."""
    return (f"AND {task_model_clause('RESULT_ENTITY_MODEL', result_entity_model, prefix)} "
            f"AND {task_model_clause('ANSWER_SINGLE_VALUE_MODEL', answer_single_value_model, prefix)} "
            + vision_model_clause(prefix) + cache_pass_clause(prefix) + embedding_model_clause(prefix))


def late_models_suffix(result_entity_model, answer_single_value_model, vision_model=None, cache_pass=None,
                       embedding_model=None) -> str:
    """Folder and file-name suffix, read from the ROW, never from the command line: empty
    when both are the default or NULL and the row is a text row, so every folder written so
    far keeps its name (<version>_<lang>_<ee>_<t2s>_<complex>) and the analysis scripts that
    build that path keep working unchanged. An image row adds `_vis-<model>` (-277), a
    cache-pass row `_cache` (TEXT2SQL-EVAL-007)."""
    parts = []
    if result_entity_model and result_entity_model != DEFAULT_TASK_MODEL:
        parts.append("re-" + slug_for_filename(result_entity_model, max_len=40))
    if answer_single_value_model and answer_single_value_model != DEFAULT_TASK_MODEL:
        parts.append("asv-" + slug_for_filename(answer_single_value_model, max_len=40))
    if vision_model:
        parts.append("vis-" + slug_for_filename(vision_model, max_len=40))
    if cache_pass:
        parts.append("cache")
    if embedding_model and embedding_model != DEFAULT_EMBEDDING_MODEL:
        parts.append("emb-" + slug_for_filename(embedding_model, max_len=40))
    return ("_" + "_".join(parts)) if parts else ""


class PromptCacheGuard:
    """Stop a campaign as soon as the provider prompt cache stops holding (PROMPT-CACHING-010).

    Why it exists: on 2026-09-27 a gpt-6-sol campaign read nothing from cache on 57 % of its
    text2sql calls, 0 % on the first thirty in a row, and ran to the end anyway. On gpt-5.6 and
    later a miss is a cache write at 1.25x the input price, so the text2sql task cost what gpt-4o
    costs instead of a quarter of it, and the campaign measured a price nobody would pay. The
    next day, at the same pace, the same prefix was cached on 100 % of calls: the miss rate
    depends on the provider at a given hour, which only a live check can catch.

    How it reads: `llm_usage` (FASTAPI-TEXT2SQL-296) on every response. A call is a HIT when at
    least `HIT_RATIO` of its prompt came from cache. Only tasks whose prompt is cacheable count
    (>= 1,024 tokens per call: text2sql, entity_extraction, complex_question; result_entity sits
    below the provider's floor and would read as a permanent miss). The first `warmup` calls of
    each task are ignored, since a cold prefix is a write by construction. Past that, over the
    last `window` calls of a task, a hit rate under `min_hit` stops the run.

    Calibration: gpt-4o's text2sql read 98.7 % of the 1.1.19 baseline, entity_extraction 97 % in
    the Sol run itself; the Sol run would have been stopped after 23 questions. min_hit 0 disables.

    The floor depends on the provider (2026-12-20). Gemini's implicit cache starts at 4,096 input
    tokens on the 3.x and 4 models (ai.google.dev, context caching, read that day), not at
    OpenAI's 1,024. With the 1,024 floor, result_entity on gemini-3.5-flash-lite (about 1,570
    tokens) was counted, never read from cache, and stopped the first all-Gemini campaign at
    evaluation 31. On Gemini a miss is billed at the plain input price, with no write premium,
    so such a task has nothing for the guard to protect.

    Gemini 4 models are not guarded at all (2026-12-21). Google offers no explicit cache for
    them, so the API creates none and they rely on the implicit cache alone, which Google does
    not guarantee. complex_question on gemini-4-neon (about 4,380 tokens, a shared prefix
    probably under the 4,096 minimum) read 0 % from cache and stopped the same campaign at
    evaluation 2484, though a miss there costs only the plain input price. The gemini-3.x tasks
    keep the guard: they use the explicit cache, whose breakage is what it catches.

    result_entity on Claude is not guarded either (2026-12-22). The API puts a Claude cache
    breakpoint only where the prompt carries its CACHE_BOUNDARY marker (text2sql, entity
    extraction, the escalation); the classifier's prompt (about 2,300 tokens on Haiku 5.5) has
    none, on purpose, so it is never cached and a miss is billed at the plain input price, with
    no write premium: $0.0003 a call on Haiku. Counted, it stopped the first Claude 5.6 campaign
    at evaluation 24 (0 of 20 calls from cache).
    """

    HIT_RATIO = 0.9
    MIN_PROMPT_PER_CALL = 1024
    MIN_PROMPT_PER_CALL_BY_MODEL_PREFIX = (("gemini-", 4096),)
    UNGUARDED_MODEL_PREFIXES = ("gemini-4",)
    UNGUARDED_TASKS_BY_MODEL_PREFIX = (("claude-", "result_entity"),)

    @classmethod
    def min_prompt_per_call(cls, model) -> float:
        strmodel = str(model or "").lower()
        if strmodel.startswith(cls.UNGUARDED_MODEL_PREFIXES):
            return float("inf")
        for strprefix, lngfloor in cls.MIN_PROMPT_PER_CALL_BY_MODEL_PREFIX:
            if strmodel.startswith(strprefix):
                return lngfloor
        return cls.MIN_PROMPT_PER_CALL

    def __init__(self, min_hit: float = 0.7, window: int = 20, warmup: int = 3):
        self.min_hit = float(min_hit or 0)
        self.window = max(1, int(window))
        self.warmup = max(0, int(warmup))
        self.seen = {}
        self.recent = {}
        self.models = {}

    def observe(self, llm_usage):
        """Record one response; return a stop reason, or None to go on."""
        if self.min_hit <= 0 or not isinstance(llm_usage, dict):
            return None
        for task, entry in llm_usage.items():
            if not isinstance(entry, dict):
                continue
            # FASTAPI-TEXT2SQL-277: each image is a new prompt (~7,000 tokens, the picture
            # itself), so the vision task can never read from cache. Counting it stopped both
            # 2026-11-10 image campaigns at call 23 (3 warm-up + 20 misses) before scoring.
            if str(task).startswith("vision"):
                continue
            calls = int(entry.get("calls") or 0)
            prompt = int(entry.get("prompt_tokens") or 0)
            if calls <= 0 or prompt / calls < self.min_prompt_per_call(entry.get("model")):
                continue
            strmodel = str(entry.get("model") or "").lower()
            if any(strmodel.startswith(p) and task == t for p, t in self.UNGUARDED_TASKS_BY_MODEL_PREFIX):
                continue
            hit = (int(entry.get("cached_tokens") or 0) / prompt) >= self.HIT_RATIO
            self.seen[task] = self.seen.get(task, 0) + 1
            self.models[task] = entry.get("model")
            if self.seen[task] <= self.warmup:
                continue
            ring = self.recent.setdefault(task, [])
            ring.append(hit)
            del ring[:-self.window]
            if len(ring) == self.window:
                rate = sum(ring) / self.window
                if rate < self.min_hit:
                    return (f"task {task} on {self.models[task]}: {sum(ring)} of its last {self.window} calls "
                            f"read the prompt from cache ({rate:.0%}, the floor is {self.min_hit:.0%})")
        return None


class ReasoningBudgetGuard:
    """Stop a campaign whose text-to-SQL task thinks too much (PROVIDER-INDEP-004, 2026-12-22).

    Why it exists: the all-Gemini campaign on 1.1.21 (2026-12-20/21) ran gemini-3.8-flash at its
    `medium` default thinking level, the API sending none. It matched OpenAI on accuracy but
    cost 2.5 times as much and answered 3 times slower, and nothing stopped it: $52 for two
    languages before anyone read the bill.

    How it reads: on every response with at least one text2sql call, completion tokens per call
    (reasoning included, as the providers bill them) and `text2sql_processing_time`. A cache hit
    or a direct lookup makes no call and is skipped. After `warmup` calls, two medians are
    compared with ceilings, and any one crossed stops the run:

    - the median over the last `window` (50) calls, against the WINDOW ceiling, during the
      first 100 calls only: catches a misconfigured thinking level early, from the 53rd call;
    - the median over the whole run once it has 100 calls, against the RUN ceiling, lower:
      catches a thinking level that is steadily too high without being a runaway.

    Why the window stops watching after 100 calls: the bank's hard questions come in blocks
    (movies and series together, aggregates per decade), and a 50-call median measures the
    block. Measured on 2026-12-22: Gemini's worst 50-call window reached 4.2 times its run
    median; on the healthy Sonnet 5.6 run (median 607 tokens, 4.1 s over 897 calls) the window
    reached 1,270 tokens on ids 2500 to 2527 and stopped it, questions that cost Gemini 2.2 times
    its own median, with the bank's harder tail still to come. The run median holds: on Gemini
    it only rose from 1,146 to 1,375 tokens between call 897 and the end. A RESUMED run is
    another matter: it starts its medians on the bank's tail, 1.7 times harder than its head on
    Gemini, so resume a run already proven healthy with the guard off.

    Ceilings per provider, because Claude's tokenizer counts about twice as many tokens as
    OpenAI's for the same prompt (1.7 to 2 times, measured on 1.1.19) and Opus writes longer
    answers. Simulated on the exports of the three past campaigns (2026-12-22), the healthy runs
    must pass and the Gemini medium run must stop:

        run (text2sql)                 median over 50 calls, max     run median after 100, max
        gpt-6-sol, effort low          468 tokens, 4.2 s             347 tokens, 3.3 s
        claude-opus-5-5, effort low    804 tokens, 7.5 s             613 tokens, 5.9 s
        gemini-3.8-flash, medium       5,476 tokens, 34.9 s          its MIN is 887 tokens, 6.8 s

        ceilings                       window: tokens / seconds      run: tokens / seconds
        claude-*                       1,200 / 10                    900 / 8
        every other model              800 / 7                       600 / 5

    The first guard (2.26.11: 800 tokens or 7 s over 30 calls, for every provider) would have
    stopped the healthy Opus 5.5 run, whose median over 30 calls reached 1,034 tokens and 8.5 s
    when a category of long SQL came up. Hence 50 calls, and a ceiling per tokenizer. Replayed
    on the Opus 5.5 English run with its tokens multiplied (its median at low effort is 540
    tokens, 5.4 s): times 1.3 passes, times 1.5 stops at question 160, times 2 at question 103.
    The Gemini medium runs stop at question 53 in both languages.

    `max_tokens` / `max_seconds` given explicitly (a number) replace the window ceiling of every
    provider, the run ceiling becoming 3/4 of it; 0 disables; None keeps the table. Seconds are
    off under OpenAI Flex, slow by design.
    """

    CEILINGS = {
        # prefix: (window tokens, window seconds, run tokens, run seconds)
        "claude-": (1200.0, 10.0, 900.0, 8.0),
        "": (800.0, 7.0, 600.0, 5.0),
    }
    RUN_MIN_CALLS = 100

    def __init__(self, max_tokens=None, max_seconds=None, window: int = 50,
                 warmup: int = 3, check_seconds: bool = True):
        self.override_tokens = None if max_tokens is None else float(max_tokens or 0)
        self.override_seconds = None if max_seconds is None else float(max_seconds or 0)
        self.check_seconds = check_seconds
        self.window = max(1, int(window))
        self.warmup = max(0, int(warmup))
        self.seen = 0
        self.tokens = []
        self.seconds = []
        self.model = None

    def ceilings(self, model=None):
        """(window tokens, window seconds, run tokens, run seconds) for this model, 0 = off."""
        strmodel = str(model or self.model or "").strip().lower()
        prefix = next(p for p in self.CEILINGS if strmodel.startswith(p))
        wt, ws, rt, rs = self.CEILINGS[prefix]
        if self.override_tokens is not None:
            wt, rt = self.override_tokens, self.override_tokens * 0.75
        if self.override_seconds is not None:
            ws, rs = self.override_seconds, self.override_seconds * 0.75
        if not self.check_seconds:
            ws = rs = 0.0
        return wt, ws, rt, rs

    def describe(self, model) -> str:
        wt, ws, rt, rs = self.ceilings(model)
        if not (wt or ws or rt or rs):
            return "off"
        return (f"{model}: median over the last {self.window} text2sql calls above {wt:,.0f} tokens or "
                f"{ws:.0f} s, or over the run (from {self.RUN_MIN_CALLS} calls) above {rt:,.0f} tokens or "
                f"{rs:.0f} s (0 = off)")

    def observe(self, response_json):
        """Record one response; return a stop reason, or None to go on."""
        if not isinstance(response_json, dict):
            return None
        entry = (response_json.get("llm_usage") or {}).get("text2sql")
        if not isinstance(entry, dict):
            return None
        calls = int(entry.get("calls") or 0)
        if calls <= 0:
            return None
        self.seen += 1
        self.model = entry.get("model") or self.model
        if self.seen <= self.warmup:
            return None
        self.tokens.append(int(entry.get("completion_tokens") or 0) / calls)
        fltseconds = response_json.get("text2sql_processing_time")
        if isinstance(fltseconds, (int, float)) and fltseconds > 0:
            self.seconds.append(float(fltseconds))
        wt, ws, rt, rs = self.ceilings()
        # The window only watches the opening calls: later, the bank's hard questions come in
        # blocks and a 50-call median measures the block, not the model (see the docstring).
        blnopening = len(self.tokens) <= self.RUN_MIN_CALLS
        checks = (
            (self.tokens[-self.window:], self.window, wt if blnopening else 0, "tokens per call", f"its last {self.window} calls"),
            (self.seconds[-self.window:], self.window, ws if blnopening else 0, "s per question", f"its last {self.window} calls"),
            (self.tokens, self.RUN_MIN_CALLS, rt, "tokens per call", f"the {len(self.tokens)} calls of the run"),
            (self.seconds, self.RUN_MIN_CALLS, rs, "s per question", f"the {len(self.seconds)} calls of the run"),
        )
        for values, needed, ceiling, unit, scope in checks:
            if ceiling > 0 and len(values) >= needed:
                fltmedian = statistics.median(values)
                if fltmedian > ceiling:
                    return (f"text2sql on {self.model}: median of {fltmedian:,.1f} {unit} over {scope} "
                            f"(the ceiling is {ceiling:,.0f})")
        return None


def post_text2sql(url, headers, payload, lngid, strevallang, lngapitimeoutseconds, blnflexprocessing, dictflexstats):
    """One /search/text2sql call with the 429/quota and Flex-timeout retries of phase 11.
    Returns (response, response_json); either may be None on a failure the caller skips.
    Moved out of the phase-11 loop for TEXT2SQL-EVAL-007, whose cache pass calls it twice."""
    retry_count = 0
    timeout_retry_count = 0
    response = None
    response_json = None
    while True:
        try:
            response = requests.post(url, headers=headers, json=payload, timeout=lngapitimeoutseconds)
        except (requests.exceptions.ReadTimeout, requests.exceptions.ConnectionError) as e:
            print(f"⚠ Request failed for eval id {lngid} [{strevallang}]: {type(e).__name__}: {e}")
            # TEXT2SQL-EVAL-002: in Flex mode a slow call is expected, so it is
            # retried rather than leaving the question without a row.
            if blnflexprocessing and timeout_retry_count < EVAL_API_FLEX_TIMEOUT_MAX_RETRIES:
                timeout_retry_count += 1
                dictflexstats["timeout_retries"] += 1
                response = None
                print(f"⚠ Flex mode: retrying the question (attempt {timeout_retry_count + 1}/{EVAL_API_FLEX_TIMEOUT_MAX_RETRIES + 1}) in {EVAL_API_429_FALLBACK_DELAY_SECONDS:.0f}s")
                time.sleep(EVAL_API_429_FALLBACK_DELAY_SECONDS)
                continue
            break

        response_json = None
        try:
            response_json = response.json()
        except ValueError:
            response_json = None

        error_text = ""
        if isinstance(response_json, dict):
            error_text = str(response_json.get("error") or "")
        if response is not None and response.status_code >= 400 and not error_text:
            error_text = response.text or ""

        is_retryable = _is_retryable_quota_error(response=response, response_json=response_json, error_text=error_text)
        if is_retryable:
            retry_count += 1
            retry_after = _extract_retry_after_seconds(response=response, response_json=response_json, error_text=error_text)
            wait_seconds = (retry_after if retry_after is not None else EVAL_API_429_FALLBACK_DELAY_SECONDS) + EVAL_API_429_BUFFER_SECONDS
            structured_error_code = None
            structured_is_retryable = None
            structured_provider = None
            if isinstance(response_json, dict):
                structured_error_code = response_json.get("error_code")
                structured_is_retryable = response_json.get("is_retryable")
                structured_provider = response_json.get("provider")
            print(f"⚠ Retryable 429/quota error for eval id {lngid} [{strevallang}] (attempt {retry_count}/{EVAL_API_429_MAX_RETRIES})")
            print(
                f"⚠ Retry metadata: status={response.status_code if response is not None else 'n/a'} "
                f"error_code={structured_error_code} is_retryable={structured_is_retryable} "
                f"provider={structured_provider} retry_after_seconds={retry_after}"
            )
            if error_text:
                print(f"⚠ Retry error text: {error_text}")
            print(f"⚠ Waiting {wait_seconds:.1f}s before retry")
            if retry_count >= EVAL_API_429_MAX_RETRIES:
                print(f"❌ Retry budget exhausted for eval id {lngid} [{strevallang}]. Stopping evaluation run.")
                sys.exit(1)
            time.sleep(wait_seconds)
            continue

        # TEXT2SQL-EVAL-010: no usable OpenAI key is a configuration error, not a wrong answer:
        # stop at the first one rather than score hundreds of failures.
        if response is not None and response.status_code == 401 and isinstance(response_json, dict):
            detail = response_json.get("detail")
            if isinstance(detail, dict) and detail.get("error_code") == "openai_key_required":
                print(f"❌ The API asks for an OpenAI key (eval id {lngid} [{strevallang}]): set OPENAI_API_KEY "
                      "in text2sql-eval/.env, it is sent as X-OpenAI-Key. Stopping the run, nothing scored.")
                sys.exit(1)
            # PROVIDER-INDEP-004: a key of another provider of the run's models is missing.
            if isinstance(detail, dict) and detail.get("error_code") == "provider_key_required":
                print(f"❌ The API asks for the key of {', '.join(detail.get('missing_providers') or ['?'])} "
                      f"(eval id {lngid} [{strevallang}]): set it in text2sql-eval/.env (GOOGLE_API_KEY for "
                      "google, sent as X-Google-Key). Stopping the run, nothing scored.")
                sys.exit(1)

        try:
            response.raise_for_status()
        except requests.exceptions.HTTPError as e:
            print(f"⚠ Request failed for eval id {lngid} [{strevallang}]: {type(e).__name__}: {e}")
            break

        if response_json is None:
            print(f"⚠ Response JSON parsing failed for eval id {lngid} [{strevallang}]")
            break

        break
    return response, response_json


# Model of the Phase 4/5/6 translations, moved from gpt-4o on 2026-10-01. Sol rather than Luna:
# a translation is stored once and read by every later campaign, and Luna rewrote content it
# should have passed through in the gpt-5.6-luna result_entity bench (see AGENTS.md).
TRANSLATION_MODEL = "gpt-6-sol"


def translate_question(question: str, src_lang: str, dst_lang: str, glossary: dict | None = None) -> str:
    """Translate an evaluation question with TRANSLATION_MODEL (EVALUATIONS-019).

    The model is told never to translate a title or a name and never to correct the
    question; the only titles it translates are those of `glossary`, which come from
    the database (see fetch_title_rows). The caller must still check the output with
    t2s_eval.looks_like_refusal() before storing it.
    """
    strsystem = t2s_eval.translation_system_prompt(src_lang, dst_lang, glossary or {})
    if TRANSLATION_MODEL.startswith("gemini-"):
        # PROVIDER-INDEP-004 (2026-12-14): --translation-model gemini-* runs on GOOGLE_API_KEY,
        # so a campaign can run with no OpenAI call at all.
        from google import genai
        from google.genai import types as genai_types
        res = genai.Client(api_key=os.getenv("GOOGLE_API_KEY")).models.generate_content(
            model=TRANSLATION_MODEL, contents=question,
            config=genai_types.GenerateContentConfig(system_instruction=strsystem))
        return (res.text or "").strip()
    client = openai.OpenAI(api_key=openai.api_key)
    response = client.chat.completions.create(
        model=TRANSLATION_MODEL,
        messages=[
            {"role": "system", "content": strsystem},
            {"role": "user", "content": question},
        ],
        # GPT-6 is a reasoning model: it rejects temperature=0 and takes an effort instead.
        # "low" is the GPT-6 floor (it has no "none"), as in text2sql._EFFORT_BY_FAMILY.
        reasoning_effort="low",
    )
    return response.choices[0].message.content.strip()


def translate_question_to_french(question: str, glossary: dict | None = None) -> str:
    """Translate an evaluation question from English to French with TRANSLATION_MODEL."""
    return translate_question(question, "en", "fr", glossary)


def translate_question_to_english(question: str, glossary: dict | None = None) -> str:
    """Translate an evaluation question from French to English with TRANSLATION_MODEL."""
    return translate_question(question, "fr", "en", glossary)


def fetch_title_rows(cursor, question: str, src_lang: str) -> list:
    """Movies and series whose title, in the question's language, is EXACTLY one of the
    question's word sequences, with their title in the other language. Two indexed
    IN lookups (MOVIE_TITLE / MOVIE_TITLE_FR, SERIE_TITLE / SERIE_TITLE_FR), no scan.
    The database is the only source of a translated title (EVALUATIONS-019)."""
    grams = [g for g in t2s_eval.question_ngrams(question) if t2s_eval.is_title_candidate(g)][:200]
    if not grams:
        return []
    placeholders = ", ".join(["%s"] * len(grams))
    rows = []
    for kind, table, id_col, en_col, fr_col in (
        ("movie", "T_WC_T2S_MOVIE", "ID_MOVIE", "MOVIE_TITLE", "MOVIE_TITLE_FR"),
        ("serie", "T_WC_T2S_SERIE", "ID_SERIE", "SERIE_TITLE", "SERIE_TITLE_FR"),
    ):
        src_col, dst_col = (en_col, fr_col) if src_lang == "en" else (fr_col, en_col)
        cursor.execute(
            f"SELECT {id_col} AS id, {src_col} AS src, {dst_col} AS dst FROM {table} "
            f"WHERE {src_col} IN ({placeholders})", grams)
        rows += [dict(r, kind=kind) for r in cursor.fetchall()]
    return rows


def guarded_translation(cursor, lngid, question: str, src_lang: str, dst_lang: str, assertion: str = ""):
    """Translate one bank question, or return None and say why (EVALUATIONS-019).

    None is returned, and nothing must be stored, when the source is plainly already in
    the target language (French typed into the English column caused the fifteen
    refusals of 2026-09) or when the output reads as a refusal. The column then stays
    empty and the row is retried at the next run, or fixed by hand."""
    if t2s_eval.guess_language(question) == dst_lang:
        print(f"SKIPPED {lngid}: the source text already reads as '{dst_lang}', fix the columns by hand: {question[:80]}")
        return None
    glossary = t2s_eval.build_title_glossary(
        question, fetch_title_rows(cursor, question, src_lang), t2s_eval.assertion_ids(assertion))
    if glossary:
        print(f"Title glossary from the database: {glossary}")
    translated = translate_question(question, src_lang, dst_lang, glossary)
    if t2s_eval.looks_like_refusal(translated):
        print(f"REJECTED {lngid}: the translation reads as a refusal, nothing stored: {translated[:80]}")
        return None
    if t2s_eval.guess_language(translated) == src_lang:
        print(f"WARNING {lngid}: the translation still reads as '{src_lang}', stored anyway, check it: {translated[:80]}")
    return translated


# ---------------------------------------------------------------------------
# JSON export helpers (Phases 30 / 31 / 32) — write taxonomy / question bank /
# execution rows out to /shared/<subfolder>/*.json so an LLM can analyse the
# evaluator's output without needing direct DB access.
# ---------------------------------------------------------------------------
EXPORT_BASE_DIR = os.getenv("TEXT2SQL_EVAL_EXPORT_DIR", "/shared")

QUESTION_TRANSLATION_NOTE = (
    "Each evaluation carries an English (`question_en`) and a French (`question_fr`) form. "
    "One side is the original input typed by the user; the other is automatically translated by "
    "gpt-4o (gpt-6-sol since 2026-10-01) through Phase 5 (EN→FR) or Phase 6 (FR→EN) of the evaluator. Translations are generally "
    "high-quality but may differ in wording from a natively-typed equivalent — keep this in mind "
    "when comparing API outputs across languages."
)


def slug_for_filename(text, max_len=60):
    """ASCII-fold + lowercase + replace non-alphanumeric runs with '-' + truncate.

    'Best films of Martin Scorsese?' -> 'best-films-of-martin-scorsese'
    'gpt-4o' -> 'gpt-4o'  (already filesystem-safe)
    Returns 'untitled' when the input collapses to an empty slug.
    """
    if not text:
        return "untitled"
    nfkd = unicodedata.normalize("NFKD", str(text))
    ascii_only = "".join(c for c in nfkd if not unicodedata.combining(c))
    ascii_only = ascii_only.encode("ascii", "ignore").decode("ascii")
    slug = re.sub(r"[^a-z0-9]+", "-", ascii_only.lower()).strip("-")
    if len(slug) > max_len:
        slug = slug[:max_len].rstrip("-")
    return slug or "untitled"


def json_default(obj):
    """JSON serializer for date/datetime/Decimal/bytes coming out of pymysql rows.

    bytes is handled because the exports below select every column of their table: a BLOB or
    a BINARY column added later would otherwise abort the whole file with a TypeError, and
    the point of selecting everything is that a new column must never break the export.
    """
    if isinstance(obj, (datetime, date)):
        return obj.isoformat()
    if isinstance(obj, Decimal):
        return float(obj)
    if isinstance(obj, (bytes, bytearray)):
        return obj.decode("utf-8", errors="replace")
    raise TypeError(f"Type {type(obj).__name__} not JSON serializable")


def add_extra_columns(payload, row, curated):
    """Append every row column the curated payload does not already carry, lowercased.

    This is the forward-compatibility hook for the JSON exports. Phases 30 and 31 select
    `*`, so the row carries whatever the table holds today; `curated` lists the columns that
    already have a hand-chosen JSON key and placement, and everything else lands at the top
    level under its own name in lower case.

    Why it exists: ASSERTION_REFRESH_SQL and ASSERTION_REFRESH_LAST were live in the table
    and driving the living-assertion refresh in tmdb-movie-preprocess, while the export
    listed its columns one by one and so never mentioned them. Anyone reading
    `data/evaluation/` to learn the schema concluded the feature did not exist. A column
    added to the table from now on reaches the JSON without touching this file.

    Curated columns keep their chosen key so existing consumers are unaffected; extras follow
    table order, so a diff between two exports shows the new field once and reorders nothing.
    Empty strings become None, matching what the curated fields already do.
    """
    consumed = {str(c).upper() for c in curated}
    for strcolumn in row.keys():
        if str(strcolumn).upper() in consumed:
            continue
        value = row[strcolumn]
        if isinstance(value, str):
            value = value.strip() or None
        payload[str(strcolumn).lower()] = value
    return payload


def ensure_export_dir(subfolder):
    """Create EXPORT_BASE_DIR/<subfolder> if missing; return the absolute path or None on error."""
    target = os.path.join(EXPORT_BASE_DIR, subfolder)
    try:
        os.makedirs(target, exist_ok=True)
        return target
    except OSError as e:
        print(f"⚠ Cannot create directory {target}: {e}")
        return None


def write_json_if_changed(output_dir, filename, payload):
    """Write JSON file when missing or when content differs from disk; return 'wrote' / 'skipped' / 'error'.

    'skipped' = file already exists with byte-identical serialized content (no write performed).
    'wrote'   = file was created or overwritten because content differed.
    """
    output_path = os.path.join(output_dir, filename)
    try:
        new_content = json.dumps(payload, ensure_ascii=False, indent=2, default=json_default)
    except (TypeError, ValueError) as e:
        print(f"⚠ Failed to serialize payload for {output_path}: {e}")
        return "error"
    if os.path.exists(output_path):
        try:
            with open(output_path, "r", encoding="utf-8") as f:
                existing_content = f.read()
            if existing_content == new_content:
                return "skipped"
        except OSError as e:
            print(f"⚠ Failed to read {output_path} (will attempt rewrite): {e}")
    try:
        with open(output_path, "w", encoding="utf-8") as f:
            f.write(new_content)
        return "wrote"
    except OSError as e:
        print(f"⚠ Failed to write {output_path}: {e}")
        return "error"

# ---------------------------------------------------------------------------
# CLI arguments (all optional; defaults match the previous hardcoded values)
# ---------------------------------------------------------------------------
_parser = argparse.ArgumentParser(description="Text2SQL evaluation runner")
# LLM-TASKS-010 (2026-10-03): the first two defaults follow the API, which serves gpt-6-sol on
# both tasks, so a campaign without flags measures production. The gpt-4o baseline stays one
# flag away (--entity-extraction-model gpt-4o --text2sql-model gpt-4o). DEFAULT_TASK_MODEL above
# does not move: it describes the NULL of the two late columns, written by gpt-4o runs.
_parser.add_argument("--entity-extraction-model", default="gpt-6-sol",
                     help="LLM model for entity extraction (default: gpt-6-sol, the API default)")
# GPT-6-008 (2026-11-10): gpt-6.1-terra was the API default for a few hours, reverted for latency.
_parser.add_argument("--text2sql-model", default="gpt-6-sol",
                     help="LLM model for text-to-SQL (default: gpt-6-sol, the API default)")
# Follows the API default (strcomplexquestionmodeldefault in fastapi-text2sql/text2sql.py):
# gpt-6.2-sol since 2026-12-10, two weeks after the API moved (2026-11-25); gpt-6.1-sol from
# GPT-6-007 (2026-10-17), gpt-4o before. The value is part of the execution tuple, so the runs
# made on gpt-6.1-sol keep their own namespace and are reached with --complex-model gpt-6.1-sol.
_parser.add_argument("--complex-model", default="gpt-6.2-sol",
                     help="LLM model for entity identification (default: gpt-6.2-sol, the API default since 2026-11-25; gpt-6.1-sol before)")
# FASTAPI-TEXT2SQL-232 gave the answer-entity classifier and the single-value answerer their
# own selectors. They are the third and fifth LLM tasks of the pipeline, and until then the
# evaluator could not move either one, so a per-task model campaign was not expressible here.
# LLM-TASKS-003 (Philippe, 2026-10-03): follows the API default, gpt-6-luna since GPT-6-003, so a
# bare campaign measures production. Runs on it land in their own folder (_re-gpt-6-luna, -234);
# DEFAULT_TASK_MODEL stays gpt-4o, it only describes the NULL of the rows written before -234.
_parser.add_argument("--result-entity-model", default="gpt-6-luna",
                     help="LLM model for the answer-entity classifier (default: gpt-6-luna, the API default)")
# FASTAPI-TEXT2SQL-331 (2026-10-15): the API no longer has this task. The flag survives as a
# LABEL of the execution namespace only (ANSWER_SINGLE_VALUE_MODEL, the `_asv-` suffix), so the
# rows written before stay addressable; it is not sent to the API any more. Leave it at gpt-4o.
_parser.add_argument("--answer-single-value-model", default="gpt-4o",
                     help="Namespace label only since FASTAPI-TEXT2SQL-331, not sent to the API (default: gpt-4o)")
_parser.add_argument("--api-version", default="1.1.14",
                     help="API version to evaluate against (default: 1.1.14)")
# TEXT2SQL-EVAL-011 (2026-12-17). The instance is named, not derived from the version: several
# instances run side by side (blue, green, violet, brown) and any of them may serve any version.
# Without either flag the old parity rule (even patch on API_PORT_BLUE, odd on API_PORT_GREEN)
# still applies, with a warning. Phase 11 checks GET / of the target first and stops on a version
# or instance mismatch; the instance is written into JSON_RESULT (eval_target) and the export.
_parser.add_argument("--instance", default="",
                     help="API instance to evaluate (blue, green, violet, brown; list in "
                          "TEXT2SQL_API_INSTANCES of .env), on the host of TEXT2SQL_API_URL")
_parser.add_argument("--api-url", default="",
                     help="Full base URL of the API, scheme and port included (overrides --instance's port)")
_parser.add_argument("--language", default="*",
                     help="Language filter: 'en', 'fr', or '*' for all (default: *)")
_parser.add_argument("--store-to-cache", dest="store_to_cache", action="store_true",
                     help="Store evaluation API results in cache (default: true)")
_parser.add_argument("--no-store-to-cache", dest="store_to_cache", action="store_false",
                     help="Do not store evaluation API results in cache")
# FASTAPI-TEXT2SQL-256. These used to send `complex_model_used` in the request body, a field
# `Text2SQLRequest` does not declare, so Pydantic dropped it and the flag changed nothing at
# all while `complex_question_processing` sat hard-coded at True next to it. The run therefore
# always allowed the stronger-model escalation, and the default flag said the opposite. They
# now drive `complex_question_processing`, which is the switch the API actually honours.
# `--complex-question-processing` is the accurate name; the two older spellings are kept as
# aliases so existing invocations keep working, and they mean what they always claimed to.
_parser.add_argument("--complex-question-processing", "--complex-model-used",
                     dest="complex_question_processing", action="store_true",
                     help="Allow the stronger-model escalation during the run (default: true)")
_parser.add_argument("--no-complex-question-processing", "--no-complex-model-used",
                     dest="complex_question_processing", action="store_false",
                     help="Forbid the escalation: the API returns the raw error or empty result")
# TEXT2SQL-EVAL-002 (2026-10-18). Ask the API for OpenAI Flex processing: half the price of the
# GPT-6 calls, slower. The API retries a refused Flex call, then sends it once at the standard
# tier. Not part of the namespace (the model tuple of the skip rule): same models, same answers.
# Default since 2026-10-19 (evaluator 2.13): on when one of the run's models is a Flex-eligible
# OpenAI model (GPT-5.x, GPT-6), off otherwise, so a Claude or Gemini run is not labelled Flex.
_parser.add_argument("--flex-processing", dest="flex_processing", action="store_true",
                     help="Ask the API for OpenAI Flex processing (half price, slower; "
                          "default: on when a model of the run is GPT-5.x or GPT-6)")
_parser.add_argument("--no-flex-processing", dest="flex_processing", action="store_false",
                     help="Standard OpenAI tier")
_parser.set_defaults(store_to_cache=True)
_parser.set_defaults(complex_question_processing=True)
_parser.set_defaults(flex_processing=None)
_parser.add_argument("--cache-guard-min-hit", type=float, default=0.7,
                     help="PROMPT-CACHING-010: stop the run when fewer than this share of the last "
                          "--cache-guard-window calls of a cacheable task read their prompt from "
                          "the provider cache. 0 disables the guard.")
_parser.add_argument("--cache-guard-window", type=int, default=20,
                     help="Calls per task the cache guard looks back over (default 20).")
_parser.add_argument("--reasoning-guard-max-tokens", default="auto",
                     help="Stop the run when the median of completion tokens per text2sql call, over "
                          "the last --reasoning-guard-window calls, exceeds this (a thinking level "
                          "set too high). auto (default): the ceiling of the provider, 1,200 for "
                          "claude-* and 800 for the others, with a run-wide median ceiling of 900 / "
                          "600 from 100 calls. A number replaces the window ceiling of every "
                          "provider (run ceiling 3/4 of it). 0 disables.")
_parser.add_argument("--reasoning-guard-max-seconds", default="auto",
                     help="Same, on the median text2sql_processing_time in seconds: auto = 10 s for "
                          "claude-* and 7 s for the others (run-wide 8 / 5). 0 disables; off under "
                          "OpenAI Flex.")
_parser.add_argument("--reasoning-guard-window", type=int, default=50,
                     help="text2sql calls the reasoning guard looks back over (default 50).")
_parser.add_argument("--cache-guard-warmup", type=int, default=3,
                     help="First calls of each task the cache guard ignores, a cold prefix being a write (default 3).")
# FASTAPI-TEXT2SQL-301. Restrict phases 11 (run), 20 (score) and 32 (export) to a subset of the
# bank. Phases 4-6 (bank translations), 10 (purge), 30 and 31 (bank exports) stay whole: they
# work on the bank, not on a run. Rows a subset run writes are ordinary rows of their
# configuration, so a full campaign launched later on the same configuration skips them.
_parser.add_argument("--eval-ids", default="",
                     help="Comma-separated evaluation ids: run, score and export only those")
_parser.add_argument("--eval-ids-file", default="",
                     help="File of evaluation ids, one per line (# comments allowed), same effect as --eval-ids")
_parser.add_argument("--subset", default="", choices=["", "escalated"],
                     help="Preset subset. 'escalated': the questions the baseline run escalated, plus "
                          "those the bank declares RESOLUTION_MODE='complex'. The baseline is this "
                          "run's configuration with --complex-model replaced by "
                          "--subset-baseline-complex-model. Combined with --eval-ids, the intersection.")
_parser.add_argument("--subset-baseline-complex-model", default="gpt-4o",
                     help="Entity identification model of the baseline run the 'escalated' subset is read from and "
                          "compared against (default: gpt-4o)")
# FASTAPI-TEXT2SQL-277. Image-input evaluations: the bank rows with INPUT_KIND = 'image'. Their
# picture (INPUT_IMAGE_PATH, relative to EVAL_FIXTURES_DIR) is deposited on POST /uploads/vision
# before the question is asked, and the vision model joins the run signature (VISION_MODEL).
_parser.add_argument("--input-kind", default="text", choices=["text", "image"],
                     help="'text' (default): the text bank, as before. 'image': the image "
                          "evaluations only, each picture deposited on the API first.")
_parser.add_argument("--vision-identification-model", default="gpt-6.2-sol",
                     help="Vision model of an image run (llm_model_vision), checked against the "
                          "API's echo; ignored on a text run (default: gpt-6.2-sol)")
_parser.add_argument("--cache-pass", dest="cache_pass", action="store_true", default=False,
                     help="Off by default. Ask each question twice, cache read off then on, and "
                          "store the cached answer in its own namespace (CACHE_PASS = 1, export "
                          "folder _cache) to catch defects of the cache-hit path (TEXT2SQL-EVAL-007). "
                          "Text runs only.")
# PROVIDER-INDEP-004 (2026-12-14). Any model for any task: the five text and vision fields above
# already take any name the API knows (gpt-*, gemini-*, claude-*); the embeddings model is the
# sixth choice. The API pays each provider with the key of the same name in this run's .env
# (OPENAI_API_KEY, GOOGLE_API_KEY, ...), sent as X-*-Key headers.
_parser.add_argument("--embedding-model", default=DEFAULT_EMBEDDING_MODEL,
                     choices=[DEFAULT_EMBEDDING_MODEL, "gemini-embedding-2"],
                     help="Embeddings model of the ChromaDB searches (embedding_model), checked against "
                          "the API's echo (default: text-embedding-3-large; gemini-embedding-2 searches "
                          "the <name>_gemini768 copies and writes the _emb- namespace)")
_parser.add_argument("--translation-model", default="gpt-6-sol",
                     help="Model that translates untranslated bank questions in phases 4-6 "
                          "(default: gpt-6-sol; a gemini-* model uses GOOGLE_API_KEY)")
_cli_args = _parser.parse_args()
EMBEDDING_RUN_MODEL = _cli_args.embedding_model
TRANSLATION_MODEL = _cli_args.translation_model.strip()
EVAL_FIXTURES_DIR = os.getenv("EVAL_FIXTURES_DIR", "/shared/fixtures")
if _cli_args.input_kind == "image":
    VISION_RUN_MODEL = _cli_args.vision_identification_model.strip()
CACHE_PASS_RUN = bool(_cli_args.cache_pass)
if CACHE_PASS_RUN and VISION_RUN_MODEL is not None:
    print("--cache-pass is for text runs only: an image run never writes the recognition cache.")
    sys.exit(2)

datnow = datetime.now(cp.paris_tz)
# Compute the date and time for J-1 (yesterday)
# So we are sure to find the TMDb Id export files for this day
delta = timedelta(days=1)
datjminus1 = datnow - delta
#strdatjminus1 = datjminus1.strftime("%Y-%m-%d %H:%M:%S")
strdattodayminus1 = datjminus1.strftime("%Y-%m-%d")
strdattodayminus1us = datjminus1.strftime("%m_%d_%Y")

try:
    conn = cp.f_getconnection()
    with conn:
        with conn.cursor() as cursor:
            cursor3 = conn.cursor()
            # TEXT2SQL-EVAL-007: is the CACHE_PASS column there yet? Read once, before any
            # clause is built (module level: this assignment sets the global).
            cursor3.execute("SHOW COLUMNS FROM T_WC_T2S_EVALUATION_EXECUTION LIKE 'CACHE_PASS'")
            CACHE_PASS_COLUMN = bool(cursor3.fetchall())
            # PROVIDER-INDEP-004: is the EMBEDDING_MODEL column there yet? Same rule as CACHE_PASS.
            cursor3.execute("SHOW COLUMNS FROM T_WC_T2S_EVALUATION_EXECUTION LIKE 'EMBEDDING_MODEL'")
            EMBEDDING_MODEL_COLUMN = bool(cursor3.fetchall())
            if EMBEDDING_RUN_MODEL != DEFAULT_EMBEDDING_MODEL and not EMBEDDING_MODEL_COLUMN:
                print("--embedding-model " + EMBEDDING_RUN_MODEL + " needs the EMBEDDING_MODEL column: apply "
                      "migrate-evaluation-execution-embedding-model.sql first (voie 2).")
                sys.exit(2)
            print(f"Embeddings model: {EMBEDDING_RUN_MODEL}")
            if CACHE_PASS_RUN:
                if not CACHE_PASS_COLUMN:
                    print("--cache-pass needs the CACHE_PASS column: apply "
                          "migrate-evaluation-execution-cache-pass.sql first (voie 2).")
                    sys.exit(2)
                print("Cache pass (TEXT2SQL-EVAL-007): ON. Each question is asked twice, cache read "
                      "off then on; the cached answer is stored and scored (export folder _cache).")
            # Start timing the script execution
            start_time = time.time()
            strnow = datetime.now(cp.paris_tz).strftime("%Y-%m-%d %H:%M:%S")
            cp.f_setservervariable("strtext2sqlevalstartdatetime",strnow,"Date and time of the last start of the Text2SQL evaluation",0)
            strprocessesexecutedprevious = cp.f_getservervariable("strtext2sqlevalprocessesexecuted",0)
            strprocessesexecuteddesc = "List of processes executed in the Text2SQL evaluation"
            cp.f_setservervariable("strtext2sqlevalprocessesexecutedprevious",strprocessesexecutedprevious,strprocessesexecuteddesc + " (previous execution)",0)
            strprocessesexecuted = ""
            cp.f_setservervariable("strtext2sqlevalprocessesexecuted",strprocessesexecuted,strprocessesexecuteddesc,0)
            strtotalruntimedesc = "Total runtime of the TMDb crawler"
            strtotalruntimeprevious = cp.f_getservervariable("strtext2sqlevaltotalruntime",0)
            cp.f_setservervariable("strtext2sqlevaltotalruntimeprevious",strtotalruntimeprevious,strtotalruntimedesc + " (previous execution)",0)
            strtotalruntime = "RUNNING"
            cp.f_setservervariable("strtext2sqlevaltotalruntime",strtotalruntime,strtotalruntimedesc,0)
            
            strentityextractionmodeleval = _cli_args.entity_extraction_model
            strtext2sqlmodeleval = _cli_args.text2sql_model
            strcomplexmodeleval = _cli_args.complex_model
            strresultentitymodeleval = _cli_args.result_entity_model
            stranswersinglevaluemodeleval = _cli_args.answer_single_value_model
            strapiversioneval = _cli_args.api_version
            strlanguage = _cli_args.language
            blnstoretocache = _cli_args.store_to_cache
            blncomplexquestionprocessing = _cli_args.complex_question_processing
            # TEXT2SQL-EVAL-002: Flex mode and its counters, summed over the run for the end screen.
            try:
                with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "VERSION"), encoding="utf-8") as objversion:
                    strevaluatorversion = objversion.read().strip()
            except OSError:
                strevaluatorversion = "unknown"
            print(f"text2sql-eval {strevaluatorversion}")
            # TEXT2SQL-EVAL-010: which provider keys go to the API (names only, never the values)
            print(f"Provider keys sent to the API: {t2s_eval.provider_key_summary()}")
            blnflexprocessing = _cli_args.flex_processing
            if blnflexprocessing is None:
                blnflexprocessing = t2s_eval.any_flex_eligible_model(
                    strentityextractionmodeleval, strtext2sqlmodeleval,
                    strcomplexmodeleval, strresultentitymodeleval)
            dictflexstats = {"rows": 0, "flex_calls": 0, "standard_calls": 0, "retries": 0,
                             "fallbacks": 0, "timeout_retries": 0}
            lngapitimeoutseconds = EVAL_API_FLEX_TIMEOUT_SECONDS if blnflexprocessing else EVAL_API_TIMEOUT_SECONDS
            print(f"OpenAI Flex processing (TEXT2SQL-EVAL-002): {'ON, half price, slower' if blnflexprocessing else 'off'}"
                  f"; API call timeout {lngapitimeoutseconds:.0f} s")
            # PROMPT-CACHING-010: one guard for the whole run, all languages together.
            objcacheguard = PromptCacheGuard(
                min_hit=_cli_args.cache_guard_min_hit,
                window=_cli_args.cache_guard_window,
                warmup=_cli_args.cache_guard_warmup,
            )
            print(f"Prompt-cache guard: stop under {objcacheguard.min_hit:.0%} of cache hits over the last "
                  f"{objcacheguard.window} calls of a task, after {objcacheguard.warmup} warm-up calls"
                  + ("" if objcacheguard.min_hit > 0 else " (DISABLED)"))
            def _guard_ceiling(strvalue):
                strvalue = str(strvalue if strvalue is not None else "auto").strip().lower()
                return None if strvalue in ("", "auto") else float(strvalue)
            objreasoningguard = ReasoningBudgetGuard(
                max_tokens=_guard_ceiling(_cli_args.reasoning_guard_max_tokens),
                max_seconds=_guard_ceiling(_cli_args.reasoning_guard_max_seconds),
                window=_cli_args.reasoning_guard_window,
                check_seconds=not blnflexprocessing,
            )
            print(f"Reasoning guard: {objreasoningguard.describe(strtext2sqlmodeleval)}")

            # FASTAPI-TEXT2SQL-301: the subset, computed once, before any phase. None = whole bank.
            arrsubsetids = None
            strsubsetdesc = ""
            arrsubsetlangs = ["en", "fr"] if strlanguage == "*" else [strlanguage]
            strsubsetbaselinecomplexmodel = _cli_args.subset_baseline_complex_model
            strsubsetidstext = _cli_args.eval_ids or ""
            if _cli_args.eval_ids_file:
                with open(_cli_args.eval_ids_file, encoding="utf-8") as fh:
                    strsubsetidstext += "\n" + fh.read()
            if strsubsetidstext.strip():
                arrsubsetids = t2s_eval.parse_eval_ids(strsubsetidstext)
                strsubsetdesc = f"{len(arrsubsetids)} id(s) given"
            if _cli_args.subset == "escalated":
                dictsubset = t2s_eval.escalated_subset(
                    cursor, t2s_eval.format_api_version(strapiversioneval),
                    strentityextractionmodeleval, strtext2sqlmodeleval, strsubsetbaselinecomplexmodel,
                    late_models_clause(strresultentitymodeleval, stranswersinglevaluemodeleval, "x."),
                    arrsubsetlangs,
                )
                strpresetdesc = (f"escalated: {dictsubset['escalated']} escalated by the baseline "
                                 f"(complex={strsubsetbaselinecomplexmodel}) + {dictsubset['declared_not_escalated']} "
                                 f"declared complex that did not escalate = {len(dictsubset['ids'])}")
                if arrsubsetids is None:
                    arrsubsetids = dictsubset["ids"]
                    strsubsetdesc = strpresetdesc
                else:
                    arrsubsetids = sorted(set(arrsubsetids) & set(dictsubset["ids"]))
                    strsubsetdesc += f", intersected with the preset ({strpresetdesc}): {len(arrsubsetids)} left"
                if dictsubset["escalated"] == 0:
                    print("WARNING (-301): the baseline run escalated nothing on this configuration, or does not exist "
                          f"(version {strapiversioneval}, ee={strentityextractionmodeleval}, t2s={strtext2sqlmodeleval}, "
                          f"complex={strsubsetbaselinecomplexmodel}, language {strlanguage}). The subset holds only the "
                          "declared-complex questions. Run the baseline in full first.")
                if strcomplexmodeleval == strsubsetbaselinecomplexmodel:
                    print("NOTE (-301): --complex-model equals the baseline entity identification model: this is the baseline "
                          "itself, the head-to-head will compare the run with itself.")
            if arrsubsetids is not None:
                print(f"Subset (FASTAPI-TEXT2SQL-301): {strsubsetdesc}. Phases 11, 20 and 32 are limited to it.")

            #arrprocessscope = {11: 'run evals'}
            #arrprocessscope = {20: 'process evals'}
            arrprocessscope = {4: 'translate categories to French', 5: 'translate EN to FR', 6: 'translate FR to EN', 10: 'cleanup deleted eval executions', 11: 'run evals', 20: 'process evals', 30: 'export categories to JSON', 31: 'export evaluations to JSON', 32: 'export executions to JSON'}
            # TEXT2SQL-EVAL-011: resolve the target once and check it answers the expected version
            # (and instance, when one is named) before phase 11 sends its first question. The
            # per-answer api_version check below stays: it catches a restart during the run.
            dictapitarget = None
            if 11 in arrprocessscope:
                try:
                    dictapitarget = api_target.resolve(_cli_args.api_url, _cli_args.instance, strapiversioneval)
                except ValueError as e:
                    print(f"API target: {e}")
                    sys.exit(2)
                if dictapitarget["warning"]:
                    print(f"⚠ {dictapitarget['warning']}")
                dictapiidentity = api_target.fetch_identity(dictapitarget["base_url"], os.getenv("TEXT2SQL_API_KEY", ""))
                print(f"API target ({dictapitarget['source']}): {dictapitarget['base_url']}, instance "
                      f"{dictapiidentity.get('instance') or '?'}, api_version {dictapiidentity.get('api_version') or '?'}, "
                      f"bktrees_ready {dictapiidentity.get('bktrees_ready')}")
                arrtargeterrors = api_target.check_identity(dictapitarget, dictapiidentity, strapiversioneval)
                if arrtargeterrors:
                    for strerror in arrtargeterrors:
                        print(f"API target mismatch: {strerror}")
                    print("Stopped before the first question: nothing was sent, nothing was stored.")
                    sys.exit(2)
                # What the instance says of itself wins over the name asked for (an --api-url
                # without --instance has only the answer of GET / to go by).
                dictapitarget["instance"] = dictapiidentity.get("instance") or dictapitarget["instance"]
            #arrprocessscope = {4: 'translate categories to French', 5: 'translate EN to FR', 6: 'translate FR to EN', 10: 'cleanup deleted eval executions', 20: 'process evals', 30: 'export categories to JSON', 31: 'export evaluations to JSON', 32: 'export executions to JSON'}
            strrunevalidold = cp.f_getservervariable("strtext2sqlevalrunevalid",0)
            # Pre-initialize process-20 accumulators so the global-score summary
            # printed at the end of the script always has values to read, even
            # when process 20 is not in arrprocessscope.
            dblcumulatedscore = 0
            dblevalcount = 0
            # FASTAPI-TEXT2SQL-277: the vision identification score, apart from the global one.
            dblvisionscore = 0
            lngvisioncount = 0
            # Taux d'escalade par mode declare (FASTAPI-TEXT2SQL-257). "standard" doit tendre
            # vers 0 %, "complex" vers 100 %, et l'ecart est le seul chiffre qui dise si le
            # chemin normal se degrade sans que le score global bouge.
            arrresolutionmodestats = {}
            # FASTAPI-TEXT2SQL-296. Tokens per task over the campaign, from `llm_usage` in
            # each JSON_RESULT. Rows written before the API returned it contribute nothing and
            # are counted apart, so a partial sum is never read as a whole one.
            arrllmusagestats = {}
            lng_llm_usage_rows = 0
            lng_llm_usage_missing = 0
            # FASTAPI-TEXT2SQL-337. What the campaign cost at list prices, from `llm_cost` and
            # `embedding_usage` in each JSON_RESULT (API 1.1.19 after 2026-10-21). Rows without
            # them are counted apart, like the token rows above.
            dictcoststats = {"rows": 0, "total_usd": 0.0, "llm_usd": 0.0, "embeddings_usd": 0.0,
                             "embedding_calls": 0, "embedding_tokens": 0, "unpriced": set()}
            dbl_entity_extraction_processing_time_sum = 0.0
            lng_entity_extraction_processing_time_count = 0
            dbl_text2sql_processing_time_sum = 0.0
            lng_text2sql_processing_time_count = 0
            dbl_embeddings_processing_time_sum = 0.0
            lng_embeddings_processing_time_count = 0
            dbl_query_execution_time_sum = 0.0
            lng_query_execution_time_count = 0
            dbl_total_processing_time_sum = 0.0
            lng_total_processing_time_count = 0
            for intindex, strdesc in arrprocessscope.items():
                # Get the current date and time
                datnow = datetime.now(cp.paris_tz)
                # Compute the date and time 14 days ago
                delta = timedelta(days=14)
                datjminus14 = datnow - delta
                strdatjminus14 = datjminus14.strftime("%Y-%m-%d %H:%M:%S")
                strprocessesexecuted += str(intindex) + ", "
                cp.f_setservervariable("strtext2sqlevalprocessesexecuted",strprocessesexecuted,strprocessesexecuteddesc,0)
                # Print the result (optional)
                #print("Current Date and Time:", current_datetime)
                #print("Date and Time 14 days ago:", past_datetime)
                # Now use the TMDb API to import data into the MySQL database
                # print(intindex, value)
                strcurrentprocess = ""
                strsql = ""
                strapiversionevalformatted = t2s_eval.format_api_version(strapiversioneval)
                lngrowsperpageeval = 100
                if intindex == 4:
                    strcurrentprocess = f"{intindex}: translating evaluation categories to French "
                    strsql = ""
                    strsql += "SELECT ID_T2S_EVALUATION_CATEGORY AS id, DESCRIPTION "
                    strsql += "FROM T_WC_T2S_EVALUATION_CATEGORY "
                    strsql += "WHERE DELETED = 0 "
                    strsql += "AND DESCRIPTION IS NOT NULL "
                    strsql += "AND DESCRIPTION <> '' "
                    strsql += "AND (DESCRIPTION_FR IS NULL OR DESCRIPTION_FR = '') "
                    strsql += "ORDER BY ID_T2S_EVALUATION_CATEGORY ASC "
                elif intindex == 5:
                    strcurrentprocess = f"{intindex}: translating evaluation questions from English to French "
                    strsql = ""
                    strsql += "SELECT ID_T2S_EVALUATION AS id, QUESTION, ASSERTIONS_QUERY_RESULT "
                    strsql += "FROM T_WC_T2S_EVALUATION "
                    strsql += "WHERE DELETED = 0 "
                    strsql += "AND QUESTION IS NOT NULL "
                    strsql += "AND QUESTION <> '' "
                    strsql += "AND (QUESTION_FR IS NULL OR QUESTION_FR = '') "
                    strsql += "ORDER BY ID_T2S_EVALUATION ASC "
                    #strsql += "LIMIT 10 "
                elif intindex == 6:
                    strcurrentprocess = f"{intindex}: translating evaluation questions from French to English "
                    strsql = ""
                    strsql += "SELECT ID_T2S_EVALUATION AS id, QUESTION_FR, ASSERTIONS_QUERY_RESULT "
                    strsql += "FROM T_WC_T2S_EVALUATION "
                    strsql += "WHERE DELETED = 0 "
                    strsql += "AND QUESTION_FR IS NOT NULL "
                    strsql += "AND QUESTION_FR <> '' "
                    strsql += "AND (QUESTION IS NULL OR QUESTION = '') "
                    strsql += "ORDER BY ID_T2S_EVALUATION ASC "
                    strsql += "LIMIT 10 "
                elif intindex == 10:
                    strcurrentprocess = f"{intindex}: deleting deleted records from T_WC_T2S_EVALUATION_EXECUTION "
                    print(strcurrentprocess)
                    cp.f_setservervariable("strtext2sqlevalcurrentprocess",strcurrentprocess,"Current process in the Text2SQL evaluation",0)
                    strsql = "DELETE FROM T_WC_T2S_EVALUATION_EXECUTION WHERE DELETED = 1"
                    print(strsql)
                    cursor.execute(strsql)
                    cp.connectioncp.commit()
                    continue
                elif intindex == 11:
                    # Running evaluations on the FastAPI text2SQL API
                    strlangdesc = {"en": "English", "fr": "French", "*": "all-language"}
                    strcurrentprocess = f"{intindex}: running {strlangdesc.get(strlanguage, strlanguage)} evaluations on the FastAPI text2SQL API "
                    strsql = ""
                    strsql += "SELECT ID_T2S_EVALUATION AS id, QUESTION, QUESTION_FR, INPUT_IMAGE_PATH "
                    strsql += "FROM T_WC_T2S_EVALUATION "
                    strsql += "WHERE IS_EVAL = 1 "
                    strsql += "AND DELETED = 0 "
                    strsql += "AND ( "
                    strsql += "(ASSERTIONS_QUERY_RESULT <> '' AND ASSERTIONS_QUERY_RESULT IS NOT NULL) "
                    strsql += "OR (ASSERTIONS_ENTITY_EXTRACTION <> '' AND ASSERTIONS_ENTITY_EXTRACTION IS NOT NULL) "
                    strsql += "OR (ASSERTIONS_SQL_QUERY <> '' AND ASSERTIONS_SQL_QUERY IS NOT NULL) "
                    strsql += "OR (ASSERTIONS_VISION_IDENTIFICATION <> '' AND ASSERTIONS_VISION_IDENTIFICATION IS NOT NULL) "
                    strsql += ") "
                    # FASTAPI-TEXT2SQL-277. An image evaluation has no question of its own (the
                    # picture is the question), so on an image run the language filters below
                    # test nothing but the skip rule: the "question present" half is neutralised.
                    if VISION_RUN_MODEL is None:
                        strsql += "AND (INPUT_KIND IS NULL OR INPUT_KIND <> 'image') "
                        strqen = "QUESTION IS NOT NULL AND QUESTION <> ''"
                        strqfr = "QUESTION_FR IS NOT NULL AND QUESTION_FR <> ''"
                    else:
                        strsql += "AND INPUT_KIND = 'image' AND INPUT_IMAGE_PATH IS NOT NULL AND INPUT_IMAGE_PATH <> '' "
                        strqen = strqfr = "1 = 1"
                    strnotinbase = (
                        "SELECT T_WC_T2S_EVALUATION_EXECUTION.ID_T2S_EVALUATION "
                        "FROM T_WC_T2S_EVALUATION_EXECUTION "
                        "WHERE T_WC_T2S_EVALUATION_EXECUTION.DELETED = 0 "
                        f"AND API_VERSION = '{strapiversionevalformatted}' "
                        f"AND ENTITY_EXTRACTION_MODEL = '{strentityextractionmodeleval}' "
                        f"AND TEXT2SQL_MODEL = '{strtext2sqlmodeleval}' "
                        f"AND COMPLEX_MODEL = '{strcomplexmodeleval}' "
                        + late_models_clause(strresultentitymodeleval, stranswersinglevaluemodeleval)
                    )
                    if strlanguage == "en":
                        strsql += f"AND {strqen} "
                        strsql += "AND ID_T2S_EVALUATION NOT IN ( "
                        strsql += strnotinbase + "AND LANG = 'en' "
                        strsql += ") "
                    elif strlanguage == "fr":
                        strsql += f"AND {strqfr} "
                        strsql += "AND ID_T2S_EVALUATION NOT IN ( "
                        strsql += strnotinbase + "AND LANG = 'fr' "
                        strsql += ") "
                    else:  # "*"
                        strsql += f"AND (({strqen}) OR ({strqfr})) "
                        strsql += "AND ( "
                        strsql += f"({strqen} AND ID_T2S_EVALUATION NOT IN ( "
                        strsql += strnotinbase + "AND LANG = 'en' "
                        strsql += ")) "
                        strsql += "OR "
                        strsql += f"({strqfr} AND ID_T2S_EVALUATION NOT IN ( "
                        strsql += strnotinbase + "AND LANG = 'fr' "
                        strsql += ")) "
                        strsql += ") "
                    if arrsubsetids is not None:
                        strsql += t2s_eval.ids_in_clause("ID_T2S_EVALUATION", arrsubsetids)
                    #strrunevalidold = "486"
                    if strrunevalidold != "":
                        strsql += "AND ID_T2S_EVALUATION >= " + strrunevalidold + " "
                    strsql += "ORDER BY ID_T2S_EVALUATION ASC "
                    #strsql += "LIMIT 10 "
                elif intindex == 20:
                    # Processing evaluations results to compute the scoring
                    strcurrentprocess = f"{intindex}: processing evaluations to compute the results "
                    strsql = ""
                    # RESOLUTION_MODE est relu ICI, dans la phase de calcul, et non dans la phase de
                    # passage : c'est ce qui rend une requalification rejouable sans rappeler
                    # l'API, exactement comme une assertion modifiee (FASTAPI-TEXT2SQL-257).
                    strsql += "SELECT T_WC_T2S_EVALUATION_EXECUTION.ID_ROW AS id, T_WC_T2S_EVALUATION_EXECUTION.JSON_RESULT, T_WC_T2S_EVALUATION.ASSERTIONS_QUERY_RESULT, T_WC_T2S_EVALUATION.ASSERTIONS_ENTITY_EXTRACTION, T_WC_T2S_EVALUATION.ASSERTIONS_SQL_QUERY, T_WC_T2S_EVALUATION.RESOLUTION_MODE, T_WC_T2S_EVALUATION.ASSERTIONS_VISION_IDENTIFICATION "
                    strsql += "FROM T_WC_T2S_EVALUATION_EXECUTION "
                    strsql += "INNER JOIN T_WC_T2S_EVALUATION ON T_WC_T2S_EVALUATION.ID_T2S_EVALUATION = T_WC_T2S_EVALUATION_EXECUTION.ID_T2S_EVALUATION "
                    strsql += "WHERE T_WC_T2S_EVALUATION.DELETED = 0 "
                    strsql += "AND T_WC_T2S_EVALUATION_EXECUTION.DELETED = 0 "
                    strsql += "AND API_VERSION = '" + strapiversionevalformatted + "' AND ENTITY_EXTRACTION_MODEL = '" + strentityextractionmodeleval + "' AND TEXT2SQL_MODEL = '" + strtext2sqlmodeleval + "' AND COMPLEX_MODEL = '" + strcomplexmodeleval + "' "
                    strsql += late_models_clause(strresultentitymodeleval, stranswersinglevaluemodeleval, "T_WC_T2S_EVALUATION_EXECUTION.")
                    if strlanguage != "*":
                        strsql += "AND T_WC_T2S_EVALUATION_EXECUTION.LANG = '" + strlanguage + "' "
                    if arrsubsetids is not None:
                        strsql += t2s_eval.ids_in_clause("T_WC_T2S_EVALUATION_EXECUTION.ID_T2S_EVALUATION", arrsubsetids)
                    #strsql += "AND T_WC_T2S_EVALUATION_EXECUTION.ID_T2S_EVALUATION IN (1) "
                    #strsql += "AND T_WC_T2S_EVALUATION_EXECUTION.ID_T2S_EVALUATION IN (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 20, 13, 14, 2139) "
                    strsql += "ORDER BY T_WC_T2S_EVALUATION_EXECUTION.ID_T2S_EVALUATION ASC "
                    #strsql += "LIMIT 5 "
                elif intindex == 30:
                    # Export evaluation categories to /shared/evaluation_category/*.json (full taxonomy, CLI-agnostic)
                    strcurrentprocess = f"{intindex}: exporting evaluation categories to {EXPORT_BASE_DIR}/evaluation_category "
                    strsql = ""
                    # SELECT * on purpose: every column of the taxonomy reaches the JSON, and a
                    # column added later is exported by add_extra_columns() with no code change.
                    strsql += "SELECT *, ID_T2S_EVALUATION_CATEGORY AS id "
                    strsql += "FROM T_WC_T2S_EVALUATION_CATEGORY "
                    strsql += "WHERE DELETED = 0 "
                    strsql += "ORDER BY ID_T2S_EVALUATION_CATEGORY ASC "
                    lng_export_wrote = 0
                    lng_export_skipped = 0
                    lng_export_errors = 0
                elif intindex == 31:
                    # Export evaluation question bank to /shared/evaluation/*.json (full bank, CLI-agnostic)
                    strcurrentprocess = f"{intindex}: exporting evaluations to {EXPORT_BASE_DIR}/evaluation "
                    strsql = ""
                    # SELECT * on purpose. The hand-listed column set is exactly how
                    # ASSERTION_REFRESH_SQL and ASSERTION_REFRESH_LAST stayed invisible in the
                    # export while being live in the table: the list was written before they
                    # existed and nobody thought to extend it. Everything is selected now, the
                    # curated fields below keep their names, and add_extra_columns() carries the
                    # rest, including any column added after this line was written.
                    strsql += "SELECT *, ID_T2S_EVALUATION AS id "
                    strsql += "FROM T_WC_T2S_EVALUATION "
                    strsql += "WHERE DELETED = 0 "
                    strsql += "ORDER BY ID_T2S_EVALUATION ASC "
                    lng_export_wrote = 0
                    lng_export_skipped = 0
                    lng_export_errors = 0
                elif intindex == 32:
                    # Export evaluation executions to
                    # /shared/evaluation_execution/<api_version>_<lang>_<eemodel>_<t2smodel>_<complexmodel>/*.json
                    # (filtered by CLI tuple — same scope as Phase 20). One subfolder per run signature
                    # so successive evaluations across versions/models/languages stay separated.
                    strcurrentprocess = f"{intindex}: exporting evaluation executions to {EXPORT_BASE_DIR}/evaluation_execution/<run-subfolder> "
                    strsql = ""
                    # SELECT * on purpose, comme les phases 30 et 31 (FASTAPI-TEXT2SQL-258).
                    # La liste de colonnes ecrite a la main qui tenait ici avait pris huit
                    # colonnes de retard : RESULT_ENTITY_PROCESSING_TIME, EMBEDDINGS_CACHE_SEARCH_TIME,
                    # ENTITY_RESOLUTION_PLANNING_TIME, COMPLEX_QUESTION_PROCESSING_TIME,
                    # ENTITY_RAW_FALLBACK_COUNT, NO_ENTITY_EXTRACTED et les deux ENTITY_MATCH_WORST_*
                    # etaient nommees dans le dictionnaire d'export mais absentes du SELECT, donc
                    # `row.get()` rendait None et le bloc "timings" sortait a moitie vide, en
                    # silence. Verifie sur un fichier reel de la campagne 001.001.018 : huit cles
                    # sur treize a null alors que la base porte la valeur. Les quatre colonnes de
                    # -257 seraient tombees dans le meme trou.
                    strsql += "SELECT EE.*, EE.ID_ROW AS id "
                    strsql += "FROM T_WC_T2S_EVALUATION_EXECUTION EE "
                    strsql += "WHERE EE.DELETED = 0 "
                    strsql += f"AND EE.API_VERSION = '{strapiversionevalformatted}' "
                    strsql += f"AND EE.ENTITY_EXTRACTION_MODEL = '{strentityextractionmodeleval}' "
                    strsql += f"AND EE.TEXT2SQL_MODEL = '{strtext2sqlmodeleval}' "
                    strsql += f"AND EE.COMPLEX_MODEL = '{strcomplexmodeleval}' "
                    strsql += late_models_clause(strresultentitymodeleval, stranswersinglevaluemodeleval, "EE.")
                    if strlanguage != "*":
                        strsql += f"AND EE.LANG = '{strlanguage}' "
                    if arrsubsetids is not None:
                        strsql += t2s_eval.ids_in_clause("EE.ID_T2S_EVALUATION", arrsubsetids)
                    strsql += "ORDER BY EE.ID_ROW ASC "
                    lng_export_wrote = 0
                    lng_export_skipped = 0
                    lng_export_errors = 0
                if strsql != "":
                    print(strcurrentprocess)
                    cp.f_setservervariable("strtext2sqlevalcurrentprocess",strcurrentprocess,"Current process in the Text2SQL evaluation",0)
                    print(strsql)
                    lngcount = 0
                    strdescvarname = strdesc.replace(" ","")
                    print("strdescvarname", strdescvarname)
                    cursor.execute(strsql)
                    lngrowcount = cursor.rowcount
                    print(f"{lngrowcount} lines")
                    results = cursor.fetchall()
                    intconfigerror = False
                    #exit()
                    for row in results:
                        # print("------------------------------------------")
                        lngid = row['id']
                        print(f"{strdesc} id: {lngid}")
                        if intindex == 4:
                            strdescription = row['DESCRIPTION']
                            print(strdescription)
                            strdescriptionfr = translate_question_to_french(strdescription)
                            print(strdescriptionfr)
                            if t2s_eval.looks_like_refusal(strdescriptionfr):
                                print(f"REJECTED category {lngid}: the translation reads as a refusal, nothing stored")
                                continue
                            arrtranslationcouples = {}
                            arrtranslationcouples["DESCRIPTION_FR"] = strdescriptionfr
                            strsqltablename = "T_WC_T2S_EVALUATION_CATEGORY"
                            strsqlupdatecondition = f"ID_T2S_EVALUATION_CATEGORY = {lngid}"
                            cp.f_sqlupdatearray(strsqltablename,arrtranslationcouples,strsqlupdatecondition,1)
                        elif intindex == 5:
                            strquestion = row['QUESTION']
                            print(strquestion)
                            strquestionfr = guarded_translation(cursor3, lngid, strquestion, "en", "fr", row.get('ASSERTIONS_QUERY_RESULT') or "")
                            print(strquestionfr)
                            if strquestionfr is None:
                                continue
                            arrtranslationcouples = {}
                            arrtranslationcouples["QUESTION_FR"] = strquestionfr
                            strsqltablename = "T_WC_T2S_EVALUATION"
                            strsqlupdatecondition = f"ID_T2S_EVALUATION = {lngid}"
                            cp.f_sqlupdatearray(strsqltablename,arrtranslationcouples,strsqlupdatecondition,1)
                        elif intindex == 6:
                            strquestionfr = row['QUESTION_FR']
                            print(strquestionfr)
                            strquestion = guarded_translation(cursor3, lngid, strquestionfr, "fr", "en", row.get('ASSERTIONS_QUERY_RESULT') or "")
                            print(strquestion)
                            if strquestion is None:
                                continue
                            arrtranslationcouples = {}
                            arrtranslationcouples["QUESTION"] = strquestion
                            strsqltablename = "T_WC_T2S_EVALUATION"
                            strsqlupdatecondition = f"ID_T2S_EVALUATION = {lngid}"
                            cp.f_sqlupdatearray(strsqltablename,arrtranslationcouples,strsqlupdatecondition,1)
                        elif intindex == 11:
                            # Running evaluations on the FastAPI text2SQL API
                            strquestion_en = (row.get('QUESTION') or "").strip()
                            strquestion_fr = (row.get('QUESTION_FR') or "").strip()

                            # Build list of (question_text, lang_code) pairs to evaluate
                            arrlangpairs = []
                            # FASTAPI-TEXT2SQL-277: an image evaluation runs in every language
                            # asked, its question empty or not (the picture is the question).
                            blnimagerow = VISION_RUN_MODEL is not None
                            if strlanguage in ("en", "*") and (strquestion_en or blnimagerow):
                                arrlangpairs.append((strquestion_en, "en"))
                            if strlanguage in ("fr", "*") and (strquestion_fr or blnimagerow):
                                arrlangpairs.append((strquestion_fr, "fr"))

                            if not arrlangpairs:
                                continue

                            # For "*" mode, skip languages already evaluated for this row
                            if strlanguage == "*":
                                cursor3.execute(
                                    "SELECT LANG FROM T_WC_T2S_EVALUATION_EXECUTION "
                                    "WHERE DELETED = 0 AND ID_T2S_EVALUATION = %s "
                                    "AND API_VERSION = %s AND ENTITY_EXTRACTION_MODEL = %s "
                                    "AND TEXT2SQL_MODEL = %s AND COMPLEX_MODEL = %s "
                                    + late_models_clause(strresultentitymodeleval, stranswersinglevaluemodeleval),
                                    (lngid, strapiversionevalformatted, strentityextractionmodeleval, strtext2sqlmodeleval, strcomplexmodeleval)
                                )
                                arralreadydone = {r['LANG'] for r in cursor3.fetchall()}
                                arrlangpairs = [(q, l) for q, l in arrlangpairs if l not in arralreadydone]
                                if not arrlangpairs:
                                    continue

                            # Connection setup: the target resolved and checked before phase 11
                            # (TEXT2SQL-EVAL-011), no longer the parity of the version.
                            base_url = dictapitarget["base_url"]
                            url = f"{base_url}/search/text2sql"
                            api_key = os.getenv("TEXT2SQL_API_KEY")
                            # The API writes this label on the cache rows it stores (REQUEST_SOURCE,
                            # FASTAPI-TEXT2SQL-454): a campaign that stores to the production cache
                            # (--store-to-cache) can then be told from the visitors' questions.
                            headers = {"Content-Type": "application/json", "X-T2S-Client": "text2sql-eval"}
                            if api_key:
                                headers["X-API-Key"] = api_key
                            # TEXT2SQL-EVAL-010: the provider keys, OpenAI first (the API has none).
                            headers.update(t2s_eval.provider_key_headers())

                            # FASTAPI-TEXT2SQL-277. Deposit the picture once per evaluation, for
                            # both languages: an image_ref lives 30 days, the bank keeps the
                            # fixture path. A failed deposit is a CONFIGURATION error (fixtures
                            # missing, API down, key refused) and stops the run: scoring it as a
                            # wrong answer would charge the model with the evaluator's fault.
                            strimageref = None
                            if blnimagerow:
                                try:
                                    strfixture = t2s_eval.fixture_path(EVAL_FIXTURES_DIR, row.get('INPUT_IMAGE_PATH'))
                                    with open(strfixture, "rb") as objfixture:
                                        bytimage = objfixture.read()
                                    dictupheaders = {"Content-Type": "application/octet-stream"}
                                    if api_key:
                                        dictupheaders["X-API-Key"] = api_key
                                    objupload = requests.post(f"{base_url}/uploads/vision", headers=dictupheaders,
                                                              data=bytimage, timeout=120)
                                    objupload.raise_for_status()
                                    strimageref = (objupload.json() or {}).get("image_ref")
                                    if not strimageref:
                                        raise ValueError(f"no image_ref in the deposit answer: {objupload.text[:300]}")
                                except Exception as e:
                                    print(f"❌ Image deposit failed for eval id {lngid} ({row.get('INPUT_IMAGE_PATH')}): "
                                          f"{type(e).__name__}: {e}")
                                    print(f"   Fixtures folder: {EVAL_FIXTURES_DIR}. Stopping the run (configuration error, nothing scored).")
                                    cp.f_setservervariable("strtext2sqlevalcurrentprocess", "", "Current process in the Text2SQL evaluation", 0)
                                    sys.exit(1)
                                print(f"  image {row.get('INPUT_IMAGE_PATH')} deposited as {strimageref}")

                            # One API call per (question, lang) pair because ui_language affects the answer field
                            for strquestion, strevallang in arrlangpairs:
                                print(f"  [{strevallang}] {strquestion}")
                                payload = {
                                    "question": strquestion,
                                    "question_hashed": "",
                                    "page": 1,
                                    "rows_per_page": lngrowsperpageeval,
                                    "retrieve_from_cache": False,
                                    "store_to_cache": blnstoretocache,
                                    "llm_model_entity_extraction": strentityextractionmodeleval,
                                    "llm_model_text2sql": strtext2sqlmodeleval,
                                    "llm_model_complex": strcomplexmodeleval,
                                    "llm_model_result_entity": strresultentitymodeleval,
                                    "complex_question_processing": blncomplexquestionprocessing,
                                    "complex_question_already_resolved": False,
                                    "ui_language": strevallang,
                                    "flex_processing": blnflexprocessing,
                                }
                                # Sent only off the default, so a campaign against an API older
                                # than PROVIDER-INDEP-004 sends exactly what it sent before.
                                if EMBEDDING_RUN_MODEL != DEFAULT_EMBEDDING_MODEL:
                                    payload["embedding_model"] = EMBEDDING_RUN_MODEL
                                if blnimagerow:
                                    payload["image_ref"] = strimageref
                                    payload["llm_model_vision"] = VISION_RUN_MODEL
                                    # The recognition cache (T_WC_T2S_VISION_CACHE) is keyed on the
                                    # image and the API version, not the model: a campaign must not
                                    # leave one model's reading there for the live users.
                                    payload["store_to_cache"] = False
                                print(url)
                                print(payload)
                                strdatnow = datetime.now(cp.paris_tz).strftime("%Y-%m-%d %H:%M:%S")
                                if EVAL_API_CALL_DELAY_SECONDS > 0:
                                    print(f"Sleeping {EVAL_API_CALL_DELAY_SECONDS:.1f}s before API call")
                                    time.sleep(EVAL_API_CALL_DELAY_SECONDS)

                                dictcachepasswarm = None
                                if CACHE_PASS_RUN:
                                    # TEXT2SQL-EVAL-007. Warm call: computed fresh and written to the
                                    # cache by the code in service, so the second call reads the row
                                    # this code just wrote (the cache keeps every write and serves the
                                    # latest). Its answer is not stored, only summarised below.
                                    payload["retrieve_from_cache"] = False
                                    payload["store_to_cache"] = True
                                    warm_response, warm_json = post_text2sql(
                                        url, headers, payload, lngid, strevallang, lngapitimeoutseconds,
                                        blnflexprocessing, dictflexstats)
                                    if warm_response is None or warm_json is None or warm_response.status_code >= 400:
                                        print(f"⚠ Cache pass: warm call failed for eval id {lngid} [{strevallang}], question skipped")
                                        continue
                                    dictcachepasswarm = t2s_eval.cache_pass_summary(warm_json)
                                    strcachestop = objcacheguard.observe(warm_json.get("llm_usage"))
                                    if strcachestop:
                                        print(f"STOPPED BY THE PROMPT-CACHE GUARD (PROMPT-CACHING-010) on a warm call: {strcachestop}.")
                                        cp.f_setservervariable("strtext2sqlevalcurrentprocess", "", "Current process in the Text2SQL evaluation", 0)
                                        sys.exit(3)
                                    payload["retrieve_from_cache"] = True
                                    payload["store_to_cache"] = False
                                    print(f"  cache pass: warm call done ({dictcachepasswarm}), asking again with the cache read on")

                                response, response_json = post_text2sql(
                                    url, headers, payload, lngid, strevallang, lngapitimeoutseconds,
                                    blnflexprocessing, dictflexstats)

                                if response is None or response_json is None or (response is not None and response.status_code >= 400):
                                    continue
                                if CACHE_PASS_RUN:
                                    # Kept inside JSON_RESULT so the export and the report read it
                                    # without a join: what the warm call drew, and whether the second
                                    # answer really came from the cache (an open 👎 bypasses it).
                                    dictcachepassserved = t2s_eval.cache_pass_summary(response_json)
                                    response_json["cache_pass"] = {
                                        "warm": dictcachepasswarm,
                                        "cached": dictcachepassserved,
                                        "served_from_cache": bool(response_json.get("cached_exact_question")),
                                    }
                                    if not response_json["cache_pass"]["served_from_cache"]:
                                        print(f"⚠ Cache pass: eval id {lngid} [{strevallang}] was NOT served from the cache"
                                              f" (cache_bypassed_by_feedback={response_json.get('cache_bypassed_by_feedback')})")
                                # TEXT2SQL-EVAL-011: which instance answered, kept in JSON_RESULT (no
                                # column, so no migration) and copied to api_input.instance on export.
                                # The port only, not the host: exports travel further than the .env.
                                response_json["eval_target"] = {
                                    "instance": dictapitarget["instance"],
                                    "port": urlparse(base_url).port,
                                    "source": dictapitarget["source"],
                                }
                                response_text = json.dumps(response_json, ensure_ascii=False)
                                print("FastAPI text2sql response received")
                                print(response_json)
                                # check if the api_version field is equal to strapiversioneval
                                if response_json['api_version'] != strapiversioneval:
                                    print("API version mismatch; queried: ", response_json['api_version'], " expected: ", strapiversioneval)
                                    intconfigerror = True
                                if response_json['llm_model_entity_extraction'] != strentityextractionmodeleval:
                                    print("API llm_model_entity_extraction mismatch; queried: ", response_json['llm_model_entity_extraction'], " expected: ", strentityextractionmodeleval)
                                    intconfigerror = True
                                if response_json['llm_model_text2sql'] != strtext2sqlmodeleval:
                                    print("API llm_model_text2sql mismatch; queried: ", response_json['llm_model_text2sql'], " expected: ", strtext2sqlmodeleval)
                                    intconfigerror = True
                                response_llm_model_complex = response_json.get('llm_model_complex')
                                if response_llm_model_complex is not None and response_llm_model_complex != strcomplexmodeleval:
                                    print("API llm_model_complex mismatch; queried: ", response_llm_model_complex, " expected: ", strcomplexmodeleval)
                                    intconfigerror = True
                                # The two selectors added by FASTAPI-TEXT2SQL-232. Checked with
                                # `.get()` and an empty-string guard, like llm_model_complex above:
                                # an instance predating -232 answers without the keys at all, and a
                                # missing field is a deployment fact, not a configuration error. It
                                # would otherwise abort every run against Green until both colours
                                # carry the change.
                                response_llm_model_result_entity = response_json.get('llm_model_result_entity')
                                if response_llm_model_result_entity and response_llm_model_result_entity != strresultentitymodeleval:
                                    print("API llm_model_result_entity mismatch; queried: ", response_llm_model_result_entity, " expected: ", strresultentitymodeleval)
                                    intconfigerror = True
                                # TEXT2SQL-EVAL-002. An API without the Flex field ignores the request
                                # field and would run the whole campaign at full price, unnoticed.
                                if blnflexprocessing and response_json.get('flex_processing') is not True:
                                    print("API flex_processing mismatch; queried: ", response_json.get('flex_processing', 'field missing'),
                                          " expected: True. Deploy TEXT2SQL-EVAL-002 on the API (restart the colour in service).")
                                    intconfigerror = True
                                # FASTAPI-TEXT2SQL-277. The vision model actually used, and that the
                                # picture was actually read: an API that ignored image_ref would
                                # answer an empty question and the row would score nothing true.
                                if blnimagerow:
                                    if response_json.get('llm_model_vision') != VISION_RUN_MODEL:
                                        print("API llm_model_vision mismatch; queried: ", response_json.get('llm_model_vision', 'field missing'),
                                              " expected: ", VISION_RUN_MODEL)
                                        intconfigerror = True
                                    if response_json.get('error_code') in ("image_gone", "image_missing", "image_ref_invalid"):
                                        print("API could not read the deposited image: ", response_json.get('error_code'))
                                        intconfigerror = True
                                # PROVIDER-INDEP-004. An API that ignored embedding_model would search
                                # with OpenAI and the run would be filed under Gemini. An older API
                                # answers without the field: an error only off the default.
                                response_embedding_model = response_json.get('embedding_model') or DEFAULT_EMBEDDING_MODEL
                                if response_embedding_model != EMBEDDING_RUN_MODEL:
                                    print("API embedding_model mismatch; queried: ", response_json.get('embedding_model', 'field missing'),
                                          " expected: ", EMBEDDING_RUN_MODEL)
                                    intconfigerror = True
                                if intconfigerror:
                                    # We stop now so we do not consume tokens and money because there is a configuration error
                                    exit()
                                # Store one execution row for this (question, lang) pair
                                arrevalexeccouples = {}
                                arrevalexeccouples["ID_T2S_EVALUATION"] = lngid
                                arrevalexeccouples["API_VERSION"] = strapiversionevalformatted
                                arrevalexeccouples["ENTITY_EXTRACTION_MODEL"] = strentityextractionmodeleval
                                arrevalexeccouples["TEXT2SQL_MODEL"] = strtext2sqlmodeleval
                                arrevalexeccouples["COMPLEX_MODEL"] = strcomplexmodeleval
                                arrevalexeccouples["RESULT_ENTITY_MODEL"] = strresultentitymodeleval
                                arrevalexeccouples["ANSWER_SINGLE_VALUE_MODEL"] = stranswersinglevaluemodeleval
                                if blnimagerow:
                                    arrevalexeccouples["VISION_MODEL"] = VISION_RUN_MODEL
                                if CACHE_PASS_RUN:
                                    arrevalexeccouples["CACHE_PASS"] = 1
                                if EMBEDDING_MODEL_COLUMN:
                                    arrevalexeccouples["EMBEDDING_MODEL"] = EMBEDDING_RUN_MODEL
                                arrevalexeccouples["JSON_RESULT"] = response_text
                                arrevalexeccouples["TIM_EXECUTION"] = strdatnow
                                arrevalexeccouples["LANG"] = strevallang
                                # TEXT2SQL-EVAL-002. Written only in Flex mode, so a standard campaign
                                # keeps working where archive/migrate-evaluation-execution-flex-processing.sql
                                # has not run yet; NULL reads as the standard tier.
                                if blnflexprocessing:
                                    dictflexrow = t2s_eval.flex_usage_counts(response_json.get("llm_usage"))
                                    arrevalexeccouples["FLEX_PROCESSING"] = 1
                                    arrevalexeccouples["FLEX_FALLBACK_COUNT"] = dictflexrow["fallbacks"]
                                    dictflexstats["rows"] += 1
                                    for strkey in ("flex_calls", "standard_calls", "retries", "fallbacks"):
                                        dictflexstats[strkey] += dictflexrow[strkey]
                                    if dictflexrow["fallbacks"]:
                                        print(f"⚠ Flex: {dictflexrow['fallbacks']} LLM call(s) of eval id {lngid} [{strevallang}] ran at the standard tier after their Flex attempts failed")
                                strsqltablename = "T_WC_T2S_EVALUATION_EXECUTION"
                                strsqlupdatecondition = f"ID_T2S_EVALUATION = {lngid} AND API_VERSION = '{strapiversionevalformatted}' AND ENTITY_EXTRACTION_MODEL = '{strentityextractionmodeleval}' AND TEXT2SQL_MODEL = '{strtext2sqlmodeleval}' AND COMPLEX_MODEL = '{strcomplexmodeleval}' AND LANG = '{strevallang}' " + late_models_clause(strresultentitymodeleval, stranswersinglevaluemodeleval)
                                cp.f_sqlupdatearray(strsqltablename,arrevalexeccouples,strsqlupdatecondition,1)
                                # PROMPT-CACHING-010. Checked AFTER the row is stored, so nothing
                                # paid for is lost, and BEFORE the next API call, so nothing more
                                # is paid at the wrong price. The rows written so far are kept: a
                                # later launch of the same command resumes from the skip rule.
                                strcachestop = objcacheguard.observe(response_json.get("llm_usage"))
                                if strcachestop:
                                    print("")
                                    print("=" * 78)
                                    print("STOPPED BY THE PROMPT-CACHE GUARD (PROMPT-CACHING-010)")
                                    print(f"  {strcachestop}.")
                                    print(f"  Last evaluation stored: {lngid} [{strevallang}]. Every row written so far is kept;")
                                    print("  relaunching the same command resumes where this run stopped (skip rule).")
                                    print("  A miss on gpt-5.6 and later is a cache WRITE at 1.25x the input price: a run")
                                    print("  in this state measures a cost nobody would pay. Before relaunching, check the")
                                    print("  cache at the same pace with fastapi-text2sql/checks/bench-prompt-cache.py (no output cap).")
                                    print("  To run anyway: --cache-guard-min-hit 0 (CACHE_GUARD_MIN_HIT=0 with text2sql-eval.sh).")
                                    print("=" * 78)
                                    cp.f_setservervariable("strtext2sqlevalcurrentprocess", "", "Current process in the Text2SQL evaluation", 0)
                                    sys.exit(3)
                                # PROVIDER-INDEP-004: same placement, after the row is stored.
                                strreasoningstop = objreasoningguard.observe(response_json)
                                if strreasoningstop:
                                    print("")
                                    print("=" * 78)
                                    print("STOPPED BY THE REASONING GUARD (PROVIDER-INDEP-004)")
                                    print(f"  {strreasoningstop}.")
                                    print(f"  Last evaluation stored: {lngid} [{strevallang}]. Every row written so far is kept;")
                                    print("  relaunching the same command resumes where this run stopped (skip rule).")
                                    print("  The text-to-SQL model is thinking far more than its baseline at low effort")
                                    print("  (median gpt-6-sol 340 tokens and 3.2 s, claude-opus-5-5 540 tokens and 5.4 s):")
                                    print("  check the thinking level the API sends for this model.")
                                    print("  To run anyway: REASONING_GUARD_MAX_TOKENS=0 REASONING_GUARD_MAX_SECONDS=0 with text2sql-eval.sh.")
                                    print("=" * 78)
                                    cp.f_setservervariable("strtext2sqlevalcurrentprocess", "", "Current process in the Text2SQL evaluation", 0)
                                    sys.exit(3)
                        elif intindex == 20:
                            # Processing evaluations results to compute the scoring
                            strassertions_entity_extraction = row.get('ASSERTIONS_ENTITY_EXTRACTION')
                            strassertions_sql_query = row.get('ASSERTIONS_SQL_QUERY')
                            strassertions_query_result = row.get('ASSERTIONS_QUERY_RESULT')
                            #print("ASSERTIONS_ENTITY_EXTRACTION:", strassertions_entity_extraction)

                            response_text = row['JSON_RESULT']
                            response_json = t2s_eval.safe_json_loads(response_text)
                            print("question:", response_json['question'])
                            #print("sql_query:", response_json['sql_query'])
                            """
                            # enum response_json["result"] and display all values in a tabular way
                            for resultrow in response_json["result"]:
                                if isinstance(resultrow, dict):
                                    result_index = resultrow.get("index")
                                    result_data = resultrow.get("data")
                                else:
                                    result_index = None
                                    result_data = resultrow
                                print(f"index={result_index} | {t2s_eval.format_single_line_record(result_data)}")
                            """
                            result_rows = response_json.get("result", [])
                            df_results = pd.DataFrame([
                                (r.get("data") if isinstance(r, dict) else r)
                                for r in result_rows
                            ])
                            if all(isinstance(r, dict) and "index" in r for r in result_rows):
                                df_results.index = [r["index"] for r in result_rows]
                            print(df_results)

                            detailed_results = []
                            detailed_results_string = ""
                            status = "SKIPPED"
                            assertions_result_score = None

                            if strassertions_query_result is not None and str(strassertions_query_result).strip() != "":
                                strassertions_query_result = html.unescape(str(strassertions_query_result).strip())
                                evaluation_result, detailed_results = t2s_eval.evaluate_dataframe_assertions(df_results, strassertions_query_result)
                                status = "PASS ✓" if evaluation_result else "FAIL ✗"
                                assertions_result_score = 1 if evaluation_result else 0
                                # Format detailed results for database storage
                                detailed_results_string = t2s_eval.format_detailed_results_for_db(detailed_results, evaluation_result)
                            else:
                                detailed_results_string = "OVERALL: SKIPPED\nReason: ASSERTIONS_QUERY_RESULT is empty"

                            # === SQL query regex evaluation (ASSERTIONS_SQL_QUERY) ===
                            assertions_sql_query_score = None
                            assertions_sql_query_details_lines = []
                            sql_query_value = (response_json or {}).get("sql_query")
                            sql_query_value = (sql_query_value or "").strip() if isinstance(sql_query_value, str) else ""

                            if strassertions_sql_query is not None and str(strassertions_sql_query).strip() != "":
                                strassertions_sql_query = html.unescape(str(strassertions_sql_query).strip())
                                pattern = str(strassertions_sql_query).strip()
                                if sql_query_value == "":
                                    assertions_sql_query_score = 0
                                    assertions_sql_query_details_lines.append("ASSERTIONS_SQL_QUERY: FAIL")
                                    assertions_sql_query_details_lines.append(f"Regex: {pattern}")
                                    assertions_sql_query_details_lines.append("Reason: sql_query is missing or empty in JSON_RESULT")
                                else:
                                    try:
                                        matched = re.search(pattern, sql_query_value) is not None
                                        assertions_sql_query_score = 1 if matched else 0
                                        assertions_sql_query_details_lines.append(
                                            f"ASSERTIONS_SQL_QUERY: {'PASS' if matched else 'FAIL'}"
                                        )
                                        assertions_sql_query_details_lines.append(f"Regex: {pattern}")
                                        assertions_sql_query_details_lines.append(f"SQL query: {sql_query_value}")
                                    except re.error as e:
                                        assertions_sql_query_score = 0
                                        assertions_sql_query_details_lines.append("ASSERTIONS_SQL_QUERY: FAIL")
                                        assertions_sql_query_details_lines.append(f"Regex: {pattern}")
                                        assertions_sql_query_details_lines.append(f"Regex error: {str(e)}")

                            if assertions_sql_query_score is not None:
                                detailed_results_string = (
                                    detailed_results_string
                                    + "\n\n"
                                    + "\n".join(assertions_sql_query_details_lines)
                                )

                            # === Entity extraction evaluation (ASSERTIONS_ENTITY_EXTRACTION) ===
                            assertions_entity_extraction_score = None
                            assertions_entity_extraction_details_lines = []
                            # GPT-6-007 (2026-10-15): on an escalated row `entity_extraction` is the
                            # extraction of the REWRITTEN question, which the assertion was never
                            # written against (475 and 477 failed on it with the right answer).
                            # Score the first pass when it exists, like QUERY_MODE below.
                            entity_extraction_value = (response_json or {}).get("first_pass_entity_extraction")
                            if not (isinstance(entity_extraction_value, dict) and len(entity_extraction_value) > 0):
                                entity_extraction_value = (response_json or {}).get("entity_extraction")

                            if strassertions_entity_extraction is not None and str(strassertions_entity_extraction).strip() != "":
                                strassertions_entity_extraction = html.unescape(str(strassertions_entity_extraction).strip())
                                if isinstance(entity_extraction_value, dict) and len(entity_extraction_value) > 0:
                                    try:
                                        ee_ok = ee_eval.ee_eval_two_layer(entity_extraction_value, strassertions_entity_extraction)
                                        assertions_entity_extraction_score = 1 if ee_ok else 0
                                        assertions_entity_extraction_details_lines.append(
                                            f"ASSERTIONS_ENTITY_EXTRACTION: {'PASS' if ee_ok else 'FAIL'}"
                                        )
                                    except Exception as e:
                                        assertions_entity_extraction_score = 0
                                        assertions_entity_extraction_details_lines.append("ASSERTIONS_ENTITY_EXTRACTION: FAIL")
                                        assertions_entity_extraction_details_lines.append(f"Error: {str(e)}")
                                else:
                                    # Assertion provided but entity_extraction missing from JSON_RESULT: do not evaluate
                                    assertions_entity_extraction_score = None
                                    assertions_entity_extraction_details_lines.append("ASSERTIONS_ENTITY_EXTRACTION: SKIPPED")
                                    assertions_entity_extraction_details_lines.append("Reason: entity_extraction dict is missing or empty in JSON_RESULT")

                            if len(assertions_entity_extraction_details_lines) > 0:
                                detailed_results_string = (
                                    detailed_results_string
                                    + "\n\n"
                                    + "\n".join(assertions_entity_extraction_details_lines)
                                )
                            
                            # === Vision identification (ASSERTIONS_VISION_IDENTIFICATION, FASTAPI-TEXT2SQL-277) ===
                            # Out of ASSERTIONS_TOTAL_SCORE, like ASSERTIONS_RESULT_SHAPE: the text
                            # campaigns stay comparable, and the image campaigns read this column.
                            assertions_vision_identification_score = None
                            strassertions_vision = row.get('ASSERTIONS_VISION_IDENTIFICATION')
                            if strassertions_vision is not None and str(strassertions_vision).strip() != "":
                                assertions_vision_identification_score, arrvisionlines = t2s_eval.score_vision_identification(
                                    strassertions_vision, response_json)
                                detailed_results_string = detailed_results_string + "\n\n" + "\n".join(arrvisionlines)
                                print("\n".join(arrvisionlines))
                                if assertions_vision_identification_score is not None:
                                    dblvisionscore += assertions_vision_identification_score
                                    lngvisioncount += 1

                            print(f"\n{'='*40}")
                            print(f"Evaluation Result: {status}")
                            print(f"{'='*40}")
                            print(f"\nAssertions on result set: {strassertions_query_result}")
                            print(f"DataFrame shape: {df_results.shape[0]} rows, {df_results.shape[1]} columns")
                            
                            # Display detailed results for each assertion
                            print(f"\n{'='*40}")
                            print("Detailed Results:")
                            print(f"{'='*40}")
                            for i, result in enumerate(detailed_results, 1):
                                status_symbol = "✓" if result["passed"] else "✗"
                                status_text = "PASS" if result["passed"] else "FAIL"
                                print(f"\nAssertion #{i}: {status_symbol} {status_text}")
                                print(f"  Statement: {result.get('assertion', 'N/A')}")
                                print(f"  Message: {result['message']}")
                                if not result["passed"]:
                                    if 'expected' in result:
                                        print(f"  Expected: {result['expected']}")
                                    if 'actual' in result:
                                        print(f"  Actual: {result['actual']}")
                                    if 'error' in result:
                                        print(f"  Error: {result['error']}")
                            print(f"\n{'='*40}\n")
                            # === END NEW EVALUATION SYSTEM ===

                            if assertions_result_score is not None:
                                dblcumulatedscore += assertions_result_score
                                dblevalcount += 1
                            #Store to the database
                            arrevalexeccouples = {}
                            arrevalexeccouples["ID_ROW"] = lngid
                            arrevalexeccouples["ASSERTIONS_SQL_QUERY_SCORE"] = assertions_sql_query_score
                            arrevalexeccouples["ASSERTIONS_ENTITY_EXTRACTION_SCORE"] = assertions_entity_extraction_score
                            arrevalexeccouples["ASSERTIONS_RESULT_SCORE"] = assertions_result_score
                            arrevalexeccouples["ASSERTIONS_VISION_IDENTIFICATION_SCORE"] = assertions_vision_identification_score
                            # Compute total score across available (non-null) assertion scores
                            scores_for_total = []
                            if assertions_result_score is not None:
                                scores_for_total.append(assertions_result_score)
                            if assertions_sql_query_score is not None:
                                scores_for_total.append(assertions_sql_query_score)
                            if assertions_entity_extraction_score is not None:
                                scores_for_total.append(assertions_entity_extraction_score)
                            if len(scores_for_total) > 0:
                                assertions_total_score = 1 if all(s == 1 for s in scores_for_total) else 0
                                arrevalexeccouples["ASSERTIONS_TOTAL_SCORE"] = assertions_total_score
                            # TEXT2SQL-EVAL-008: varchar(2000), an overflow loses the whole UPDATE.
                            arrevalexeccouples["ASSERTIONS_RESULT_DETAILED"] = t2s_eval.fit_detail_for_db(detailed_results_string)
                            def _safe_float(v):
                                """Convert optional timing values to floats while preserving ``None``."""
                                try:
                                    if v is None:
                                        return None
                                    return float(v)
                                except (TypeError, ValueError):
                                    return None

                            arrevalexeccouples["ENTITY_EXTRACTION_PROCESSING_TIME"] = _safe_float(
                                (response_json or {}).get("entity_extraction_processing_time")
                            )
                            arrevalexeccouples["TEXT2SQL_PROCESSING_TIME"] = _safe_float(
                                (response_json or {}).get("text2sql_processing_time")
                            )
                            arrevalexeccouples["EMBEDDINGS_PROCESSING_TIME"] = _safe_float(
                                (response_json or {}).get("embeddings_processing_time")
                            )
                            arrevalexeccouples["QUERY_EXECUTION_TIME"] = _safe_float(
                                (response_json or {}).get("query_execution_time")
                            )
                            arrevalexeccouples["TOTAL_PROCESSING_TIME"] = _safe_float(
                                (response_json or {}).get("total_processing_time")
                            )
                            # Everything the API reports also lives in JSON_RESULT, which is
                            # the whole response body; the six columns below duplicate as many
                            # of those fields so they can be aggregated in SQL without
                            # JSON_EXTRACT, which is what the PHP graphs under lib/ do.
                            # _safe_float returns None on anything unexpected, so a broken
                            # field name here writes NULL in silence: cross-check a column
                            # against its JSON_RESULT counterpart after a campaign.
                            arrevalexeccouples["RESULT_ENTITY_PROCESSING_TIME"] = _safe_float(
                                (response_json or {}).get("result_entity_processing_time")
                            )
                            arrevalexeccouples["EMBEDDINGS_CACHE_SEARCH_TIME"] = _safe_float(
                                (response_json or {}).get("embeddings_cache_search_time")
                            )
                            # How much resolution work was hidden behind the text-to-SQL call
                            # (FASTAPI-TEXT2SQL-201). Already counted inside
                            # EMBEDDINGS_PROCESSING_TIME, so never add the two together.
                            arrevalexeccouples["ENTITY_RESOLUTION_PLANNING_TIME"] = _safe_float(
                                (response_json or {}).get("entity_resolution_planning_time")
                            )
                            # The two resolution-failure signals behind the no-results complex
                            # retry (FASTAPI-TEXT2SQL-156). Stored as columns so a campaign can
                            # be sliced by them without reparsing every JSON_RESULT.
                            _raw_fallback = (response_json or {}).get("entity_raw_fallback_count")
                            arrevalexeccouples["ENTITY_RAW_FALLBACK_COUNT"] = (
                                int(_raw_fallback) if isinstance(_raw_fallback, (int, float)) else None
                            )
                            # Wall clock of the stronger-model simplification call
                            # (FASTAPI-TEXT2SQL-204). Non-zero identifies a retried request more
                            # directly than complex_model_used, and the other timings of such a
                            # request now cover BOTH passes rather than the second one alone.
                            arrevalexeccouples["COMPLEX_QUESTION_PROCESSING_TIME"] = _safe_float(
                                (response_json or {}).get("complex_question_processing_time")
                            )
                            # FASTAPI-TEXT2SQL-257. Le booleen, parce que le chronometre
                            # ci-dessus rate un quart des escalades : mesure du 2026-09-14 sur
                            # la campagne 001.001.018, complex_model_used vrai sur 46 lignes,
                            # COMPLEX_QUESTION_PROCESSING_TIME positif sur 34 seulement. Les 12
                            # manquantes passent par la reponse scalaire directe, qui encaisse
                            # dans son propre chronometre, desormais persiste lui aussi.
                            _complex_used = (response_json or {}).get("complex_model_used")
                            arrevalexeccouples["COMPLEX_MODEL_USED"] = (
                                None if _complex_used is None else (1 if _complex_used else 0)
                            )
                            arrevalexeccouples["ANSWER_SINGLE_VALUE_PROCESSING_TIME"] = _safe_float(
                                (response_json or {}).get("answer_single_value_processing_time")
                            )
                            arrevalexeccouples["VISION_IDENTIFICATION_PROCESSING_TIME"] = _safe_float(
                                (response_json or {}).get("vision_identification_processing_time")
                            )
                            # Le mode declare est copie sur l'execution, pas seulement lu :
                            # requalifier une evaluation plus tard ne doit pas reecrire le sens
                            # des campagnes deja jouees.
                            _declared_mode = (row.get("RESOLUTION_MODE") or "").strip().lower()
                            arrevalexeccouples["RESOLUTION_MODE"] = _declared_mode or None
                            # Respecte ou non. Volontairement HORS de ASSERTIONS_TOTAL_SCORE :
                            # ce score sert a comparer une campagne a la precedente, et y
                            # injecter un nouveau motif d'echec rendrait 1.1.19 incomparable
                            # a 1.1.18. Deux mesures, deux lectures, aucune contamination.
                            _escalated = bool(_complex_used)
                            if _declared_mode == "standard":
                                _mode_ok = 0 if _escalated else 1
                            elif _declared_mode == "complex":
                                _mode_ok = 1 if _escalated else 0
                            else:
                                _mode_ok = None
                            arrevalexeccouples["RESOLUTION_MODE_RESPECTED"] = _mode_ok
                            _mode_key = _declared_mode or "any (non declare)"
                            _bucket = arrresolutionmodestats.setdefault(
                                _mode_key, {"lignes": 0, "escalades": 0, "manques": 0}
                            )
                            _bucket["lignes"] += 1
                            _bucket["escalades"] += 1 if _escalated else 0
                            _bucket["manques"] += 1 if _mode_ok == 0 else 0
                            if _mode_ok == 0:
                                if _declared_mode == "standard":
                                    print(f"  MODE: evaluation {lngid} declaree standard mais resolue par l escalade "
                                          f"(regression du chemin normal, score assertions inchange)")
                                else:
                                    print(f"  MODE: evaluation {lngid} declaree complex mais resolue sans escalade "
                                          f"(assertion trop molle, ou question plus facile que prevu)")
                            # How far the weakest ACCEPTED match sat from the value sought
                            # (FASTAPI-TEXT2SQL-206). Distance is a dissimilarity, ratio a
                            # similarity on 100, so the two "worst" run in opposite directions.
                            # NULL means no entity of the request went through a scored resolver,
                            # which _safe_float already yields on a missing field.
                            arrevalexeccouples["ENTITY_MATCH_WORST_DISTANCE"] = _safe_float(
                                (response_json or {}).get("entity_match_worst_distance")
                            )
                            arrevalexeccouples["ENTITY_MATCH_WORST_FUZZ_RATIO"] = _safe_float(
                                (response_json or {}).get("entity_match_worst_fuzz_ratio")
                            )
                            _nothing_extracted = (response_json or {}).get("no_entity_extracted")
                            arrevalexeccouples["NO_ENTITY_EXTRACTED"] = (
                                (1 if _nothing_extracted else 0) if _nothing_extracted is not None else None
                            )
                            # FASTAPI-TEXT2SQL-271. La cause de l'escalade, pas seulement son
                            # existence. COMPLEX_MODEL_USED dit qu'une ligne a bascule sur le
                            # modele fort ; ces deux colonnes disent pourquoi, sans rouvrir
                            # JSON_RESULT. Trancher une campagne sur la cause etait jusqu'ici
                            # impossible en SQL : les trois motifs de -253/-254 arrivaient melanges.
                            #
                            # FIRST_PASS_FAILURE_CODE est le miroir exact du champ de reponse,
                            # sans calcul : vide sans reprise, et vide AVEC COMPLEX_MODEL_USED = 1
                            # sur le seul chemin qui escalade sans passer par la reprise, la
                            # reponse scalaire directe (main.py, branche can_answer_zero_count).
                            # Cette combinaison se lit donc comme une cause a part entiere.
                            _first_pass_failure_code = (response_json or {}).get("first_pass_failure_code")
                            arrevalexeccouples["FIRST_PASS_FAILURE_CODE"] = (
                                _first_pass_failure_code.strip() or None
                                if isinstance(_first_pass_failure_code, str) else None
                            )
                            # QUERY_MODE vient de la PREMIERE passe quand elle existe
                            # (FASTAPI-TEXT2SQL-256) : sur une reprise, `entity_extraction` porte
                            # l'extraction INTERNE de la question reecrite, qui lit presque
                            # toujours named_entity_query et masque donc le classement qui a
                            # provoque le routage. Mesure du 2026-09-17 sur les 505 logs locaux :
                            # 30 reprises classees descriptive_identification en premiere passe,
                            # dont 27 affichent named_entity_query dans `entity_extraction` et 3
                            # rien du tout. Lire le mauvais champ inverserait la conclusion.
                            _first_pass_ee = (response_json or {}).get("first_pass_entity_extraction")
                            _current_ee = (response_json or {}).get("entity_extraction")
                            _query_mode = None
                            for _candidate in (_first_pass_ee, _current_ee):
                                if isinstance(_candidate, dict) and isinstance(_candidate.get("query_mode"), str):
                                    _query_mode = _candidate["query_mode"].strip() or None
                                    if _query_mode is not None:
                                        break
                            arrevalexeccouples["QUERY_MODE"] = _query_mode

                            # FASTAPI-TEXT2SQL-296. Request totals of the per-task `llm_usage`
                            # block; the split per task stays in JSON_RESULT. NULL, never 0, when
                            # the block is absent: those rows were not measured.
                            _llm_usage = (response_json or {}).get("llm_usage")
                            _token_columns = {
                                "LLM_PROMPT_TOKENS": "prompt_tokens",
                                "LLM_CACHED_TOKENS": "cached_tokens",
                                "LLM_COMPLETION_TOKENS": "completion_tokens",
                                "LLM_REASONING_TOKENS": "reasoning_tokens",
                            }
                            if isinstance(_llm_usage, dict) and _llm_usage:
                                lng_llm_usage_rows += 1
                                for _column, _key in _token_columns.items():
                                    arrevalexeccouples[_column] = sum(
                                        int((_entry or {}).get(_key) or 0)
                                        for _entry in _llm_usage.values() if isinstance(_entry, dict)
                                    )
                                for _task, _entry in _llm_usage.items():
                                    if not isinstance(_entry, dict):
                                        continue
                                    _agg = arrllmusagestats.setdefault(_task, {
                                        "models": set(), "calls": 0, "prompt_tokens": 0,
                                        "cached_tokens": 0, "completion_tokens": 0, "reasoning_tokens": 0,
                                        "cache_write_tokens": 0,
                                    })
                                    _agg["models"].add(str(_entry.get("model") or "?"))
                                    for _key in ("calls", "prompt_tokens", "cached_tokens",
                                                 "completion_tokens", "reasoning_tokens",
                                                 "cache_write_tokens"):
                                        _agg[_key] += int(_entry.get(_key) or 0)
                                    _agg["cost_usd"] = _agg.get("cost_usd", 0.0) + float(_entry.get("cost_usd") or 0.0)
                            else:
                                lng_llm_usage_missing += 1
                                for _column in _token_columns:
                                    arrevalexeccouples[_column] = None
                            # FASTAPI-TEXT2SQL-337. The request's cost summary and embeddings.
                            _llm_cost = (response_json or {}).get("llm_cost")
                            if isinstance(_llm_cost, dict):
                                dictcoststats["rows"] += 1
                                for _key in ("total_usd", "llm_usd", "embeddings_usd"):
                                    dictcoststats[_key] += float(_llm_cost.get(_key) or 0.0)
                                dictcoststats["unpriced"].update(_llm_cost.get("unpriced_models") or [])
                                _embedding_usage = (response_json or {}).get("embedding_usage") or {}
                                dictcoststats["embedding_calls"] += int(_embedding_usage.get("calls") or 0)
                                dictcoststats["embedding_tokens"] += int(_embedding_usage.get("prompt_tokens") or 0)

                            if arrevalexeccouples["ENTITY_EXTRACTION_PROCESSING_TIME"] is not None:
                                dbl_entity_extraction_processing_time_sum += arrevalexeccouples["ENTITY_EXTRACTION_PROCESSING_TIME"]
                                lng_entity_extraction_processing_time_count += 1
                            if arrevalexeccouples["TEXT2SQL_PROCESSING_TIME"] is not None:
                                dbl_text2sql_processing_time_sum += arrevalexeccouples["TEXT2SQL_PROCESSING_TIME"]
                                lng_text2sql_processing_time_count += 1
                            if arrevalexeccouples["EMBEDDINGS_PROCESSING_TIME"] is not None:
                                dbl_embeddings_processing_time_sum += arrevalexeccouples["EMBEDDINGS_PROCESSING_TIME"]
                                lng_embeddings_processing_time_count += 1
                            if arrevalexeccouples["QUERY_EXECUTION_TIME"] is not None:
                                dbl_query_execution_time_sum += arrevalexeccouples["QUERY_EXECUTION_TIME"]
                                lng_query_execution_time_count += 1
                            if arrevalexeccouples["TOTAL_PROCESSING_TIME"] is not None:
                                dbl_total_processing_time_sum += arrevalexeccouples["TOTAL_PROCESSING_TIME"]
                                lng_total_processing_time_count += 1
                            #print("\nArrmoviecouples:")
                            #print(arrevalexeccouples)
                            #time.sleep(5)
                            strsqltablename = "T_WC_T2S_EVALUATION_EXECUTION"
                            strsqlupdatecondition = f"ID_ROW = {lngid} "
                            cp.f_sqlupdatearray(strsqltablename,arrevalexeccouples,strsqlupdatecondition,1)
                            print("*" * 40)
                        elif intindex == 30:
                            # Export evaluation category to JSON: evalcatid_englishDescription.json
                            strdescription = html.unescape((row.get('DESCRIPTION') or "").strip())
                            strdescription_fr = html.unescape((row.get('DESCRIPTION_FR') or "").strip())
                            slug = slug_for_filename(strdescription)
                            filename = f"{lngid}_{slug}.json"
                            output_dir = ensure_export_dir("evaluation_category")
                            if output_dir is None:
                                lng_export_errors += 1
                            else:
                                payload = {
                                    "evaluation_category_id": lngid,
                                    "description": strdescription or None,
                                    "description_fr": strdescription_fr or None,
                                    "lang": row.get('LANG'),
                                    "id_parent": row.get('ID_PARENT'),
                                    "comment": (row.get('LONG_DESC') or "").strip() or None,
                                    "keywords": (row.get('MOT_CLE') or "").strip() or None,
                                    "keywords_auto": (row.get('MOT_CLE_AUTO') or "").strip() or None,
                                    "display_order": row.get('DISPLAY_ORDER'),
                                    "dat_creat": row.get('DAT_CREAT'),
                                    "tim_updated": row.get('TIM_UPDATED'),
                                }
                                add_extra_columns(payload, row, (
                                    "id", "ID_T2S_EVALUATION_CATEGORY", "DESCRIPTION", "DESCRIPTION_FR",
                                    "LANG", "ID_PARENT", "LONG_DESC", "MOT_CLE", "MOT_CLE_AUTO",
                                    "DISPLAY_ORDER", "DAT_CREAT", "TIM_UPDATED",
                                ))
                                outcome = write_json_if_changed(output_dir, filename, payload)
                                if outcome == "wrote":
                                    lng_export_wrote += 1
                                elif outcome == "skipped":
                                    lng_export_skipped += 1
                                else:
                                    lng_export_errors += 1
                        elif intindex == 31:
                            # Export evaluation to JSON: evalid_evalcatid_englishDescription.json
                            strquestion_en = html.unescape((row.get('QUESTION') or "").strip())
                            strquestion_fr = html.unescape((row.get('QUESTION_FR') or "").strip())
                            evalcatid = row.get('ID_T2S_EVALUATION_CATEGORY')
                            slug_source = strquestion_en or strquestion_fr
                            slug = slug_for_filename(slug_source)
                            evalcatid_part = str(evalcatid) if evalcatid is not None else "0"
                            filename = f"{lngid}_{evalcatid_part}_{slug}.json"
                            output_dir = ensure_export_dir("evaluation")
                            if output_dir is None:
                                lng_export_errors += 1
                            else:
                                payload = {
                                    "evaluation_id": lngid,
                                    "evaluation_category_id": evalcatid,
                                    "question_en": strquestion_en or None,
                                    "question_fr": strquestion_fr or None,
                                    "translation_note": QUESTION_TRANSLATION_NOTE,
                                    "assertions": {
                                        "entity_extraction": (row.get('ASSERTIONS_ENTITY_EXTRACTION') or "").strip() or None,
                                        "sql_query": (row.get('ASSERTIONS_SQL_QUERY') or "").strip() or None,
                                        "query_result": (row.get('ASSERTIONS_QUERY_RESULT') or "").strip() or None,
                                        # FASTAPI-TEXT2SQL-349: the result-shape assertion
                                        # (result_kind / representation / unit). Checked
                                        # out of score by check-result-shape.py, never by
                                        # the campaign scorer. Null until the column is
                                        # populated, so older banks export as before.
                                        "result_shape": (row.get('ASSERTIONS_RESULT_SHAPE') or "").strip() or None,
                                    },
                                    # Not a scored assertion but the SELECT that regenerates one:
                                    # tmdb-movie-preprocess (process 70) re-runs it and rewrites
                                    # ASSERTIONS_QUERY_RESULT as "<ID_COL> IN (...)", stamping
                                    # ASSERTION_REFRESH_LAST. Kept beside the assertions rather
                                    # than inside them, because it is a generator, not a check.
                                    "assertion_refresh_sql": (row.get('ASSERTION_REFRESH_SQL') or "").strip() or None,
                                    "assertion_refresh_last": row.get('ASSERTION_REFRESH_LAST'),
                                    "comment": (row.get('LONG_DESC') or "").strip() or None,
                                    "keywords": (row.get('MOT_CLE') or "").strip() or None,
                                    "keywords_auto": (row.get('MOT_CLE_AUTO') or "").strip() or None,
                                    "is_eval": row.get('IS_EVAL'),
                                    "is_sample": row.get('IS_SAMPLE'),
                                    "display_order": row.get('DISPLAY_ORDER'),
                                    "dat_creat": row.get('DAT_CREAT'),
                                    "tim_updated": row.get('TIM_UPDATED'),
                                }
                                add_extra_columns(payload, row, (
                                    "id", "ID_T2S_EVALUATION", "ID_T2S_EVALUATION_CATEGORY",
                                    "QUESTION", "QUESTION_FR",
                                    "ASSERTIONS_ENTITY_EXTRACTION", "ASSERTIONS_SQL_QUERY",
                                    "ASSERTIONS_QUERY_RESULT", "ASSERTIONS_RESULT_SHAPE",
                                    "ASSERTION_REFRESH_SQL", "ASSERTION_REFRESH_LAST",
                                    "LONG_DESC", "MOT_CLE", "MOT_CLE_AUTO", "IS_EVAL", "IS_SAMPLE",
                                    "DISPLAY_ORDER", "DAT_CREAT", "TIM_UPDATED",
                                ))
                                outcome = write_json_if_changed(output_dir, filename, payload)
                                if outcome == "wrote":
                                    lng_export_wrote += 1
                                elif outcome == "skipped":
                                    lng_export_skipped += 1
                                else:
                                    lng_export_errors += 1
                        elif intindex == 32:
                            # Export execution row to JSON:
                            # YYYYMMDD_evalid_maj.min.rel_lang_eemodel_t2smodel_complexmodel.json
                            eval_id = row.get('ID_T2S_EVALUATION')
                            api_version_formatted = row.get('API_VERSION') or strapiversionevalformatted
                            row_lang = row.get('LANG') or ""
                            ee_model = row.get('ENTITY_EXTRACTION_MODEL') or ""
                            t2s_model = row.get('TEXT2SQL_MODEL') or ""
                            complex_model = row.get('COMPLEX_MODEL') or ""
                            tim_execution = row.get('TIM_EXECUTION')
                            if isinstance(tim_execution, (datetime, date)):
                                date_str = tim_execution.strftime("%Y%m%d")
                            else:
                                dat_creat = row.get('DAT_CREAT')
                                if isinstance(dat_creat, (datetime, date)):
                                    date_str = dat_creat.strftime("%Y%m%d")
                                else:
                                    date_str = datetime.now(cp.paris_tz).strftime("%Y%m%d")

                            ee_slug = slug_for_filename(ee_model, max_len=40)
                            t2s_slug = slug_for_filename(t2s_model, max_len=40)
                            complex_slug = slug_for_filename(complex_model, max_len=40)

                            row_result_entity_model = row.get('RESULT_ENTITY_MODEL')
                            row_answer_single_value_model = row.get('ANSWER_SINGLE_VALUE_MODEL')
                            late_suffix = late_models_suffix(row_result_entity_model, row_answer_single_value_model,
                                                             row.get('VISION_MODEL'), row.get('CACHE_PASS'),
                                                             row.get('EMBEDDING_MODEL'))
                            run_subfolder = (
                                f"{api_version_formatted}_{row_lang}_"
                                f"{ee_slug}_{t2s_slug}_{complex_slug}{late_suffix}"
                            )
                            filename = (
                                f"{date_str}_{eval_id}_{api_version_formatted}_{row_lang}_"
                                f"{ee_slug}_{t2s_slug}_{complex_slug}{late_suffix}.json"
                            )
                            output_dir = ensure_export_dir(
                                os.path.join("evaluation_execution", run_subfolder)
                            )
                            if output_dir is None:
                                lng_export_errors += 1
                            else:
                                json_result_text = row.get('JSON_RESULT') or ""
                                api_output = None
                                if json_result_text:
                                    try:
                                        api_output = t2s_eval.safe_json_loads(json_result_text)
                                    except Exception as e:
                                        print(f"⚠ Cannot parse JSON_RESULT for execution row {lngid}: {e}")
                                        api_output = {"_parse_error": str(e), "_raw_truncated": json_result_text[:500]}

                                # Backfill complex_model_used for evaluations run before the API
                                # exposed this flag (e.g. 1.1.15). Detect from messages: every
                                # complex-retry path emits a message containing "stronger model".
                                if isinstance(api_output, dict) and api_output.get("complex_model_used") is None:
                                    derived_used = False
                                    for msg in (api_output.get("messages") or []):
                                        msg_text = (msg or {}).get("text") if isinstance(msg, dict) else None
                                        if isinstance(msg_text, str) and "stronger model" in msg_text.lower():
                                            derived_used = True
                                            break
                                    api_output["complex_model_used"] = derived_used
                                payload = {
                                    "evaluation_id": eval_id,
                                    "execution_row_id": lngid,
                                    "language": row_lang,
                                    "api_input": {
                                        "api_version": api_version_formatted,
                                        "entity_extraction_model": ee_model,
                                        "text2sql_model": t2s_model,
                                        "complex_model": complex_model,
                                        # FASTAPI-TEXT2SQL-234. Read from the execution row, never
                                        # from this run's command line: a re-export must not label
                                        # an older row with today's setting. None means the row was
                                        # written before the column existed, not "gpt-4o";
                                        # `api_output.llm_model_*` tells what the API actually used.
                                        "result_entity_model": row_result_entity_model,
                                        "answer_single_value_model": row_answer_single_value_model,
                                        "ui_language": row_lang,
                                        # TEXT2SQL-EVAL-002. From the row too; NULL (column absent
                                        # or written before Flex existed) means the standard tier.
                                        # The tier served per task is in api_output.llm_usage.
                                        "flex_processing": bool(row.get('FLEX_PROCESSING')),
                                        "flex_fallback_count": row.get('FLEX_FALLBACK_COUNT'),
                                        # PROVIDER-INDEP-004. From the row as well: NULL is the
                                        # OpenAI embeddings model (rows before the column).
                                        "vision_model": row.get('VISION_MODEL'),
                                        "embedding_model": row.get('EMBEDDING_MODEL') or DEFAULT_EMBEDDING_MODEL,
                                        # TEXT2SQL-EVAL-011. From JSON_RESULT.eval_target; None for
                                        # rows written before 2026-12-17 (the instance went unrecorded).
                                        "instance": ((api_output or {}).get("eval_target") or {}).get("instance")
                                                    if isinstance(api_output, dict) else None,
                                    },
                                    "api_output": api_output,
                                    "scoring": {
                                        "assertions_entity_extraction_score": row.get('ASSERTIONS_ENTITY_EXTRACTION_SCORE'),
                                        "assertions_sql_query_score": row.get('ASSERTIONS_SQL_QUERY_SCORE'),
                                        "assertions_result_score": row.get('ASSERTIONS_RESULT_SCORE'),
                                        "assertions_total_score": row.get('ASSERTIONS_TOTAL_SCORE'),
                                        "assertions_result_detailed": row.get('ASSERTIONS_RESULT_DETAILED'),
                                    },
                                    # Mirrors the dedicated columns, NOT JSON_RESULT: this block is a
                                    # hand-kept list, so a new column reaches the export only by being
                                    # added here. It stayed at five entries while six columns were
                                    # added, which is why 1.1.18 exports show a five-step pipeline.
                                    # Readers all fetch by key, none iterate, so adding keys is safe.
                                    "timings": {
                                        "entity_extraction_processing_time": row.get('ENTITY_EXTRACTION_PROCESSING_TIME'),
                                        "text2sql_processing_time": row.get('TEXT2SQL_PROCESSING_TIME'),
                                        "embeddings_processing_time": row.get('EMBEDDINGS_PROCESSING_TIME'),
                                        "query_execution_time": row.get('QUERY_EXECUTION_TIME'),
                                        "total_processing_time": row.get('TOTAL_PROCESSING_TIME'),
                                        "result_entity_processing_time": row.get('RESULT_ENTITY_PROCESSING_TIME'),
                                        "embeddings_cache_search_time": row.get('EMBEDDINGS_CACHE_SEARCH_TIME'),
                                        # Already counted inside embeddings_processing_time
                                        # (FASTAPI-TEXT2SQL-201): never add the two together.
                                        "entity_resolution_planning_time": row.get('ENTITY_RESOLUTION_PLANNING_TIME'),
                                        # Non-zero identifies a request retried by the stronger model
                                        # (FASTAPI-TEXT2SQL-204), whose other timings then cover BOTH
                                        # passes rather than the second one alone.
                                        "complex_question_processing_time": row.get('COMPLEX_QUESTION_PROCESSING_TIME'),
                                        "complex_model_used": row.get('COMPLEX_MODEL_USED'),
                                        "answer_single_value_processing_time": row.get('ANSWER_SINGLE_VALUE_PROCESSING_TIME'),
                                        "resolution_mode": row.get('RESOLUTION_MODE'),
                                        "resolution_mode_respected": row.get('RESOLUTION_MODE_RESPECTED'),
                                        # Several keys here are not durations: complex_model_used,
                                        # resolution_mode, resolution_mode_respected above, and the
                                        # four below. They sit in this block because it is the
                                        # structured mirror of the DEDICATED COLUMNS, not a list of
                                        # timings, and splitting it would break every reader. The
                                        # 1/0 ones are stored as 1/0 and export as 1/0; api_output
                                        # carries the real booleans.
                                        "entity_raw_fallback_count": row.get('ENTITY_RAW_FALLBACK_COUNT'),
                                        "no_entity_extracted": row.get('NO_ENTITY_EXTRACTED'),
                                        "entity_match_worst_distance": row.get('ENTITY_MATCH_WORST_DISTANCE'),
                                        "entity_match_worst_fuzz_ratio": row.get('ENTITY_MATCH_WORST_FUZZ_RATIO'),
                                        # FASTAPI-TEXT2SQL-296, request totals; the per-task split
                                        # is api_output.llm_usage. None = not measured, not zero.
                                        "llm_prompt_tokens": row.get('LLM_PROMPT_TOKENS'),
                                        "llm_cached_tokens": row.get('LLM_CACHED_TOKENS'),
                                        "llm_completion_tokens": row.get('LLM_COMPLETION_TOKENS'),
                                        "llm_reasoning_tokens": row.get('LLM_REASONING_TOKENS'),
                                    },
                                    "tim_execution": tim_execution,
                                    "tim_updated": row.get('TIM_UPDATED'),
                                }
                                outcome = write_json_if_changed(output_dir, filename, payload)
                                if outcome == "wrote":
                                    lng_export_wrote += 1
                                elif outcome == "skipped":
                                    lng_export_skipped += 1
                                else:
                                    lng_export_errors += 1

                        lngcount += 1
                        cp.f_setservervariable("strtext2sqlevalprocess"+str(intindex)+strdescvarname+"count",str(lngcount),"Count of rows processed for process "+str(intindex)+" : "+strdesc+"",0)
                        strnow = datetime.now(cp.paris_tz).strftime("%Y-%m-%d %H:%M:%S")
                        cp.f_setservervariable("strtext2sqlevaldatetime",strnow,"Date and time of the last crawled record using the TMDb API",0)
                if intindex in (30, 31, 32):
                    print(
                        f"Export summary (process {intindex}): "
                        f"wrote={lng_export_wrote}, skipped={lng_export_skipped}, errors={lng_export_errors}"
                    )
                print("------------------------------------------")
            print("------------------------------------------")
            strcurrentprocess = ""
            cp.f_setservervariable("strtext2sqlevalcurrentprocess",strcurrentprocess,"Current process in the Text2SQL evaluation",0)
            strnow = datetime.now(cp.paris_tz).strftime("%Y-%m-%d %H:%M:%S")
            cp.f_setservervariable("strtext2sqlevalenddatetime",strnow,"Date and time of the Text2SQL evaluation ending",0)
            # Calculate total runtime and convert to readable format
            end_time = time.time()
            strtotalruntime = int(end_time - start_time)  # Total runtime in seconds
            cp.f_setservervariable("strtext2sqlevaltotalruntimeseconds",str(strtotalruntime),strtotalruntimedesc,0)
            readable_duration = cp.convert_seconds_to_duration(strtotalruntime)
            cp.f_setservervariable("strtext2sqlevaltotalruntime",readable_duration,strtotalruntimedesc,0)
            print(f"Total runtime: {strtotalruntime} seconds ({readable_duration})")
            # TEXT2SQL-EVAL-002: what Flex did over the rows this run wrote (phase 11).
            print(f"OpenAI Flex processing: {'ON' if blnflexprocessing else 'off'}")
            if blnflexprocessing:
                print(f"  Rows written in Flex   : {dictflexstats['rows']}")
                print(f"  LLM calls served Flex  : {dictflexstats['flex_calls']} (half price)")
                print(f"  LLM calls at standard  : {dictflexstats['standard_calls']} "
                      f"(of which {dictflexstats['fallbacks']} fallbacks after failed Flex attempts, full price)")
                print(f"  Flex retries in the API: {dictflexstats['retries']}")
                print(f"  Questions resent after a timeout: {dictflexstats['timeout_retries']}")
                print("  Latencies of this run do not compare with standard runs; scores and tokens do.")

            # FASTAPI-TEXT2SQL-301: head-to-head on the subset, baseline against this run, on the
            # same (id, language) pairs. The global score below covers only the subset, so it
            # cannot be read alone; this is the number to read. Scores are the ones stored: to
            # compare both runs on today's assertions, run the baseline configuration with the
            # same --subset first (rescore-only, it calls nothing) and this one after.
            if _cli_args.subset == "escalated" and 20 in arrprocessscope and arrsubsetids:
                strh2hcols = ("SELECT ID_T2S_EVALUATION, LANG, ASSERTIONS_TOTAL_SCORE, COMPLEX_MODEL_USED, "
                              "TOTAL_PROCESSING_TIME, COMPLEX_QUESTION_PROCESSING_TIME "
                              "FROM T_WC_T2S_EVALUATION_EXECUTION x WHERE x.DELETED = 0 "
                              "AND x.API_VERSION = %s AND x.ENTITY_EXTRACTION_MODEL = %s AND x.TEXT2SQL_MODEL = %s "
                              "AND x.COMPLEX_MODEL = %s "
                              + late_models_clause(strresultentitymodeleval, stranswersinglevaluemodeleval, "x.")
                              + f"AND x.LANG IN ({', '.join(['%s'] * len(arrsubsetlangs))}) "
                              + t2s_eval.ids_in_clause("x.ID_T2S_EVALUATION", arrsubsetids))
                arrh2hrows = {}
                for strside, strcx in (("baseline", strsubsetbaselinecomplexmodel), ("challenger", strcomplexmodeleval)):
                    cursor.execute(strh2hcols, (t2s_eval.format_api_version(strapiversioneval), strentityextractionmodeleval,
                                                strtext2sqlmodeleval, strcx, *arrsubsetlangs))
                    arrh2hrows[strside] = cursor.fetchall()
                h2h = t2s_eval.head_to_head(arrh2hrows["baseline"], arrh2hrows["challenger"])
                def _fmt_keys(keys):
                    return ", ".join(f"{i} {l}" for i, l in keys) or "none"
                def _fmt_time(values):
                    m = t2s_eval.median(values)
                    return "n/a" if m is None else f"{m:.1f} s"
                n = len(h2h["compared"])
                print("==========================================")
                print(f"Head-to-head on the escalated subset (FASTAPI-TEXT2SQL-301), language {strlanguage}")
                print(f"  baseline   complex={strsubsetbaselinecomplexmodel}   challenger complex={strcomplexmodeleval}")
                print(f"  common to ee={strentityextractionmodeleval}, t2s={strtext2sqlmodeleval}, version {strapiversioneval}")
                print("==========================================")
                print(f"  Compared (both runs scored and escalated): {n}")
                if n:
                    print(f"  Pass: baseline {h2h['baseline_pass']}/{n} ({h2h['baseline_pass'] / n:.1%}), "
                          f"challenger {h2h['challenger_pass']}/{n} ({h2h['challenger_pass'] / n:.1%}), "
                          f"net {len(h2h['won']) - len(h2h['lost']):+d}")
                print(f"  Won by the challenger ({len(h2h['won'])}): {_fmt_keys(h2h['won'])}")
                print(f"  Lost by the challenger ({len(h2h['lost'])}): {_fmt_keys(h2h['lost'])}")
                print(f"  Median total time: baseline {_fmt_time(h2h['baseline_total_time'])}, challenger {_fmt_time(h2h['challenger_total_time'])}")
                print(f"  Median entity identification step time: baseline {_fmt_time(h2h['baseline_complex_time'])}, challenger {_fmt_time(h2h['challenger_complex_time'])}")
                print("  Out of the comparison, counted apart:")
                print(f"    not escalated in the baseline ({len(h2h['not_escalated_baseline'])}): {_fmt_keys(h2h['not_escalated_baseline'])}")
                print(f"    not escalated in the challenger ({len(h2h['not_escalated_challenger'])}): {_fmt_keys(h2h['not_escalated_challenger'])}")
                print(f"    not scored on one side ({len(h2h['unscored'])}): {_fmt_keys(h2h['unscored'])}")
                print(f"    run by the baseline only ({len(h2h['only_baseline'])}), by the challenger only ({len(h2h['only_challenger'])})")
                print("  The escalation is not forced: a question escalates or not by the first pass, as in")
                print("  production. A large 'not escalated' count means the first pass itself moved.")

            # Global-score summary — printed last so it stays at the bottom of the
            # script output regardless of which processes ran in arrprocessscope.
            # Gated on dblevalcount > 0: skipped silently when process 20 was not
            # in scope or had no scored rows.
            if dblevalcount > 0:
                dblglobalscore = dblcumulatedscore / dblevalcount
                print("==========================================")
                print("Global score summary")
                print("==========================================")
                print(f"FastAPI Text2SQL API version: {strapiversioneval}")
                print(f"Entity extraction model: {strentityextractionmodeleval}")
                print(f"Text2SQL model: {strtext2sqlmodeleval}")
                print(f"Entity identification model: {strcomplexmodeleval}")
                print(f"Language: {strlanguage}")
                if arrsubsetids is not None:
                    print(f"Subset (-301): {strsubsetdesc}. The global score below covers ONLY this subset.")
                print(f"Store to cache: {blnstoretocache}")
                print(f"Entity identification (escalation allowed): {blncomplexquestionprocessing}")
                print(f"OpenAI Flex processing (TEXT2SQL-EVAL-002): {blnflexprocessing}"
                      + (" (timings below are Flex timings)" if blnflexprocessing else ""))
                if arrresolutionmodestats:
                    print("Escalation by declared resolution mode (FASTAPI-TEXT2SQL-257):")
                    for _mode in sorted(arrresolutionmodestats, key=lambda m: -arrresolutionmodestats[m]["lignes"]):
                        _b = arrresolutionmodestats[_mode]
                        _rate = 100.0 * _b["escalades"] / _b["lignes"] if _b["lignes"] else 0.0
                        _tail = f", {_b['manques']} mode(s) not respected" if _b["manques"] else ""
                        print(f"  {_mode:22s} {_b['lignes']:5d} rows, {_b['escalades']:4d} escalated ({_rate:5.1f} %){_tail}")
                    print("  standard should tend to 0 %, complex to 100 %. A mode not respected does NOT")
                    print("  lower the assertion score: it is reported on its own so campaigns stay comparable.")
                if lng_llm_usage_rows or lng_llm_usage_missing:
                    print(f"Tokens per task (FASTAPI-TEXT2SQL-296), {lng_llm_usage_rows} rows measured, "
                          f"{lng_llm_usage_missing} without llm_usage (written before the API returned it):")
                    print(f"  {'task':22s} {'model':16s} {'calls':>6s} {'uncached in':>12s} {'cached in':>12s} "
                          f"{'visible out':>12s} {'reasoning':>10s} {'cache write':>12s}")
                    for _task in sorted(arrllmusagestats, key=lambda t: -arrllmusagestats[t]["prompt_tokens"]):
                        _a = arrllmusagestats[_task]
                        print(f"  {_task:22s} {','.join(sorted(_a['models'])):16s} {_a['calls']:6d} "
                              f"{_a['prompt_tokens'] - _a['cached_tokens']:12d} {_a['cached_tokens']:12d} "
                              f"{_a['completion_tokens'] - _a['reasoning_tokens']:12d} {_a['reasoning_tokens']:10d} "
                              f"{_a['cache_write_tokens']:12d}")
                    print("  Cache writes are part of 'uncached in', billed 1.25x on gpt-5.6 and later (PROMPT-CACHING-010).")
                    print("  Reasoning tokens are billed at the output price. A retried request counts the")
                    print("  calls of both passes.")
                if dictcoststats["rows"]:
                    # FASTAPI-TEXT2SQL-337. List-price estimate made by the API (llm_costs.py);
                    # the invoice stays the reference. Flex calls are already at half price.
                    _n = dictcoststats["rows"]
                    print(f"Cost at list prices (FASTAPI-TEXT2SQL-337), {_n} rows priced:")
                    for _task in sorted(arrllmusagestats, key=lambda t: -arrllmusagestats[t].get("cost_usd", 0.0)):
                        _a = arrllmusagestats[_task]
                        print(f"  {_task:22s} {','.join(sorted(_a['models'])):16s} ${_a.get('cost_usd', 0.0):10.4f}")
                    print(f"  {'embeddings':22s} {dictcoststats['embedding_calls']:6d} calls "
                          f"{dictcoststats['embedding_tokens']:9d} tok ${dictcoststats['embeddings_usd']:10.4f}")
                    print(f"  {'total':22s} {'':16s} ${dictcoststats['total_usd']:10.4f}  "
                          f"= ${dictcoststats['total_usd'] / _n:.5f} per question, "
                          f"${1000 * dictcoststats['total_usd'] / _n:.2f} per 1,000")
                    if dictcoststats["unpriced"]:
                        print(f"  NOT in the totals, no price in llm_costs.py: {', '.join(sorted(dictcoststats['unpriced']))}")
                print(f"Global score: {dblcumulatedscore}/{dblevalcount} = {dblglobalscore:.2%}")
                if lngvisioncount > 0:
                    print(f"Vision identification score ({VISION_RUN_MODEL or 'text run'}, out of the global score): "
                          f"{dblvisionscore}/{lngvisioncount} = {dblvisionscore / lngvisioncount:.2%}")
                if lng_entity_extraction_processing_time_count > 0:
                    str_entity_extraction_processing_time_sum_duration = cp.convert_seconds_to_duration(
                        int(dbl_entity_extraction_processing_time_sum)
                    )
                    print(
                        f"Sum entity_extraction_processing_time: "
                        f"{dbl_entity_extraction_processing_time_sum:.3f}s "
                        f"({str_entity_extraction_processing_time_sum_duration}) "
                        f"(n={lng_entity_extraction_processing_time_count})"
                    )
                if lng_entity_extraction_processing_time_count > 0:
                    print(
                        f"Avg entity_extraction_processing_time: "
                        f"{dbl_entity_extraction_processing_time_sum / lng_entity_extraction_processing_time_count:.3f}s "
                        f"(n={lng_entity_extraction_processing_time_count})"
                    )
                if lng_text2sql_processing_time_count > 0:
                    str_text2sql_processing_time_sum_duration = cp.convert_seconds_to_duration(
                        int(dbl_text2sql_processing_time_sum)
                    )
                    print(
                        f"Sum text2sql_processing_time: "
                        f"{dbl_text2sql_processing_time_sum:.3f}s "
                        f"({str_text2sql_processing_time_sum_duration}) "
                        f"(n={lng_text2sql_processing_time_count})"
                    )
                if lng_text2sql_processing_time_count > 0:
                    print(
                        f"Avg text2sql_processing_time: "
                        f"{dbl_text2sql_processing_time_sum / lng_text2sql_processing_time_count:.3f}s "
                        f"(n={lng_text2sql_processing_time_count})"
                    )
                if lng_embeddings_processing_time_count > 0:
                    str_embeddings_processing_time_sum_duration = cp.convert_seconds_to_duration(
                        int(dbl_embeddings_processing_time_sum)
                    )
                    print(
                        f"Sum embeddings_processing_time: "
                        f"{dbl_embeddings_processing_time_sum:.3f}s "
                        f"({str_embeddings_processing_time_sum_duration}) "
                        f"(n={lng_embeddings_processing_time_count})"
                    )
                if lng_embeddings_processing_time_count > 0:
                    print(
                        f"Avg embeddings_processing_time: "
                        f"{dbl_embeddings_processing_time_sum / lng_embeddings_processing_time_count:.3f}s "
                        f"(n={lng_embeddings_processing_time_count})"
                    )
                if lng_query_execution_time_count > 0:
                    str_query_execution_time_sum_duration = cp.convert_seconds_to_duration(
                        int(dbl_query_execution_time_sum)
                    )
                    print(
                        f"Sum query_execution_time: "
                        f"{dbl_query_execution_time_sum:.3f}s "
                        f"({str_query_execution_time_sum_duration}) "
                        f"(n={lng_query_execution_time_count})"
                    )
                if lng_query_execution_time_count > 0:
                    print(
                        f"Avg query_execution_time: "
                        f"{dbl_query_execution_time_sum / lng_query_execution_time_count:.3f}s "
                        f"(n={lng_query_execution_time_count})"
                    )
                if lng_total_processing_time_count > 0:
                    str_total_processing_time_sum_duration = cp.convert_seconds_to_duration(
                        int(dbl_total_processing_time_sum)
                    )
                    print(
                        f"Sum total_processing_time: "
                        f"{dbl_total_processing_time_sum:.3f}s "
                        f"({str_total_processing_time_sum_duration}) "
                        f"(n={lng_total_processing_time_count})"
                    )
                if lng_total_processing_time_count > 0:
                    print(
                        f"Avg total_processing_time: "
                        f"{dbl_total_processing_time_sum / lng_total_processing_time_count:.3f}s "
                        f"(n={lng_total_processing_time_count})"
                    )
    print("Process completed")
except pymysql.MySQLError as e:
    print(f"❌ MySQL Error: {e}")
    conn = getattr(cp, "connectioncp", None)
    if conn is not None and getattr(conn, "open", False):
        conn.rollback()
