-- State of the bank and of the stored runs before the campaign on the screenplay questions
-- (LLM-TASKS-015), on API 1.1.21: evaluations 3035 to 3045 (figures read in the screenplay,
-- themes and settings; new questions) and 3001 to 3011 (first screenplay lot, run again as a
-- regression after the prompt gained LOCATION_COUNT and NIGHT_SCENE_SHARE on 2026-12-12).
-- Read-only, route 1 (agent).
--
-- WHY. text2sql-eval.py skips an evaluation that already has a live execution for the same
-- API version, models and language: such a question is only re-scored, never asked again.
-- So the campaign needs to know which of these 22 evaluations already hold a live run (they
-- must be retired first), and whether each one is eligible at all (IS_EVAL, both wordings,
-- at least one assertion).
--   1. the bank rows: eligibility of each evaluation;
--   2. live executions per namespace (version, language, models): runs, full passes, dates,
--      cost and average time, which also give the price of the campaign;
--   3. the live executions one by one;
--   4. soft-deleted executions still stored (phase 10 of the next run hard-deletes them);
--   5. cache rows of API 1.1.21 for these questions (the API serves the latest row, so a
--      campaign that stores its answers supersedes them without a delete).
-- API_VERSION is stored zero-padded ('001.001.021').

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. Bank rows.
SELECT e.ID_T2S_EVALUATION AS ID, e.ID_T2S_EVALUATION_CATEGORY AS CAT, e.IS_EVAL, e.DELETED,
       IFNULL(e.QUESTION <> '', 0) AS HAS_EN, IFNULL(e.QUESTION_FR <> '', 0) AS HAS_FR,
       IFNULL(e.ASSERTIONS_ENTITY_EXTRACTION <> '', 0) AS A_EE,
       IFNULL(e.ASSERTIONS_SQL_QUERY <> '', 0) AS A_SQL,
       IFNULL(e.ASSERTIONS_QUERY_RESULT <> '', 0) AS A_RES,
       IFNULL(e.INPUT_KIND, 'text') AS KIND,
       LEFT(e.QUESTION, 80) AS QUESTION
FROM T_WC_T2S_EVALUATION e
WHERE e.ID_T2S_EVALUATION BETWEEN 3001 AND 3011 OR e.ID_T2S_EVALUATION BETWEEN 3035 AND 3045
ORDER BY e.ID_T2S_EVALUATION;

-- 2. Live executions per namespace.
SELECT IF(x.ID_T2S_EVALUATION <= 3011, '3001-3011', '3035-3045') AS LOT,
       x.API_VERSION, x.LANG, x.ENTITY_EXTRACTION_MODEL AS EE_MODEL, x.TEXT2SQL_MODEL AS T2S_MODEL,
       x.COMPLEX_MODEL AS CX_MODEL, x.RESULT_ENTITY_MODEL AS RE_MODEL,
       IFNULL(x.CACHE_PASS, 0) AS CACHE_PASS, IFNULL(x.FLEX_PROCESSING, 0) AS FLEX,
       COUNT(*) AS RUNS, COUNT(DISTINCT x.ID_T2S_EVALUATION) AS EVALS,
       SUM(x.ASSERTIONS_TOTAL_SCORE = 1) AS FULL_PASS,
       MIN(x.TIM_EXECUTION) AS FIRST_RUN, MAX(x.TIM_EXECUTION) AS LAST_RUN,
       ROUND(SUM(x.TOTAL_COST), 3) AS COST, ROUND(AVG(x.TOTAL_PROCESSING_TIME), 1) AS AVG_SECS
FROM T_WC_T2S_EVALUATION_EXECUTION x
WHERE (x.ID_T2S_EVALUATION BETWEEN 3001 AND 3011 OR x.ID_T2S_EVALUATION BETWEEN 3035 AND 3045)
  AND (x.DELETED IS NULL OR x.DELETED = 0)
GROUP BY LOT, x.API_VERSION, x.LANG, x.ENTITY_EXTRACTION_MODEL, x.TEXT2SQL_MODEL, x.COMPLEX_MODEL,
         x.RESULT_ENTITY_MODEL, IFNULL(x.CACHE_PASS, 0), IFNULL(x.FLEX_PROCESSING, 0)
ORDER BY LOT, x.API_VERSION, x.LANG;

-- 3. Live executions one by one.
SELECT x.ID_ROW, x.ID_T2S_EVALUATION AS ID, x.LANG, x.API_VERSION, x.TIM_EXECUTION,
       x.ASSERTIONS_TOTAL_SCORE AS TOTAL, x.FIRST_PASS_FAILURE_CODE AS FAILURE,
       ROUND(x.TOTAL_COST, 4) AS COST, ROUND(x.TOTAL_PROCESSING_TIME, 1) AS SECS
FROM T_WC_T2S_EVALUATION_EXECUTION x
WHERE (x.ID_T2S_EVALUATION BETWEEN 3001 AND 3011 OR x.ID_T2S_EVALUATION BETWEEN 3035 AND 3045)
  AND (x.DELETED IS NULL OR x.DELETED = 0)
ORDER BY x.ID_T2S_EVALUATION, x.LANG, x.TIM_EXECUTION;

-- 4. Soft-deleted executions still stored, whole table and these evaluations.
SELECT COUNT(*) AS SOFT_DELETED_ALL,
       SUM(x.ID_T2S_EVALUATION BETWEEN 3001 AND 3011 OR x.ID_T2S_EVALUATION BETWEEN 3035 AND 3045) AS SOFT_DELETED_THESE
FROM T_WC_T2S_EVALUATION_EXECUTION x
WHERE x.DELETED = 1;

-- 5. Cache rows of API 1.1.21 for these questions (raw rows, matched on the question text).
SELECT e.ID_T2S_EVALUATION AS ID, c.UI_LANGUAGE AS LANG, COUNT(*) AS RAW_ROWS,
       MIN(c.TIM_UPDATED) AS OLDEST, MAX(c.TIM_UPDATED) AS LATEST
FROM T_WC_T2S_CACHE c
JOIN T_WC_T2S_EVALUATION e
  ON TRIM(c.QUESTION) COLLATE utf8mb4_unicode_ci IN (TRIM(e.QUESTION) COLLATE utf8mb4_unicode_ci, TRIM(e.QUESTION_FR) COLLATE utf8mb4_unicode_ci)
WHERE (e.ID_T2S_EVALUATION BETWEEN 3001 AND 3011 OR e.ID_T2S_EVALUATION BETWEEN 3035 AND 3045)
  AND c.API_VERSION = '001.001.021'
  AND (c.IS_ANONYMIZED = 0 OR c.IS_ANONYMIZED IS NULL)
  AND (c.DELETED IS NULL OR c.DELETED = 0)
GROUP BY e.ID_T2S_EVALUATION, c.UI_LANGUAGE
ORDER BY e.ID_T2S_EVALUATION, c.UI_LANGUAGE;
