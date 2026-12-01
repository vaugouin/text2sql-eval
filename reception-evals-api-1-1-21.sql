-- The critical reception evaluations (ids 2946-2966, TEXT2SQL-EVAL-015), written before the API knew
-- the reception tables: score on API 1.1.20 (the baseline, 1/21 in each language) against the full
-- 1.1.21 campaign of 2026-11-30, which shipped the reception support (FASTAPI-TEXT2SQL-425).
-- For explainer 5 (tests first, then the code). SELECT only: voie 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/reception-evals-api-1-1-21.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. Per API version and language: latest run per question, number of perfect scores.
SELECT x.API_VERSION, x.LANG, x.TEXT2SQL_MODEL,
       COUNT(*) AS QUESTIONS,
       SUM(x.ASSERTIONS_TOTAL_SCORE = 1) AS PASSED,
       ROUND(AVG(x.ASSERTIONS_TOTAL_SCORE), 3) AS MEAN_SCORE,
       MIN(x.TIM_EXECUTION) AS FIRST_RUN, MAX(x.TIM_EXECUTION) AS LAST_RUN
FROM T_WC_T2S_EVALUATION_EXECUTION x
JOIN (SELECT ID_T2S_EVALUATION, LANG, API_VERSION, TEXT2SQL_MODEL, MAX(ID_ROW) AS ID_ROW
        FROM T_WC_T2S_EVALUATION_EXECUTION
       WHERE ID_T2S_EVALUATION BETWEEN 2946 AND 2966 AND IFNULL(DELETED, 0) = 0
       GROUP BY ID_T2S_EVALUATION, LANG, API_VERSION, TEXT2SQL_MODEL) last ON last.ID_ROW = x.ID_ROW
GROUP BY x.API_VERSION, x.LANG, x.TEXT2SQL_MODEL
ORDER BY x.API_VERSION, x.LANG, x.TEXT2SQL_MODEL;

-- 2. Question by question on 1.1.21: score, number of rows, SQL returned.
SELECT x.ID_T2S_EVALUATION, x.LANG, e.QUESTION, x.ASSERTIONS_TOTAL_SCORE,
       JSON_LENGTH(x.JSON_RESULT, '$.result') AS NB_ROWS,
       JSON_UNQUOTE(JSON_EXTRACT(x.JSON_RESULT, '$.error')) AS API_ERROR,
       JSON_UNQUOTE(JSON_EXTRACT(x.JSON_RESULT, '$.sql_query')) AS SQL_QUERY
FROM T_WC_T2S_EVALUATION_EXECUTION x
JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION = x.ID_T2S_EVALUATION
JOIN (SELECT ID_T2S_EVALUATION, LANG, MAX(ID_ROW) AS ID_ROW
        FROM T_WC_T2S_EVALUATION_EXECUTION
       WHERE ID_T2S_EVALUATION BETWEEN 2946 AND 2966 AND API_VERSION = '001.001.021' AND IFNULL(DELETED, 0) = 0
       GROUP BY ID_T2S_EVALUATION, LANG) last ON last.ID_ROW = x.ID_ROW
ORDER BY x.ID_T2S_EVALUATION, x.LANG;
