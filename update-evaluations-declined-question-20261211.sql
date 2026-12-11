-- Make the five declined-question evaluations (3029 to 3033, FASTAPI-TEXT2SQL-295) eligible for a
-- campaign run.
--
-- WHY. Phase 11 of the evaluator only runs a question that has at least one of the three SCORED
-- assertion columns filled (ASSERTIONS_QUERY_RESULT, ASSERTIONS_ENTITY_EXTRACTION,
-- ASSERTIONS_SQL_QUERY, or the vision one). The lot new-evaluations-declined-question-20261209.sql
-- wrote its checks in ASSERTIONS_RESULT_SHAPE only (out of score) and left the scored columns empty
-- on purpose, so the pre-flight of 2026-12-11 counted "0 eligible" and nothing ran.
--
-- WHAT. ASSERTIONS_ENTITY_EXTRACTION = 'nonempty($.question)' on the five rows: it passes as soon as
-- entity extraction returned an anonymized question, which happens before the API decides to answer
-- or decline, so it settles nothing about the answer. The real checks stay in
-- ASSERTIONS_RESULT_SHAPE, read by check-result-shape.py. Cost: these ten executions enter the
-- campaign score on entity extraction only.
--
-- ROUTING: UPDATE on T_WC_T2S_EVALUATION only: voie 1 (pv7).
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/update-evaluations-declined-question-20261211.sql
-- Expected: 5 rows changed on first run, 0 on rerun. Then:
--   EVAL_IDS=3029,3030,3031,3032,3033 API_VERSION=1.1.21 ./text2sql-eval.sh   (5 eligible per language)

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_ENTITY_EXTRACTION = 'nonempty($.question)', TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION IN (3029, 3030, 3031, 3032, 3033)
  AND DELETED = 0
  AND (ASSERTIONS_ENTITY_EXTRACTION IS NULL OR ASSERTIONS_ENTITY_EXTRACTION = '')
  AND LONG_DESC LIKE '%FASTAPI-TEXT2SQL-295%';

SELECT ROW_COUNT() AS ROWS_CHANGED;

SELECT ID_T2S_EVALUATION, IS_EVAL, ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_RESULT_SHAPE
FROM T_WC_T2S_EVALUATION
WHERE ID_T2S_EVALUATION IN (3029, 3030, 3031, 3032, 3033)
ORDER BY ID_T2S_EVALUATION;
