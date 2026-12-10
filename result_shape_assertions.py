"""Parse and check a result-shape assertion against a /search/text2sql response.

FASTAPI-TEXT2SQL-349 added three deterministic fields to the API response: `result_kind`,
`result_columns` (one `{name, role, unit}` per projected column) and `representation`. This
module lets the evaluation bank assert on them, so the rendering hint is evaluable the way
every other API defect is closed here ("this sum returns result_kind scalar, unit minutes"
is true or false).

**It is a check, not a score.** The campaign pass is computed from `query_result` alone
(harness/harness_lib.py); this assertion lives in its own column `ASSERTIONS_RESULT_SHAPE`
and is read only by the out-of-score checker `checks/check-result-shape.py`. Adding or
editing it never moves a campaign number, which is the whole point: it evaluates the new
feature without perturbing the accuracy everyone tracks.

Grammar. One clause per line (or separated by `;` or ` AND `), each `LHS OP RHS`:

    result_kind == scalar
    representation == number-card
    unit(TOTAL_RUNTIME) == minutes
    role(GENRE_NAME) == label

- LHS is `result_kind`, `representation`, or `unit(COL)` / `role(COL)` naming a column.
  `unit(*)` / `role(*)` names the single metric column instead, which is the robust form
  for a generated query whose aggregate alias the model chooses (`TOTAL_RUNTIME` is not
  guaranteed); it fails when the result has no metric column or more than one.
  `unit(any)` / `role(any)` asserts over every column: `==` passes when at least one column
  carries the value, `!=` when none does. It is the form for a grouped result where the
  metric sits next to other numeric columns (a GROUP BY key such as DECADE is typed metric
  too, so `*` cannot single the average out). `any` is a reserved word, not a column name.
- OP is `==` or `!=`.
- RHS is a bare token, compared case-insensitively; `null` / `none` means "no unit".
- All clauses must hold for the assertion to pass. An empty assertion passes vacuously.

`intent.task == compare` asserts on the task the API's intent classifier read in the
question (FASTAPI-TEXT2SQL-353, phase 1 of the result-representations epic). The value is
one of a closed vocabulary validated by Philippe on 2026-11-08: `list` (a plain list of works
or persons, or the page of one entity), `value` (one figure or one
attribute), `rank` (a list ordered by a measure), `count` (how many), `compare` (two or more
named works side by side), `sequence` (an order in time or in a series), `trend` (a measure
over time), and since phase 2 lot B (2026-11-11) `verdict` (a yes/no question, the
`verdict` representation). A value outside the vocabulary is a parse error, so a typo in the bank cannot
pass silently. A response without an `intent` object (any API before -353) leaves the
clause NOT EMITTED: it neither passes nor fails, it is reported apart, and the other clauses
of the assertion decide alone. The baseline of an intent-labelled bank on 1.1.20 is
therefore "all not emitted", and the shape figures stay comparable.

`answer !~ <regex>` asserts on the sentence the API writes above the result (`answer`), the
banner a client shows first (FASTAPI-TEXT2SQL-368). `!~` passes when the regex does NOT match,
`=~` when it does; matching is case-insensitive, `re.search` anywhere in the sentence, and an
`answer` clause takes only these two operators (the other keys take only `==` / `!=`). The
regex may not contain `;` or ` AND ` (they split clauses), and is written without backslashes
so it survives a MariaDB string literal (`[0-9]`, never a backslash class). The first use: no
IMDb id and no generic "matching identifier" / "identifiant" line in the answer to a description
the user typed, since the id came from the database
(`answer !~ (tt|nm)[0-9]{7}|matching identifier|identifiant`). Not the bare word "identifier":
in French it is also the verb ("pour identifier les films", 2457; "ne permettent pas
d'identifier les compositeurs", 2512), which would fail a sound answer. The clause is always
emitted (every API version returns `answer`); an absent or empty answer is matched as "".

**Bank-wide invariant** (Philippe, 2026-11-08). The same clause, `ANSWER_INVARIANT_SPEC`, holds
for every question of the bank whose text types no identifier (`question_types_id`): a film, a
series or a person searched by name or description must be answered by its name, never by
"the person nm…". `check-result-shape.py` applies it to every execution, without anything
written in the bank, so a new question is covered on arrival. A question that types an id
("Who is nm0000151?", "Serie with TMDb ID 2473") may hear it back and is skipped. On the
1.1.15 to 1.1.20 exports the invariant fails only on the -368 re-entries (2630 to 2641, 1.1.20).

`error`, `error_code` and `error_worded` assert on how a question that returned no result says
so (FASTAPI-TEXT2SQL-295). Until 2026-12-09 a question the API declined came back with
`error` "Complex entity resolution is required before SQL generation" and no `error_code`, a
sentence written for whoever maintains the pipeline, which the web front printed to visitors
(3 of 100 questions of the public demo on 2026-12-07; 4 of 2,572 executions of the two 1.1.21
campaigns). `error =~ / !~ <regex>` reads `error` exactly as `answer` clauses read `answer`
(same operators, same regex rules). `error_code == / != <code>` reads the stable code a client
switches on (`clarification_needed`, `unanswerable_question`, `sql_timeout`, ...); write
`null` for "no code". `error_worded == true` is the compound a single field cannot express:
it passes when `error` is empty, and otherwise only when the response carries an `error_code`
and its `representation` is not `verdict` (with an error no query answered, so an empty result
is not the answer "No": the demo drew a red No above a 60 s timeout). These clauses never
assert that the question fails: a question that returns rows passes them, which is what makes
them safe on a question the pipeline may one day answer.

**Second bank-wide invariant.** `ERROR_INVARIANT_SPEC`, `error_worded == true`, holds for every
execution, asserted or not, typed identifier or not: `check-result-shape.py` reports it on its
own line. A row of the bank can also carry the clause, to say that this is the defect the
question guards.

The grammar is deliberately tiny and additive: a new facet is a new LHS keyword and one
branch in `_check_clause`, with no change to the campaign scorer.
"""
import html
import re

_CLAUSE_RE = re.compile(
    r"^\s*(result_kind|representation|unit|role|intent\.task|answer|error_code|error_worded|error)\s*(?:\(\s*([A-Za-z_][A-Za-z0-9_]*|\*)\s*\))?\s*(==|!=|=~|!~)\s*(.+?)\s*$",
    re.IGNORECASE,
)
_NULLS = {"null", "none", ""}
INTENT_TASKS = ("list", "value", "rank", "count", "compare", "sequence", "trend", "verdict")

# Bank-wide invariant: no database identifier in the answer to a question that typed none.
ANSWER_INVARIANT_SPEC = "answer !~ (tt|nm)[0-9]{7}|matching identifier|identifiant"
# Bank-wide invariant: an error is never bare (it has a code, and no verdict stands on it).
ERROR_INVARIANT_SPEC = "error_worded == true"
# A question "types an id" when it carries an IMDb/TMDb/Wikidata identifier or names one.
_TYPED_ID_RE = re.compile(
    r"\b(?:tt|nm|co|ch|ev|ls)[0-9]{6,}\b"          # IMDb ids
    r"|\b[QP][0-9]+\b"                              # Wikidata items and properties
    r"|\bids?\b|identif"                            # "ID", "identifier", "identifiant"
    r"|\b(?:tmdb|imdb|wikidata)(?:\s+(?:movie|film|series|serie|show|person|item|entry))?\s+#?[0-9]{2,}",  # "TMDb movie 27205", not "TMDb rated films of 1994"
    re.IGNORECASE,
)


def question_types_id(*questions):
    """True when any form of the question (EN, FR) carries or names an identifier."""
    return any(q and _TYPED_ID_RE.search(q) for q in questions)


def check_answer_invariant(response, *questions):
    """Return (passed, message) for the bank-wide answer invariant, or (None, reason) when skipped."""
    if question_types_id(*questions):
        return None, "skipped: the question types an identifier"
    ok, details = check_response(ANSWER_INVARIANT_SPEC, response)
    return ok, details[0]["message"]


def check_error_invariant(response):
    """Return (passed, message) for the bank-wide error invariant. Never skipped."""
    ok, details = check_response(ERROR_INVARIANT_SPEC, response)
    return ok, details[0]["message"]


def error_is_worded(response):
    """Return (worded, reason): is the response's `error`, if any, one a client can show?

    Worded: no `error`, or an `error` with an `error_code` on a response whose representation
    is not `verdict`."""
    error = str(response.get("error") or "").strip()
    if not error:
        return True, "no error"
    code = str(response.get("error_code") or "").strip()
    if not code:
        return False, f"error with no error_code: {error[:90]!r}"
    if str(response.get("representation") or "").lower() == "verdict":
        return False, f"a verdict stands on an error ({code}): {error[:70]!r}"
    return True, f"error_code {code!r}"


def parse(spec_text):
    """Parse an assertion string into a list of clause dicts.

    Returns [] for an empty assertion. Raises ValueError on a clause that does not match
    the grammar, so a typo in the bank is caught at check time rather than passing silently.
    """
    if not spec_text:
        return []
    text = html.unescape(spec_text).strip()
    if not text:
        return []
    clauses = []
    for raw in re.split(r"[;\n]|\s+AND\s+", text, flags=re.IGNORECASE):
        raw = raw.strip()
        if not raw:
            continue
        m = _CLAUSE_RE.match(raw)
        if not m:
            raise ValueError(f"unparseable result-shape clause: {raw!r}")
        key, col, op, rhs = m.group(1).lower(), m.group(2), m.group(3), m.group(4).strip().lower()
        if key in ("unit", "role") and not col:
            raise ValueError(f"{key} clause needs a column, e.g. {key}(RUNTIME) == …: {raw!r}")
        if key in ("answer", "error"):
            if col:
                raise ValueError(f"{key} takes no column: {raw!r}")
            if op not in ("=~", "!~"):
                raise ValueError(f"{key} takes =~ or !~ and a regex: {raw!r}")
            try:
                re.compile(m.group(4).strip())
            except re.error as e:
                raise ValueError(f"{key} regex does not compile ({e}): {raw!r}")
            clauses.append({"key": key, "col": None, "op": op, "value": m.group(4).strip()})
            continue
        if op in ("=~", "!~"):
            raise ValueError(f"{key} takes == or !=, =~ / !~ are for answer and error: {raw!r}")
        if key in ("result_kind", "representation", "intent.task", "error_code", "error_worded") and col:
            raise ValueError(f"{key} takes no column: {raw!r}")
        if key == "error_worded" and rhs not in ("true", "false"):
            raise ValueError(f"error_worded must be true or false: {raw!r}")
        if key == "intent.task" and rhs not in INTENT_TASKS:
            raise ValueError(f"intent.task must be one of {', '.join(INTENT_TASKS)}: {raw!r}")
        clauses.append({"key": key, "col": (col.upper() if col else None), "op": op, "value": rhs})
    return clauses


def _sole_metric(columns):
    """Return (found, column) for the single metric column, or (False, None) if not exactly one."""
    metrics = [c for c in (columns or []) if str(c.get("role", "")).lower() == "metric"]
    return (True, metrics[0]) if len(metrics) == 1 else (False, None)


def _pick_column(columns, name):
    """Resolve a clause column: '*' means the sole metric column, else match by name."""
    if name == "*":
        return _sole_metric(columns)
    for c in columns or []:
        if str(c.get("name", "")).upper() == name:
            return True, c
    return False, None


def _column_unit(columns, name):
    """Return (found, unit) for a column (name or '*') in result_columns."""
    found, c = _pick_column(columns, name)
    return (found, (c.get("unit") or None) if found else None)


def _column_role(columns, name):
    found, c = _pick_column(columns, name)
    return (found, (c.get("role") or None) if found else None)


def _check_clause(clause, response):
    """Return (passed, message) for one clause against a response dict.

    `passed` is None for an intent clause on a response that carries no intent (not emitted)."""
    key, col, op, want = clause["key"], clause["col"], clause["op"], clause["value"]
    if key in ("answer", "error"):
        text = response.get(key) or ""
        hit = re.search(want, str(text), re.IGNORECASE)
        passed = (hit is None) if op == "!~" else (hit is not None)
        seen = f"matched {hit.group(0)!r}" if hit else "no match"
        return passed, f"{key} {op} {want}  ({seen} in {str(text)[:120]!r})  {'PASS' if passed else 'FAIL'}"
    if key == "error_worded":
        worded, reason = error_is_worded(response)
        equal = (worded == (want == "true"))
        passed = equal if op == "==" else (not equal)
        return passed, f"error_worded {op} {want}  ({reason})  {'PASS' if passed else 'FAIL'}"
    if key == "error_code":
        got = str(response.get("error_code") or "null").strip().lower()
        equal = (got == ("null" if want in _NULLS else want))
        passed = equal if op == "==" else (not equal)
        return passed, f"error_code {op} {want}  (got {got!r})  {'PASS' if passed else 'FAIL'}"
    if key == "intent.task":
        intent = response.get("intent")
        task = intent.get("task") if isinstance(intent, dict) else None
        if not task:
            return None, f"intent.task {op} {want}  (no intent in the response: API before FASTAPI-TEXT2SQL-353)  NOT EMITTED"
        got = str(task).lower()
        equal = (got == want)
        passed = equal if op == "==" else (not equal)
        return passed, f"intent.task {op} {want}  (got {got!r})  {'PASS' if passed else 'FAIL'}"
    if key == "result_kind":
        got = (response.get("result_kind") or "").lower()
    elif key == "representation":
        got = (response.get("representation") or "").lower()
    elif key in ("unit", "role") and col == "ANY":
        values = [
            ((c.get(key) or None) or ("null" if key == "unit" else "")).lower()
            for c in (response.get("result_columns") or [])
        ]
        want_norm = "null" if (key == "unit" and want in _NULLS) else want
        hit = want_norm in values
        passed = hit if op == "==" else (not hit)
        return passed, f"{key}(any) {op} {want}  (columns {values!r})  {'PASS' if passed else 'FAIL'}"
    elif key in ("unit", "role"):
        found, raw = (_column_unit if key == "unit" else _column_role)(
            response.get("result_columns"), col
        )
        if not found:
            why = "no single metric column" if col == "*" else "no such column in result_columns"
            return False, f"{key}({col}): {why}"
        got = (raw or "null").lower() if key == "unit" else (raw or "").lower()
    else:  # unreachable via parse()
        return False, f"unknown key {key}"

    want_norm = "null" if (key == "unit" and want in _NULLS) else want
    equal = (got == want_norm)
    passed = equal if op == "==" else (not equal)
    label = f"{key}({col})" if col else key
    return passed, f"{label} {op} {want}  (got {got!r})  {'PASS' if passed else 'FAIL'}"


def check_response(spec_text, response):
    """Check a result-shape assertion against an API response.

    Args:
        spec_text: the ASSERTIONS_RESULT_SHAPE string (may be empty).
        response: the parsed /search/text2sql response (result_kind, representation,
            result_columns).

    Returns:
        (overall_pass, details) where details is a list of per-clause dicts
        {passed, message}. An empty assertion is a vacuous pass with no details. A clause
        whose `passed` is None was not emitted by the API (intent before -353): it does not
        enter `overall_pass`, so an assertion made of such clauses alone passes vacuously;
        callers tell that case apart with `not_emitted(details)`.
    """
    clauses = parse(spec_text)
    if not clauses:
        return True, []
    details = []
    overall = True
    for clause in clauses:
        passed, message = _check_clause(clause, response)
        details.append({"passed": passed, "message": message})
        if passed is not None:
            overall = overall and passed
    return overall, details


def not_emitted(details):
    """Number of clauses the API did not emit (intent clauses on a pre-353 response)."""
    return sum(1 for x in details if x["passed"] is None)


def judged(details):
    """Number of clauses actually judged (passed or failed)."""
    return sum(1 for x in details if x["passed"] is not None)
