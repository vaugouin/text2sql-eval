import json
import re
import html
from typing import Any

import pandas as pd


# Convert API version to XXX.YYY.ZZZ format for comparison
def format_api_version(version: str) -> str:
    """Convert version string to XXX.YYY.ZZZ format for comparison."""
    version_parts = version.split('.')
    return f"{int(version_parts[0]):03d}.{int(version_parts[1]):03d}.{int(version_parts[2]):03d}"


# TEXT2SQL-EVAL-002: the models the API sends to OpenAI Flex (fastapi-text2sql
# _FLEX_MODEL_PREFIXES). gpt-4o and gpt-4.1 are not offered in Flex.
FLEX_MODEL_PREFIXES = ("gpt-5", "gpt-6")


def any_flex_eligible_model(*models):
    """True when at least one of the run's models is served in Flex by the API."""
    return any(str(m or "").strip().lower().startswith(FLEX_MODEL_PREFIXES) for m in models)


def cache_pass_summary(response_json: Any) -> dict:
    """What one answer drew, compactly, for the cache pass of TEXT2SQL-EVAL-007.

    Kept for the warm call and for the cached call alike, so the two can be compared without
    storing the warm answer: row count, representation, the chain anchor when a chain was
    drawn, and the cache flags. The chain anchor is the node marked `anchor` in
    `summary_facts.chain`, written `<kind>:<id>` (for example `movie:346`).
    """
    if not isinstance(response_json, dict):
        return {}
    result = response_json.get("result")
    facts = response_json.get("summary_facts") if isinstance(response_json.get("summary_facts"), dict) else {}
    chain = facts.get("chain") if isinstance(facts.get("chain"), dict) else None
    anchors = []
    if chain:
        for node in chain.get("nodes") or []:
            if isinstance(node, dict) and node.get("anchor"):
                anchors.append(f"{node.get('type', '')}:{node.get('id', '')}")
    return {
        "rows": len(result) if isinstance(result, list) else None,
        "representation": response_json.get("representation") or "",
        "chain_nodes": len(chain.get("nodes") or []) if chain else 0,
        "chain_anchor": ",".join(anchors),
        "cached_exact_question": bool(response_json.get("cached_exact_question")),
        "cache_bypassed_by_feedback": bool(response_json.get("cache_bypassed_by_feedback")),
    }


def flex_usage_counts(llm_usage: Any) -> dict:
    """Sum what OpenAI Flex processing did over one response's `llm_usage` (TEXT2SQL-EVAL-002).

    The API adds `service_tier`, `flex_retries` and `flex_fallbacks` to each task it sent in
    Flex. Returns `flex_calls` (calls OpenAI served in Flex), `standard_calls` (every other
    call: fallbacks, and tasks whose model has no Flex tier), `retries` and `fallbacks`.
    """
    counts = {"flex_calls": 0, "standard_calls": 0, "retries": 0, "fallbacks": 0}
    if not isinstance(llm_usage, dict):
        return counts
    for entry in llm_usage.values():
        if not isinstance(entry, dict):
            continue
        calls = int(entry.get("calls") or 0)
        fallbacks = int(entry.get("flex_fallbacks") or 0)
        counts["retries"] += int(entry.get("flex_retries") or 0)
        counts["fallbacks"] += fallbacks
        flex_calls = max(calls - fallbacks, 0) if "flex" in str(entry.get("service_tier") or "").split(",") else 0
        counts["flex_calls"] += flex_calls
        counts["standard_calls"] += calls - flex_calls
    return counts


def safe_json_loads(value: Any):
    """Safely parse JSON-like values, including strings with surrounding noise."""
    if value is None:
        return None
    if not isinstance(value, str):
        return value
    s = value.strip()
    try:
        return json.loads(s)
    except json.JSONDecodeError:
        start = s.find('{')
        end = s.rfind('}')
        if start != -1 and end != -1 and end > start:
            return json.loads(s[start : end + 1])
        raise


def format_single_line_record(record: Any) -> str:
    """Render a JSON-like record into a compact single-line display string."""
    if isinstance(record, str):
        s = record.strip()
        while s.endswith('}}'):
            try:
                record = json.loads(s)
                break
            except Exception:
                s = s[:-1]
        if isinstance(record, str):
            record = safe_json_loads(record)
    if isinstance(record, dict):
        return " | ".join([f"{k}={v}" for k, v in record.items()])
    return str(record)


def evaluate_dataframe_assertions(df_results: pd.DataFrame, strassertions: str) -> tuple[bool, list[dict]]:
    """
    Evaluate assertions against a pandas DataFrame with detailed error reporting.

    Supports:
    - COUNT(*) operations with comparisons
    - CELL(row, col) for position-based single cell assertions (0-indexed)
    - Column IN (values) / NOT IN (values)
    - AND / OR logical operators
    - Comparison operators: ==, !=, <, >, <=, >=

    Args:
        df_results: pandas DataFrame containing the query results
        strassertions: String containing SQL-like assertions

    Returns:
        tuple: (overall_pass: bool, results: list[dict])
            - overall_pass: True if all assertions pass, False otherwise
            - results: List of dicts with detailed results for each assertion
    """
    results: list[dict] = []

    if not strassertions or not strassertions.strip():
        return True, [{"passed": True, "message": "No assertions to evaluate"}]

    # Assertions can be stored HTML-escaped in DB exports (e.g. &gt; instead of >)
    #strassertions = html.unescape(strassertions)

    if df_results is None or df_results.empty:
        # Check if assertions allow empty results
        if "COUNT(*)" in strassertions and "== 0" in strassertions:
            return True, [
                {
                    "passed": True,
                    "assertion": strassertions,
                    "message": "Empty DataFrame as expected",
                }
            ]
        return False, [
            {
                "passed": False,
                "assertion": strassertions,
                "message": "DataFrame is empty but assertions expect data",
                "actual": "0 rows",
                "expected": "Non-empty DataFrame",
            }
        ]

    try:
        # Unified-schema bridge: prompts emit `ID_MOVIE/ID_SERIE/ID_PERSON AS ID_CONTENT`
        # plus a CONTENT_TYPE discriminator. Synthesize the per-entity columns so
        # legacy assertions like `ID_MOVIE IN (...)` still resolve. Non-matching rows
        # become NaN, which the IN/NOT IN evaluator treats as not-in-list.
        if {"ID_CONTENT", "CONTENT_TYPE"} <= set(df_results.columns):
            ct = df_results["CONTENT_TYPE"].astype(str).str.lower()
            if "ID_MOVIE" not in df_results.columns:
                df_results["ID_MOVIE"] = df_results["ID_CONTENT"].where(ct == "movie")
            if "ID_SERIE" not in df_results.columns:
                df_results["ID_SERIE"] = df_results["ID_CONTENT"].where(ct == "serie")
            if "ID_PERSON" not in df_results.columns:
                df_results["ID_PERSON"] = df_results["ID_CONTENT"].where(ct == "person")

        assertions_str = strassertions.strip()

        # Split by AND/OR while preserving the operators
        parts = re.split(r"\s+(AND|OR)\s+", assertions_str, flags=re.IGNORECASE)

        # Process parts: odd indices are operators, even indices are assertions
        assertions_list: list[str] = []
        operators_list: list[str] = []

        for i, part in enumerate(parts):
            part_stripped = part.strip()
            if i % 2 == 0:  # Assertion
                # Remove outer parentheses if they wrap the entire assertion
                if part_stripped.startswith("(") and part_stripped.endswith(")"):
                    part_stripped = part_stripped[1:-1].strip()
                assertions_list.append(part_stripped)
            else:  # Operator (AND/OR)
                operators_list.append(part_stripped.upper())

        # Evaluate each assertion
        assertion_results: list[dict] = []
        for assertion in assertions_list:
            result = _evaluate_single_assertion(df_results, assertion)
            assertion_results.append(result)
            results.append(result)

        if not assertion_results:
            return True, [{"passed": True, "message": "No assertions to evaluate"}]

        # Calculate overall result
        bool_results = [r["passed"] for r in assertion_results]
        final_result = bool_results[0]
        for i, operator in enumerate(operators_list):
            if operator == "AND":
                final_result = final_result and bool_results[i + 1]
            elif operator == "OR":
                final_result = final_result or bool_results[i + 1]

        return final_result, results

    except Exception as e:
        return False, [
            {
                "passed": False,
                "assertion": strassertions,
                "message": f"Error evaluating assertions: {str(e)}",
                "error": str(e),
            }
        ]


def _evaluate_single_assertion(df: pd.DataFrame, assertion: str) -> dict:
    """Dispatch a single assertion string to the appropriate evaluator."""
    assertion = assertion.strip()

    # Handle COUNT(column) assertions (unique non-null values)
    if re.search(r"\bCOUNT\s*\(\s*[A-Za-z_][A-Za-z0-9_]*\s*\)", assertion, re.IGNORECASE) and "COUNT(*)" not in assertion.upper():
        return _evaluate_count_unique_assertion(df, assertion)

    # Handle COUNT(*) assertions
    if "COUNT(*)" in assertion.upper():
        return _evaluate_count_assertion(df, assertion)

    # Handle CELL(row, col) assertions
    if re.match(r"CELL\s*\(", assertion, re.IGNORECASE):
        return _evaluate_cell_assertion(df, assertion)

    # Handle IN / NOT IN assertions
    if " IN " in assertion.upper() or " NOT IN " in assertion.upper():
        return _evaluate_in_assertion(df, assertion)

    # Handle other column comparisons
    return _evaluate_comparison_assertion(df, assertion)


def _evaluate_count_assertion(df: pd.DataFrame, assertion: str) -> dict:
    """Evaluate a ``COUNT(*)`` assertion against the DataFrame row count."""
    actual_count = len(df)

    pattern = r"COUNT\(\*\)\s*(==|!=|<=|>=|<|>)\s*(\d+)"
    match = re.search(pattern, assertion, re.IGNORECASE)

    if not match:
        return {
            "passed": False,
            "assertion": assertion,
            "message": "Invalid COUNT(*) syntax",
            "error": "Could not parse COUNT(*) assertion",
        }

    operator = match.group(1)
    expected_value = int(match.group(2))

    passed = False
    if operator == "==":
        passed = actual_count == expected_value
    elif operator == "!=":
        passed = actual_count != expected_value
    elif operator == "<":
        passed = actual_count < expected_value
    elif operator == ">":
        passed = actual_count > expected_value
    elif operator == "<=":
        passed = actual_count <= expected_value
    elif operator == ">=":
        passed = actual_count >= expected_value

    if passed:
        return {
            "passed": True,
            "assertion": assertion,
            "message": "Row count check passed",
            "expected": f"COUNT(*) {operator} {expected_value}",
            "actual": f"COUNT(*) = {actual_count}",
        }

    return {
        "passed": False,
        "assertion": assertion,
        "message": f"Row count mismatch: Expected {operator} {expected_value}, but got {actual_count}",
        "expected": f"COUNT(*) {operator} {expected_value}",
        "actual": f"COUNT(*) = {actual_count}",
    }


def _evaluate_count_unique_assertion(df: pd.DataFrame, assertion: str) -> dict:
    """Evaluate a ``COUNT(column)`` assertion against unique non-null values."""
    pattern = r"COUNT\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)\s*(==|!=|<=|>=|<|>)\s*(\d+)"
    match = re.search(pattern, assertion, re.IGNORECASE)

    if not match:
        return {
            "passed": False,
            "assertion": assertion,
            "message": "Invalid COUNT(column) syntax",
            "error": "Could not parse COUNT(column) assertion",
        }

    column_name = match.group(1)
    operator = match.group(2)
    expected_value = int(match.group(3))

    if column_name not in df.columns:
        return {
            "passed": False,
            "assertion": assertion,
            "message": f"Unknown column '{column_name}' for COUNT({column_name})",
            "error": f"DataFrame has columns: {', '.join([str(c) for c in df.columns])}",
        }

    actual_unique_count = int(df[column_name].dropna().nunique())

    passed = False
    if operator == "==":
        passed = actual_unique_count == expected_value
    elif operator == "!=":
        passed = actual_unique_count != expected_value
    elif operator == "<":
        passed = actual_unique_count < expected_value
    elif operator == ">":
        passed = actual_unique_count > expected_value
    elif operator == "<=":
        passed = actual_unique_count <= expected_value
    elif operator == ">=":
        passed = actual_unique_count >= expected_value

    expected_str = f"COUNT({column_name}) {operator} {expected_value}"
    actual_str = f"COUNT({column_name}) = {actual_unique_count} (unique non-null)"

    if passed:
        return {
            "passed": True,
            "assertion": assertion,
            "message": f"Unique count check passed for column '{column_name}'",
            "expected": expected_str,
            "actual": actual_str,
        }

    return {
        "passed": False,
        "assertion": assertion,
        "message": f"Unique count mismatch for column '{column_name}': Expected {operator} {expected_value}, but got {actual_unique_count}",
        "expected": expected_str,
        "actual": actual_str,
    }


def _evaluate_cell_assertion(df: pd.DataFrame, assertion: str) -> dict:
    """
    Evaluate a CELL(row, col) assertion against a DataFrame.

    Syntax: CELL(row, col) <operator> <value>
    Row and col are 0-indexed integers.

    Examples:
        CELL(0, 0) == 40
        CELL(0, 0) >= 10
        CELL(0, 0) == 'some text'

    Args:
        df: pandas DataFrame containing the query results
        assertion: String like "CELL(0, 0) == 40"

    Returns:
        dict with passed, assertion, message, expected, actual keys
    """
    pattern = r"CELL\s*\(\s*(\d+)\s*,\s*(\d+)\s*\)\s*(==|!=|<=|>=|<|>)\s*(.+)"
    match = re.match(pattern, assertion, re.IGNORECASE)

    if not match:
        return {
            "passed": False,
            "assertion": assertion,
            "message": "Invalid CELL() syntax. Expected: CELL(row, col) <operator> <value>",
            "error": "Could not parse CELL() assertion",
        }

    row_idx = int(match.group(1))
    col_idx = int(match.group(2))
    operator = match.group(3)
    value_str = match.group(4).strip()

    # Parse value
    value: Any = value_str
    if (value.startswith('"') and value.endswith('"')) or (
        value.startswith("'") and value.endswith("'")
    ):
        value = value[1:-1]
    try:
        value = int(value)
    except ValueError:
        try:
            value = float(value)
        except ValueError:
            pass

    # Validate row index
    if row_idx >= len(df):
        return {
            "passed": False,
            "assertion": assertion,
            "message": f"Row index {row_idx} is out of range. DataFrame has {len(df)} row(s) (0-indexed)",
            "expected": f"Row index < {len(df)}",
            "actual": f"Row index {row_idx} requested",
        }

    # Validate column index
    if col_idx >= len(df.columns):
        return {
            "passed": False,
            "assertion": assertion,
            "message": f"Column index {col_idx} is out of range. DataFrame has {len(df.columns)} column(s) (0-indexed)",
            "expected": f"Column index < {len(df.columns)}",
            "actual": f"Column index {col_idx} requested. Available columns: {', '.join(df.columns.tolist())}",
        }

    actual_value = df.iloc[row_idx, col_idx]
    column_name = df.columns[col_idx]

    # Perform comparison
    passed = False
    if operator == "==":
        passed = actual_value == value
    elif operator == "!=":
        passed = actual_value != value
    elif operator == "<":
        passed = actual_value < value
    elif operator == ">":
        passed = actual_value > value
    elif operator == "<=":
        passed = actual_value <= value
    elif operator == ">=":
        passed = actual_value >= value

    if passed:
        return {
            "passed": True,
            "assertion": assertion,
            "message": f"Cell({row_idx}, {col_idx}) value check passed (column '{column_name}')",
            "expected": f"CELL({row_idx}, {col_idx}) {operator} {value}",
            "actual": f"Value = {actual_value}",
        }

    return {
        "passed": False,
        "assertion": assertion,
        "message": f"Cell({row_idx}, {col_idx}) value mismatch (column '{column_name}'): expected {operator} {value}, but got {actual_value}",
        "expected": f"CELL({row_idx}, {col_idx}) {operator} {value}",
        "actual": f"Value = {actual_value}",
    }


def _evaluate_in_assertion(df: pd.DataFrame, assertion: str) -> dict:
    """Evaluate ``IN`` and ``NOT IN`` assertions against a DataFrame column."""
    is_not_in = "NOT IN" in assertion.upper()

    if is_not_in:
        pattern = r"(\w+)\s+NOT\s+IN\s*\(([^)]+)\)"
    else:
        pattern = r"(\w+)\s+IN\s*\(([^)]+)\)"

    match = re.search(pattern, assertion, re.IGNORECASE)

    if not match:
        return {
            "passed": False,
            "assertion": assertion,
            "message": "Invalid IN/NOT IN syntax",
            "error": "Could not parse IN/NOT IN assertion",
        }

    column_name = match.group(1).strip()
    values_str = match.group(2).strip()

    if column_name not in df.columns:
        return {
            "passed": False,
            "assertion": assertion,
            "message": f"Column '{column_name}' does not exist in DataFrame",
            "expected": f"Column '{column_name}' to exist",
            "actual": f"Available columns: {', '.join(df.columns.tolist())}",
        }

    values: list[Any] = []
    for val in values_str.split(","):
        val = val.strip()
        if (val.startswith('"') and val.endswith('"')) or (
            val.startswith("'") and val.endswith("'")
        ):
            val = val[1:-1]
        try:
            val = int(val)
        except ValueError:
            try:
                val = float(val)
            except ValueError:
                pass
        values.append(val)

    column_values = df[column_name].tolist()

    if is_not_in:
        violations = [val for val in column_values if val in values]
        passed = len(violations) == 0

        if passed:
            return {
                "passed": True,
                "assertion": assertion,
                "message": f"All {len(column_values)} values in '{column_name}' are not in the exclusion list",
                "expected": f"{column_name} NOT IN ({values_str})",
                "actual": "No violations found",
            }

        unique_violations = list(set(violations))
        violation_count = len(violations)
        return {
            "passed": False,
            "assertion": assertion,
            "message": f"Found {violation_count} value(s) in '{column_name}' that should NOT be in the list: {unique_violations}",
            "expected": f"{column_name} NOT IN ({values_str})",
            "actual": f"Found violations: {unique_violations} (occurred {violation_count} time(s))",
        }

    missing_values = [val for val in values if val not in column_values]
    passed = len(missing_values) == 0

    unique_df_values = len(set(column_values))

    if passed:
        return {
            "passed": True,
            "assertion": assertion,
            "message": f"All {len(values)} required values found in '{column_name}' (DataFrame has {unique_df_values} unique values)",
            "expected": f"All values from IN list present in {column_name}",
            "actual": f"All {len(values)} required values found in DataFrame",
        }

    remaining_values: list[Any] = []
    missing_pool = missing_values.copy()
    for value in values:
        if value in missing_pool:
            missing_pool.remove(value)
            continue
        remaining_values.append(value)

    return {
        "passed": False,
        "assertion": assertion,
        "message": f"Missing {len(missing_values)} required value(s) in '{column_name}': {missing_values}",
        "expected": f"{column_name} IN ({values_str}) - all values should be present",
        "actual": f"Missing values: {missing_values}. Found {unique_df_values} unique values in DataFrame",
        "success_if_statement": f"{column_name} IN ({', '.join([str(v) for v in remaining_values])})",
    }


def _evaluate_comparison_assertion(df: pd.DataFrame, assertion: str) -> dict:
    """Evaluate a column-wise comparison assertion against every row value."""
    pattern = r"(\w+)\s*(==|!=|<=|>=|<|>)\s*(.+)"
    match = re.match(pattern, assertion)

    if not match:
        return {
            "passed": False,
            "assertion": assertion,
            "message": "Invalid comparison syntax",
            "error": "Could not parse comparison assertion",
        }

    column_name = match.group(1).strip()
    operator = match.group(2)
    value_str = match.group(3).strip()

    if column_name not in df.columns:
        return {
            "passed": False,
            "assertion": assertion,
            "message": f"Column '{column_name}' does not exist in DataFrame",
            "expected": f"Column '{column_name}' to exist",
            "actual": f"Available columns: {', '.join(df.columns.tolist())}",
        }

    value: Any = value_str
    if (value.startswith('"') and value.endswith('"')) or (
        value.startswith("'") and value.endswith("'")
    ):
        value = value[1:-1]
    try:
        value = int(value)
    except ValueError:
        try:
            value = float(value)
        except ValueError:
            pass

    column_values = df[column_name].tolist()

    violations: list[Any] = []
    if operator == "==":
        violations = [v for v in column_values if v != value]
        passed = len(violations) == 0
    elif operator == "!=":
        violations = [v for v in column_values if v == value]
        passed = len(violations) == 0
    elif operator == "<":
        violations = [v for v in column_values if v >= value]
        passed = len(violations) == 0
    elif operator == ">":
        violations = [v for v in column_values if v <= value]
        passed = len(violations) == 0
    elif operator == "<=":
        violations = [v for v in column_values if v > value]
        passed = len(violations) == 0
    elif operator == ">=":
        violations = [v for v in column_values if v < value]
        passed = len(violations) == 0
    else:
        return {
            "passed": False,
            "assertion": assertion,
            "message": f"Unknown operator '{operator}'",
            "error": "Unsupported comparison operator",
        }

    if passed:
        return {
            "passed": True,
            "assertion": assertion,
            "message": f"All {len(column_values)} values in '{column_name}' satisfy {column_name} {operator} {value}",
            "expected": f"{column_name} {operator} {value}",
            "actual": "All values match condition",
        }

    unique_violations = list(set(violations))
    violation_count = len(violations)
    sample_violations = unique_violations[:5]
    sample_violations_str = ", ".join([str(v) for v in sample_violations])

    return {
        "passed": False,
        "assertion": assertion,
        "message": f"Found {violation_count} value(s) in '{column_name}' that violate {column_name} {operator} {value}. Sample violations: {sample_violations_str}",
        "expected": f"{column_name} {operator} {value}",
        "actual": f"Found {violation_count} violations: {sample_violations_str}{' (showing first 5)' if len(unique_violations) > 5 else ''}",
    }


DETAIL_MAX_CHARS = 2000  # T_WC_T2S_EVALUATION_EXECUTION.ASSERTIONS_RESULT_DETAILED is varchar(2000)


def fit_detail_for_db(text: str, limit: int = DETAIL_MAX_CHARS) -> str:
    """TEXT2SQL-EVAL-008: keep the detail within the column, or MariaDB refuses the whole phase-20
    UPDATE (error 1406) and the score, timings and tokens of the row are lost in silence.
    The `SQL query:` lines are shortened first (the SQL is in JSON_RESULT anyway), so the verdict
    lines survive; only if that is not enough is the text cut at the end."""
    if text is None or len(text) <= limit:
        return text
    marker = " [...]"
    lines = text.split("\n")
    for i, line in enumerate(lines):
        excess = len("\n".join(lines)) - limit
        if excess <= 0:
            break
        if line.startswith("SQL query: "):
            keep = max(len("SQL query: "), len(line) - excess - len(marker))
            lines[i] = line[:keep] + marker
    text = "\n".join(lines)
    if len(text) > limit:
        text = text[: limit - len(marker)] + marker
    return text


def format_detailed_results_for_db(detailed_results: list[dict], overall_pass: bool) -> str:
    """Format assertion results into a readable summary string for database storage."""
    lines = []
    lines.append(f"OVERALL: {'PASS' if overall_pass else 'FAIL'}")
    #lines.append("="*80)

    for i, result in enumerate(detailed_results, 1):
        status = "PASS" if result["passed"] else "FAIL"
        lines.append(f"\nAssertion #{i}: {status}")
        lines.append(f"Statement: {result.get('assertion', 'N/A')}")
        lines.append(f"Message: {result['message']}")

        if not result["passed"]:
            if "expected" in result:
                lines.append(f"Expected: {result['expected']}")
            if "actual" in result:
                lines.append(f"Actual: {result['actual']}")
            if "error" in result:
                lines.append(f"Error: {result['error']}")
            success_if_statement = result.get("success_if_statement")
            if success_if_statement is not None:
                lines.append(f"Success if statement: {success_if_statement}")

    formatted = "\n".join(lines)
    formatted = formatted.replace("[", "(").replace("]", ")")
    return formatted


# ---------------------------------------------------------------------------
# Translation guards for phases 4-6 (EVALUATIONS-019)
#
# On 2026-09-25 fifteen evaluations were found whose French column held a refusal of
# the translation model ("Je suis desole, je ne peux pas vous aider avec ca.") instead
# of a question: phase 5 had been asked to translate French text, typed into the
# English column, into French. And a 2025 film, "Sorry, Baby", came back translated as
# a phrase. The helpers below keep both from being stored again. They are pure, so the
# rules can be checked offline against the exported bank.
# ---------------------------------------------------------------------------

_REFUSAL_PATTERNS = (
    r"\bje suis d[ée]sol[ée]",
    r"\bje ne (peux|suis) pas\b",
    r"\bje ne peux\b",
    r"\bd[ée]sol[ée], mais\b",
    r"\bquestions d'[ée]valuation en anglais sont n[ée]cessaires\b",
    r"\bveuillez fournir\b",
    r"\bi'?m sorry\b",
    r"\bi am sorry\b",
    r"\bi (can(no|')t|am unable to|cannot)\b",
    r"\bas an ai\b",
    r"\bplease provide\b",
)


def looks_like_refusal(text: str) -> bool:
    """True when a translation output reads as a refusal or a request for input."""
    t = html.unescape(text or "").strip().lower().replace("’", "'")
    if not t:
        return True
    return any(re.search(p, t) for p in _REFUSAL_PATTERNS)


# Words that only one of the two languages uses. "film", "films", "photos", "action"
# and the like are shared and deliberately absent: a question like "Film roofman" or
# "Movie noroit" must come out as undecided, never as the wrong language.
_FR_MARKERS = {
    "le", "la", "les", "des", "du", "une", "et", "est", "avec", "pour", "dans", "sur",
    "qui", "que", "quel", "quels", "quelle", "quelles", "sont", "ont", "été", "par",
    "au", "aux", "moi", "donne", "montre", "liste", "listez", "tous", "toutes", "série",
    "séries", "acteurs", "réalisés", "réalisateur", "réalisateurs", "sortis", "nés",
    "affiches", "années", "langue", "où", "combien", "à", "d", "l", "qu", "c",
}
_EN_MARKERS = {
    "the", "of", "and", "with", "what", "which", "who", "whose", "show", "list", "all",
    "movie", "movies", "series", "by", "from", "in", "on", "are", "is", "was", "were",
    "released", "directed", "starring", "born", "actors", "actor", "pictures", "posters",
    "give", "me", "how", "many", "where", "when", "did", "does", "about", "that", "their",
}


def guess_language(text: str):
    """Return 'fr', 'en', or None when the text does not say clearly enough.

    A crude marker count, tuned to fail towards None: it is only used to refuse a
    translation that is obviously in the wrong language, never to accept one.
    """
    t = html.unescape(text or "").lower().replace("’", "'")
    words = re.findall(r"[a-zàâäçéèêëîïôöùûüœ]+", t)
    if not words:
        return None
    fr = sum(1 for w in words if w in _FR_MARKERS)
    en = sum(1 for w in words if w in _EN_MARKERS)
    if re.search(r"[àâçéèêëîïôùûœ]", t):
        fr += 1
    if fr >= 2 and fr >= en + 2:
        return "fr"
    if en >= 2 and en >= fr + 2:
        return "en"
    return None


def question_ngrams(question: str, max_words: int = 10) -> list:
    """Every run of 1 to max_words consecutive words of the question, trimmed of the
    punctuation that sits around a title ("Pulp Fiction?" -> "Pulp Fiction"), longest
    first. Punctuation inside a title stays ("The Good, the Bad and the Ugly")."""
    words = html.unescape(question or "").replace("\r", " ").replace("\n", " ").split()
    grams = []
    for n in range(min(max_words, len(words)), 0, -1):
        for i in range(0, len(words) - n + 1):
            g = " ".join(words[i:i + n]).strip(" \t?!.;:«»\"'()[]")
            if g and g not in grams:
                grams.append(g)
    return grams


_GENERIC_TITLES = {
    "movie", "movies", "film", "films", "serie", "series", "série", "séries", "the", "a",
    "list", "show", "all", "who", "what", "which", "actors", "people", "photos", "pictures",
}


def is_title_candidate(gram: str) -> bool:
    """A word sequence long enough to be looked up as a title. Single short or generic
    words ("It", "Up", "Her", "Movie") would match titles everywhere and are skipped."""
    g = gram.strip()
    if g.lower() in _GENERIC_TITLES or g.isdigit():
        return False
    return len(g.split()) >= 2 or len(g) >= 5


def assertion_ids(assertion: str) -> dict:
    """The ID_MOVIE / ID_SERIE lists named in an ASSERTIONS_QUERY_RESULT string."""
    out = {"movie": set(), "serie": set()}
    a = html.unescape(assertion or "")
    for col, key in (("ID_MOVIE", "movie"), ("ID_SERIE", "serie")):
        for m in re.finditer(col + r"\s+IN\s*\(([\d,\s]+)\)", a):
            out[key].update(int(x) for x in m.group(1).split(",") if x.strip())
    return out


def build_title_glossary(question: str, rows: list, preferred_ids: dict) -> dict:
    """Decide which titles of the question the database can translate.

    rows: dicts with keys kind ('movie' or 'serie'), id, src (title in the source
    language) and dst (title in the target language), as fetched for the question's
    word sequences. A title is kept only on an EXACT match (case-insensitive) with a
    sequence of the question, so a deliberate typo ("tron ares") is never corrected
    into a real title. Homonyms are settled by the assertion ids; when they disagree
    on the target title and no assertion settles it, the title is left out, and the
    model is told to copy it verbatim. Longest titles win, and a title inside a
    longer matched title is dropped.

    Returns {source title as written in the question: target title}.
    """
    grams = {g.lower(): g for g in question_ngrams(question)}
    by_title = {}
    for r in rows:
        src = (r.get("src") or "").strip()
        dst = (r.get("dst") or "").strip()
        if not src or not dst or src.lower() not in grams or not is_title_candidate(src):
            continue
        by_title.setdefault(src.lower(), []).append(r)
    glossary = {}
    for key in sorted(by_title, key=len, reverse=True):
        if any(key in longer.lower() for longer in glossary):
            continue
        cands = by_title[key]
        preferred = [c for c in cands if c["id"] in preferred_ids.get(c["kind"], set())]
        pool = preferred or cands
        targets = {(c.get("dst") or "").strip() for c in pool}
        if len(targets) == 1:
            glossary[grams[key]] = targets.pop()
    return glossary


def translation_system_prompt(src_lang: str, dst_lang: str, glossary: dict) -> str:
    """The system prompt of phases 5 and 6: titles and names are never translated by
    the model; the only translated titles are the ones the database supplies."""
    names = {"en": "English", "fr": "French"}
    lines = [
        f"You translate evaluation questions about movies and TV series from {names[src_lang]} to {names[dst_lang]}.",
        "Return only the translation, with no explanation or surrounding quotes.",
        "Never translate the title of a movie, series, collection or any other work, nor a person's name: copy it exactly as written, spelling mistakes and missing accents included.",
        "Keep the question's own imperfections (typos, lowercase names, missing punctuation): translate the sentence, do not correct it.",
        "If the text is already in the target language, return it unchanged. Never answer the question and never refuse: always return a translation.",
    ]
    if glossary:
        lines.append("The following titles appear in the question and have an official title in the target language. Use exactly these, and translate no other title:")
        for src, dst in glossary.items():
            lines.append(f"- {src} => {dst}")
    return "\n".join(lines)



# ---------------------------------------------------------------------------
# FASTAPI-TEXT2SQL-301: run and score a subset of the bank, and compare two runs
# on it. Shared by text2sql-eval.py and the pre-flight of text2sql-eval.sh, so
# the count announced before a campaign is the set the campaign runs.
# ---------------------------------------------------------------------------

SUBSET_PRESETS = ("escalated",)


def parse_eval_ids(text: str) -> list:
    """Evaluation ids from a comma, space or newline separated text. Blank lines and
    `#` comments are ignored, so a file of ids can carry its own explanation."""
    ids = []
    for line in str(text or "").splitlines():
        line = line.split("#", 1)[0]
        for token in re.split(r"[\s,;]+", line):
            if not token:
                continue
            if not token.isdigit():
                raise ValueError(f"not an evaluation id: {token!r}")
            ids.append(int(token))
    return sorted(set(ids))


def ids_in_clause(column: str, ids) -> str:
    """`AND <column> IN (...)` for a subset; an empty subset matches nothing, never everything."""
    ids = sorted({int(i) for i in ids})
    if not ids:
        return f"AND {column} IN (-1) "
    return f"AND {column} IN ({', '.join(str(i) for i in ids)}) "


def escalated_subset(cursor, api_version_formatted: str, ee_model: str, t2s_model: str,
                     baseline_complex_model: str, late_clause: str, languages) -> dict:
    """Ids of the `escalated` preset, with the size of each half.

    The questions the baseline run escalated (COMPLEX_MODEL_USED = 1), united with the
    ones the bank declares RESOLUTION_MODE = 'complex': a declared-complex question that
    did not escalate in the baseline is exactly a case to watch. The baseline is the
    challenger's own configuration with only the entity identification model swapped, so the subset is
    the set production escalates with the same first pass (text2sql decides who
    escalates, and the retry goes back through it). `late_clause` is the caller's
    late-models predicate on alias `x`, starting with AND, as late_models_clause() returns
    it, so this function does not duplicate its rule. `cursor` must return dict rows.
    """
    langs = [l for l in languages if l in ("en", "fr")] or ["en", "fr"]
    cursor.execute(
        "SELECT DISTINCT x.ID_T2S_EVALUATION AS id FROM T_WC_T2S_EVALUATION_EXECUTION x "
        "INNER JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION = x.ID_T2S_EVALUATION "
        "WHERE x.DELETED = 0 AND e.DELETED = 0 AND x.COMPLEX_MODEL_USED = 1 "
        "AND x.API_VERSION = %s AND x.ENTITY_EXTRACTION_MODEL = %s AND x.TEXT2SQL_MODEL = %s "
        f"AND x.COMPLEX_MODEL = %s {late_clause.strip()} "
        f"AND x.LANG IN ({', '.join(['%s'] * len(langs))})",
        (api_version_formatted, ee_model, t2s_model, baseline_complex_model, *langs),
    )
    escalated = {int(r["id"]) for r in cursor.fetchall()}
    cursor.execute(
        "SELECT ID_T2S_EVALUATION AS id FROM T_WC_T2S_EVALUATION "
        "WHERE DELETED = 0 AND IS_EVAL = 1 AND RESOLUTION_MODE = 'complex'"
    )
    declared = {int(r["id"]) for r in cursor.fetchall()}
    return {
        "ids": sorted(escalated | declared),
        "escalated": len(escalated),
        "declared": len(declared),
        "declared_not_escalated": len(declared - escalated),
    }


def head_to_head(baseline_rows, challenger_rows) -> dict:
    """Compare two runs question by question on the same (id, lang) pairs.

    Each row: ID_T2S_EVALUATION, LANG, ASSERTIONS_TOTAL_SCORE, COMPLEX_MODEL_USED,
    TOTAL_PROCESSING_TIME, COMPLEX_QUESTION_PROCESSING_TIME. A pair counts in the
    comparison only when both runs scored it AND both escalated it: where the complex
    model was not called, it did nothing, and the pair would only measure the noise of
    the first pass. Those pairs are counted apart, per side, never dropped silently.
    """
    def index(rows):
        return {(int(r["ID_T2S_EVALUATION"]), r["LANG"]): r for r in rows}

    base, chal = index(baseline_rows), index(challenger_rows)
    out = {
        "only_baseline": sorted(set(base) - set(chal)),
        "only_challenger": sorted(set(chal) - set(base)),
        "not_escalated_baseline": [], "not_escalated_challenger": [], "unscored": [],
        "compared": [], "won": [], "lost": [],
        "baseline_pass": 0, "challenger_pass": 0,
        "baseline_total_time": [], "challenger_total_time": [],
        "baseline_complex_time": [], "challenger_complex_time": [],
    }
    for key in sorted(set(base) & set(chal)):
        b, c = base[key], chal[key]
        if b.get("ASSERTIONS_TOTAL_SCORE") is None or c.get("ASSERTIONS_TOTAL_SCORE") is None:
            out["unscored"].append(key)
            continue
        b_esc, c_esc = b.get("COMPLEX_MODEL_USED") == 1, c.get("COMPLEX_MODEL_USED") == 1
        if not b_esc:
            out["not_escalated_baseline"].append(key)
        if not c_esc:
            out["not_escalated_challenger"].append(key)
        if not (b_esc and c_esc):
            continue
        out["compared"].append(key)
        b_ok, c_ok = int(b["ASSERTIONS_TOTAL_SCORE"]) == 1, int(c["ASSERTIONS_TOTAL_SCORE"]) == 1
        out["baseline_pass"] += b_ok
        out["challenger_pass"] += c_ok
        if c_ok and not b_ok:
            out["won"].append(key)
        elif b_ok and not c_ok:
            out["lost"].append(key)
        for side, row in (("baseline", b), ("challenger", c)):
            for field, name in (("TOTAL_PROCESSING_TIME", "total"), ("COMPLEX_QUESTION_PROCESSING_TIME", "complex")):
                if row.get(field) is not None:
                    out[f"{side}_{name}_time"].append(float(row[field]))
    return out


def median(values):
    values = sorted(values)
    if not values:
        return None
    mid = len(values) // 2
    return values[mid] if len(values) % 2 else (values[mid - 1] + values[mid]) / 2


# --- FASTAPI-TEXT2SQL-277: image-input evaluations ----------------------------------------
# ASSERTIONS_VISION_IDENTIFICATION holds the expected identification of the picture, as JSON:
# {"type": movie|serie|person|collection|book|location|none, "id": TMDb id or null,
#  "title": ..., "original_title": ... or null, "year": ... or null, "aliases": [...] optional}.
# It is scored against `vision_evidence` of the response: the candidate the API selected,
# else the most confident one. Out of ASSERTIONS_TOTAL_SCORE, like ASSERTIONS_RESULT_SHAPE,
# so the text campaigns stay comparable; ASSERTIONS_QUERY_RESULT scores the rest of the
# pipeline (did the identified work reach the right TMDb id).

# What the vision contract calls each expected type. Books come back as `other`
# (FASTAPI-TEXT2SQL-114 has no book type), a place as `location` or `other`.
_VISION_TYPE_ACCEPTS = {
    "movie": {"movie"},
    "serie": {"serie"},
    "person": {"person"},
    "collection": {"collection"},
    "book": {"other", "book"},
    "location": {"location", "other"},
}


def normalize_title(text: Any) -> str:
    """Lowercase, accents and punctuation removed, spaces collapsed: 'Boîte noire' == 'boite noire'."""
    import unicodedata
    s = unicodedata.normalize("NFKD", str(text or ""))
    s = "".join(ch for ch in s if not unicodedata.combining(ch)).lower()
    s = re.sub(r"[^0-9a-z]+", " ", s)
    return re.sub(r"\s+", " ", s).strip()


def _title_matches(expected_names: list, value: Any) -> bool:
    """True when the predicted value names one of the expected titles.

    Exact match after normalisation, or the expected title as a whole-word prefix of the value:
    the vision model writes a book as 'Heart of Darkness, a novella by Joseph Conrad' and the
    bank keeps 'Heart of Darkness'. The reverse (value inside the expected title) is refused:
    'Alien' must not pass for 'Aliens'.
    """
    got = normalize_title(value)
    if not got:
        return False
    for name in expected_names:
        want = normalize_title(name)
        if not want:
            continue
        if got == want or got.startswith(want + " "):
            return True
    return False


def vision_prediction(response_json: Any):
    """The candidate a response stands on: `selected`, else the most confident candidate."""
    evidence = (response_json or {}).get("vision_evidence") if isinstance(response_json, dict) else None
    if not isinstance(evidence, dict):
        return None, None
    selected = evidence.get("selected")
    if isinstance(selected, dict) and selected.get("value"):
        return selected, evidence
    candidates = [c for c in (evidence.get("candidates") or []) if isinstance(c, dict) and c.get("value")]
    if candidates:
        return max(candidates, key=lambda c: float(c.get("confidence") or 0)), evidence
    return None, evidence


def score_vision_identification(assertion: Any, response_json: Any):
    """Score one image evaluation. Returns (score, detail lines); score None = not scorable.

    - expected type `none`: 1 when the API identified nothing (`authoritative_empty`, or no
      candidate at all), 0 when it named something.
    - otherwise: 1 when the prediction has an accepted type, names the title, original title or
      an alias, and, when both sides carry a year, is within one year of it.
    A response with no `vision_evidence` at all scores 0: the image was not read.
    """
    lines = []
    try:
        expected = json.loads(html.unescape(str(assertion))) if not isinstance(assertion, dict) else assertion
    except (TypeError, ValueError) as exc:
        return None, [f"ASSERTIONS_VISION_IDENTIFICATION: SKIPPED", f"Reason: assertion is not JSON ({exc})"]
    if not isinstance(expected, dict) or not expected.get("type"):
        return None, ["ASSERTIONS_VISION_IDENTIFICATION: SKIPPED", "Reason: assertion has no type"]
    exp_type = str(expected["type"]).strip().lower()
    prediction, evidence = vision_prediction(response_json)
    if evidence is None:
        lines += ["ASSERTIONS_VISION_IDENTIFICATION: FAIL", "Reason: no vision_evidence in JSON_RESULT (image not read)"]
        return 0, lines
    pred_desc = ("nothing" if prediction is None else
                 f"{prediction.get('type')}: {prediction.get('value')} {prediction.get('year') or ''} "
                 f"[{prediction.get('confidence')}]").strip()
    if exp_type == "none":
        ok = prediction is None or bool(evidence.get("authoritative_empty"))
        lines += [f"ASSERTIONS_VISION_IDENTIFICATION: {'PASS' if ok else 'FAIL'}",
                  "Expected: nothing identified", f"Got: {pred_desc}"]
        return (1 if ok else 0), lines
    names = [expected.get("title"), expected.get("original_title")] + list(expected.get("aliases") or [])
    names = [n for n in names if n]
    exp_desc = f"{exp_type}: {expected.get('title')} {expected.get('year') or ''}".strip()
    if prediction is None:
        lines += ["ASSERTIONS_VISION_IDENTIFICATION: FAIL", f"Expected: {exp_desc}", "Got: nothing identified"]
        return 0, lines
    reasons = []
    pred_type = str(prediction.get("type") or "").strip().lower()
    if pred_type not in _VISION_TYPE_ACCEPTS.get(exp_type, {exp_type}):
        reasons.append(f"type {pred_type} is not {exp_type}")
    if not _title_matches(names, prediction.get("value")):
        reasons.append("title does not match")
    exp_year, pred_year = str(expected.get("year") or ""), str(prediction.get("year") or "")
    if exp_year.isdigit() and pred_year[:4].isdigit() and abs(int(exp_year) - int(pred_year[:4])) > 1:
        reasons.append(f"year {pred_year} is not {exp_year} (+/- 1)")
    ok = not reasons
    lines += [f"ASSERTIONS_VISION_IDENTIFICATION: {'PASS' if ok else 'FAIL'}",
              f"Expected: {exp_desc}", f"Got: {pred_desc}"]
    if reasons:
        lines.append("Reason: " + "; ".join(reasons))
    return (1 if ok else 0), lines


def fixture_path(fixtures_dir: str, input_image_path: str) -> str:
    """Absolute path of a fixture, refusing anything that leaves the fixtures folder."""
    import os
    root = os.path.realpath(fixtures_dir)
    path = os.path.realpath(os.path.join(root, str(input_image_path or "")))
    if not input_image_path or os.path.commonpath([root, path]) != root:
        raise ValueError(f"INPUT_IMAGE_PATH outside the fixtures folder: {input_image_path!r}")
    return path

import os

# TEXT2SQL-EVAL-010 (2026-11-15). The API holds no OpenAI key (FASTAPI-TEXT2SQL-409): every
# client sends its own. The evaluator sends every provider key its .env holds, so a campaign is
# paid by the evaluator's accounts, whatever the model (the API keeps server keys for the other
# providers, used only when a request brings none). Values are never printed.
PROVIDER_KEY_HEADERS = (
    ("OPENAI_API_KEY", "X-OpenAI-Key"),
    ("ANTHROPIC_API_KEY", "X-Anthropic-Key"),
    ("GOOGLE_API_KEY", "X-Google-Key"),
    ("OPENROUTER_API_KEY", "X-OpenRouter-Key"),
)


def provider_key_headers(env=None):
    """The X-*-Key headers for the provider keys set in the environment (or in `env`, a dict)."""
    source = os.environ if env is None else env
    headers = {}
    for env_name, header_name in PROVIDER_KEY_HEADERS:
        value = str(source.get(env_name) or "").strip()
        if value and not value.startswith("your_"):
            headers[header_name] = value
    return headers


def provider_key_summary(env=None):
    """Which provider keys will be sent, for the start-up banner, never the values."""
    headers = provider_key_headers(env)
    return ", ".join(name for _, name in PROVIDER_KEY_HEADERS if name in headers) or "none"
