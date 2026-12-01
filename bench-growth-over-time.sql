-- How the Cinephile Bench grew, for explainer 5 (the bank grew with the API's features and the
-- database's scope), plus the result of the full API 1.1.21 campaign of 2026-11-30.
-- "Bench" = IS_EVAL = 1, DELETED = 0, at least one assertion (same filter as cinephile-bench-v1.sql).
-- SELECT only: voie 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/bench-growth-over-time.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. Questions created per month, and the running total, by creation date (DAT_CREAT).
--    BENCH counts today's bench only; ALL_CREATED also counts samples, retired and assertion-less rows.
SELECT IFNULL(DATE_FORMAT(DAT_CREAT, '%Y-%m'), 'no date') AS MONTH,
       SUM(IS_EVAL = 1 AND DELETED = 0
           AND (IFNULL(ASSERTIONS_QUERY_RESULT, '') <> '' OR IFNULL(ASSERTIONS_ENTITY_EXTRACTION, '') <> ''
                OR IFNULL(ASSERTIONS_SQL_QUERY, '') <> '')) AS BENCH_ADDED,
       COUNT(*) AS ALL_CREATED,
       COUNT(DISTINCT ID_T2S_EVALUATION_CATEGORY) AS CATEGORIES_TOUCHED,
       MIN(ID_T2S_EVALUATION) AS FIRST_ID, MAX(ID_T2S_EVALUATION) AS LAST_ID
FROM T_WC_T2S_EVALUATION
GROUP BY MONTH
ORDER BY MONTH;

-- 2. Same, cumulative, with the number of categories in the bench at the end of each month.
SELECT m.MONTH,
       (SELECT COUNT(*) FROM T_WC_T2S_EVALUATION e
         WHERE e.IS_EVAL = 1 AND e.DELETED = 0 AND DATE_FORMAT(e.DAT_CREAT, '%Y-%m') <= m.MONTH
           AND (IFNULL(e.ASSERTIONS_QUERY_RESULT, '') <> '' OR IFNULL(e.ASSERTIONS_ENTITY_EXTRACTION, '') <> ''
                OR IFNULL(e.ASSERTIONS_SQL_QUERY, '') <> '')) AS BENCH_CUMULATIVE,
       (SELECT COUNT(DISTINCT e.ID_T2S_EVALUATION_CATEGORY) FROM T_WC_T2S_EVALUATION e
         WHERE e.IS_EVAL = 1 AND e.DELETED = 0 AND DATE_FORMAT(e.DAT_CREAT, '%Y-%m') <= m.MONTH) AS CATEGORIES_CUMULATIVE
FROM (SELECT DISTINCT DATE_FORMAT(DAT_CREAT, '%Y-%m') AS MONTH
        FROM T_WC_T2S_EVALUATION WHERE DAT_CREAT IS NOT NULL) m
ORDER BY m.MONTH;

-- 3. Questions scored per API version (distinct evaluations with a live execution), per language:
--    the size of each campaign, a second view of the growth that does not rely on DAT_CREAT.
SELECT API_VERSION, LANG,
       COUNT(DISTINCT ID_T2S_EVALUATION) AS QUESTIONS,
       COUNT(*) AS EXECUTIONS,
       MIN(TIM_EXECUTION) AS FIRST_RUN, MAX(TIM_EXECUTION) AS LAST_RUN
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE IFNULL(DELETED, 0) = 0
GROUP BY API_VERSION, LANG
ORDER BY API_VERSION, LANG;

-- 4. The 1.1.21 campaign: per language and model, latest run per question, share of perfect scores.
SELECT x.LANG, x.TEXT2SQL_MODEL,
       COUNT(*) AS QUESTIONS,
       SUM(x.ASSERTIONS_TOTAL_SCORE = 1) AS PASSED,
       ROUND(100 * SUM(x.ASSERTIONS_TOTAL_SCORE = 1) / COUNT(*), 1) AS PCT,
       MIN(x.TIM_EXECUTION) AS FIRST_RUN, MAX(x.TIM_EXECUTION) AS LAST_RUN
FROM T_WC_T2S_EVALUATION_EXECUTION x
JOIN (SELECT ID_T2S_EVALUATION, LANG, TEXT2SQL_MODEL, MAX(ID_ROW) AS ID_ROW
        FROM T_WC_T2S_EVALUATION_EXECUTION
       WHERE API_VERSION = '001.001.021' AND IFNULL(DELETED, 0) = 0
       GROUP BY ID_T2S_EVALUATION, LANG, TEXT2SQL_MODEL) last ON last.ID_ROW = x.ID_ROW
GROUP BY x.LANG, x.TEXT2SQL_MODEL
ORDER BY x.LANG, x.TEXT2SQL_MODEL;

-- 5. Evaluation 2452 (miniseries) on 1.1.21: did it hold in both languages?
SELECT ID_ROW, LANG, TEXT2SQL_MODEL, TIM_EXECUTION, ASSERTIONS_TOTAL_SCORE,
       JSON_LENGTH(JSON_RESULT, '$.result') AS NB_ROWS,
       JSON_UNQUOTE(JSON_EXTRACT(JSON_RESULT, '$.sql_query')) AS SQL_QUERY
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE ID_T2S_EVALUATION = 2452 AND API_VERSION = '001.001.021'
ORDER BY LANG, ID_ROW;
