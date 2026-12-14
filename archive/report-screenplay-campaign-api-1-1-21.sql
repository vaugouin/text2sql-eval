-- Result of the campaign of 2026-12-12 on the screenplay questions, API 1.1.21, production
-- models (entity identification on gpt-6.2-sol): evaluations 3035 to 3045 (night share,
-- locations, interiors, share of the dialogue, themes and settings read in the screenplays;
-- first run) and 3001 to 3011 (first screenplay lot, asked again as a regression after the
-- prompt gained LOCATION_COUNT and NIGHT_SCENE_SHARE). Read-only, route 1.
-- The runs are those on or after 2026-12-12; the latest execution of each evaluation and
-- language is kept. Before this campaign the 22 runs of 3001 to 3011 all passed (2026-12-11,
-- check-screenplay-campaign-20261212-20261212.txt) and 3035 to 3045 had never run.
--   1. runs found against the 44 expected, and any evaluation and language still missing;
--   2. per evaluation and language: scores, first failure, time, question;
--   3. totals per lot and language;
--   4. assertion detail of every execution that does not pass fully.
-- API_VERSION is stored zero-padded ('001.001.021').

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

DROP TEMPORARY TABLE IF EXISTS tmp_last;
CREATE TEMPORARY TABLE tmp_last AS
SELECT ID_T2S_EVALUATION, LANG, MAX(ID_ROW) AS ID_ROW
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE (ID_T2S_EVALUATION BETWEEN 3001 AND 3011 OR ID_T2S_EVALUATION BETWEEN 3035 AND 3045)
  AND API_VERSION = '001.001.021'
  AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND TIM_EXECUTION >= '2026-12-12'
  AND (DELETED IS NULL OR DELETED = 0)
GROUP BY ID_T2S_EVALUATION, LANG;

-- 1. Runs found (44 expected) and what is missing.
SELECT COUNT(*) AS RUNS_FOUND, 44 AS RUNS_EXPECTED FROM tmp_last;

SELECT e.ID_T2S_EVALUATION AS ID_MISSING, g.LANG
FROM T_WC_T2S_EVALUATION e
CROSS JOIN (SELECT 'en' AS LANG UNION ALL SELECT 'fr') g
LEFT JOIN tmp_last l ON l.ID_T2S_EVALUATION = e.ID_T2S_EVALUATION AND l.LANG = g.LANG
WHERE (e.ID_T2S_EVALUATION BETWEEN 3001 AND 3011 OR e.ID_T2S_EVALUATION BETWEEN 3035 AND 3045)
  AND l.ID_ROW IS NULL
ORDER BY e.ID_T2S_EVALUATION, g.LANG;

-- 2. Per evaluation and language.
SELECT l.ID_T2S_EVALUATION AS ID, e.ID_T2S_EVALUATION_CATEGORY AS CAT, l.LANG,
       ROUND(x.ASSERTIONS_ENTITY_EXTRACTION_SCORE, 2) AS EE, ROUND(x.ASSERTIONS_SQL_QUERY_SCORE, 2) AS `SQL`,
       ROUND(x.ASSERTIONS_RESULT_SCORE, 2) AS RES, ROUND(x.ASSERTIONS_TOTAL_SCORE, 2) AS TOTAL,
       x.FIRST_PASS_FAILURE_CODE AS FAILURE, x.COMPLEX_MODEL_USED AS ESCALATED,
       ROUND(x.TOTAL_PROCESSING_TIME, 1) AS SECS, x.TIM_EXECUTION,
       LEFT(IF(l.LANG = 'fr', e.QUESTION_FR, e.QUESTION), 75) AS QUESTION
FROM tmp_last l
JOIN T_WC_T2S_EVALUATION_EXECUTION x ON x.ID_ROW = l.ID_ROW
JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION = l.ID_T2S_EVALUATION
ORDER BY l.ID_T2S_EVALUATION, l.LANG;

-- 3. Totals per lot and language.
SELECT IF(l.ID_T2S_EVALUATION <= 3011, '3001-3011 regression', '3035-3045 new') AS LOT, l.LANG,
       COUNT(*) AS RUNS, SUM(x.ASSERTIONS_TOTAL_SCORE = 1) AS FULL_PASS,
       ROUND(AVG(x.ASSERTIONS_TOTAL_SCORE), 2) AS TOTAL_AVG,
       ROUND(AVG(x.TOTAL_PROCESSING_TIME), 1) AS AVG_SECS,
       SUM(x.LLM_PROMPT_TOKENS) AS PROMPT_TOKENS, SUM(x.LLM_CACHED_TOKENS) AS CACHED_TOKENS,
       SUM(x.LLM_COMPLETION_TOKENS) AS COMPLETION_TOKENS
FROM tmp_last l
JOIN T_WC_T2S_EVALUATION_EXECUTION x ON x.ID_ROW = l.ID_ROW
GROUP BY LOT, l.LANG
ORDER BY LOT, l.LANG;

-- 4. Assertion detail of every execution that does not pass fully.
SELECT l.ID_T2S_EVALUATION AS ID, l.LANG, ROUND(x.ASSERTIONS_TOTAL_SCORE, 2) AS TOTAL,
       x.ASSERTIONS_RESULT_DETAILED AS DETAIL
FROM tmp_last l JOIN T_WC_T2S_EVALUATION_EXECUTION x ON x.ID_ROW = l.ID_ROW
WHERE x.ASSERTIONS_TOTAL_SCORE IS NULL OR x.ASSERTIONS_TOTAL_SCORE < 1
ORDER BY l.ID_T2S_EVALUATION, l.LANG;
