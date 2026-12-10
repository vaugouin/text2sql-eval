"""Standalone check of the `error`, `error_code` and `error_worded` clauses (FASTAPI-TEXT2SQL-295).

A question the API declined used to come back with `error` "Complex entity resolution is required
before SQL generation" and no `error_code`; the web front printed it to visitors. These clauses,
and the bank-wide invariant built on the third, assert on how a question with no result says so,
never on the fact that it has none: every response below that returns rows passes.

    uv run --no-project python test-result-shape-error.py     # exits 1 on a failed case
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import result_shape_assertions as rsa

OLD = "Complex entity resolution is required before SQL generation"
# Shapes read in the 1.1.21 campaigns and on the public demo of 2026-12-07.
bare = {"error": OLD, "error_code": None, "answer": "", "representation": "table"}
bare_placeholder = {"error": "I can look up {{Movie_title1}} ({{Release_year1}}), but this database does not contain songs used in movies.",
                    "error_code": None, "representation": "table"}
clarification = {"error": "Clarification needed: the question does not identify precisely enough the film, the series or the person it is about.",
                 "error_code": "clarification_needed",
                 "answer": "Do you remember what happens in the scene with the bird or the snail?", "representation": "table"}
unanswerable = {"error": "No reliable answer: the database holds nothing that answers this question as it is asked.",
                "error_code": "unanswerable_question", "answer": "I could not find a reliable way to answer this question from the database.",
                "representation": "table"}
timeout_no = {"error": "The generated SQL query was interrupted after 60 s: it was too heavy for the database. Try a narrower question.",
              "error_code": "sql_timeout", "representation": "verdict", "summary_facts": {"verdict": "no"}}
timeout_plain = dict(timeout_no, representation="table", summary_facts=None)
rows = {"error": "", "error_code": None, "answer": "Here are the films.", "representation": "card-grid"}
verdict_no = {"error": "", "representation": "verdict", "summary_facts": {"verdict": "no"}}

bad = 0


def case(label, spec, resp, want):
    global bad
    ok, details = rsa.check_response(spec, resp)
    good = (ok == want and rsa.not_emitted(details) == 0)
    bad += not good
    print(f"{'ok ' if good else 'BAD'} {label}: overall={ok}  {details[0]['message'] if details else ''}")


WORDED = "error_worded == true"
case("bare internal sentence", WORDED, bare, False)
case("bare refusal with placeholders", WORDED, bare_placeholder, False)
case("clarification with its code", WORDED, clarification, True)
case("unanswerable with its code", WORDED, unanswerable, True)
case("a verdict No on a timeout", WORDED, timeout_no, False)
case("a timeout with no verdict", WORDED, timeout_plain, True)
case("rows and no error", WORDED, rows, True)
case("an honest verdict No, no error", WORDED, verdict_no, True)
case("no error key at all", WORDED, {}, True)
case("error_worded == false names the defect", "error_worded == false", bare, True)

SENTENCE = "error !~ Complex entity resolution"
case("the internal sentence is refused", SENTENCE, bare, False)
case("a worded error passes", SENTENCE, clarification, True)
case("rows pass", SENTENCE, rows, True)
case("case-insensitive", "error !~ complex ENTITY resolution", bare, False)
case("error =~ match", "error =~ interrupted after [0-9]+ s", timeout_plain, True)
case("a placeholder left in the error", "error !~ [{][{]", bare_placeholder, False)

case("error_code equals", "error_code == clarification_needed", clarification, True)
case("error_code differs", "error_code == clarification_needed", unanswerable, False)
case("error_code == null on a bare error", "error_code == null", bare, True)
case("error_code == null on rows", "error_code == null", rows, True)
case("error_code != sql_timeout", "error_code != sql_timeout", timeout_plain, False)
case("the two clauses of a row of the lot", WORDED + " AND " + SENTENCE, clarification, True)
case("with a shape clause", WORDED + "; representation != verdict", timeout_no, False)


def inv(label, resp, want):
    global bad
    ok, msg = rsa.check_error_invariant(resp)
    good = (ok == want)
    bad += not good
    print(f"{'ok ' if good else 'BAD'} invariant {label}: {ok}  {msg}")


inv("bare error", bare, False)
inv("worded error", unanswerable, True)
inv("verdict on an error", timeout_no, False)
inv("rows", rows, True)
inv("a 429 with its code", {"error": "Error code: 429", "error_code": "429"}, True)

for spec in ("error == boom", "error(X) !~ a", "error !~ (unclosed", "error_code =~ clar", "error_code(X) == a",
             "error_worded == maybe", "error_worded(X) == true", "error_worded =~ true"):
    try:
        rsa.parse(spec)
        bad += 1
        print(f"BAD parse accepted {spec!r}")
    except ValueError as e:
        print(f"ok  parse refused {spec!r}: {e}")
sys.exit(1 if bad else 0)
