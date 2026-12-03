-- The Cinephile Bench question by question, for the animated wall of explainer 5: one row per bench
-- question, with its pass or fail in each language on API 1.1.21 (campaign of 2026-11-30) and on 1.1.20,
-- so the video draws the real bench instead of an illustration (one tile per question and language).
-- "Bench" = IS_EVAL = 1, DELETED = 0, at least one scored assertion (same filter as cinephile-bench-v1.sql).
-- A score is the latest live execution of that question, language and API version; NULL = not run
-- (the 64 image questions ran on 1.1.20 only, since text2sql-eval.sh defaults to INPUT_KIND=text).
-- Tabs and line breaks inside the questions are turned into spaces, so each question stays on one line.
-- SELECT only: voie 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/explainer-5-wall-per-question.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- Latest live execution per question, language and API version, for 1.1.20 and 1.1.21.
CREATE TEMPORARY TABLE t_last AS
SELECT x.ID_T2S_EVALUATION, x.LANG, x.API_VERSION, x.ASSERTIONS_TOTAL_SCORE AS SCORE,
       JSON_LENGTH(x.JSON_RESULT, '$.result') AS NB_ROWS
FROM T_WC_T2S_EVALUATION_EXECUTION x
JOIN (SELECT ID_T2S_EVALUATION, LANG, API_VERSION, MAX(ID_ROW) AS ID_ROW
        FROM T_WC_T2S_EVALUATION_EXECUTION
       WHERE API_VERSION IN ('001.001.020', '001.001.021') AND IFNULL(DELETED, 0) = 0
       GROUP BY ID_T2S_EVALUATION, LANG, API_VERSION) l ON l.ID_ROW = x.ID_ROW;

-- First API version that ever scored the question: when its tile joins the wall.
CREATE TEMPORARY TABLE t_first AS
SELECT ID_T2S_EVALUATION, MIN(API_VERSION) AS FIRST_API_VERSION
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE IFNULL(DELETED, 0) = 0
GROUP BY ID_T2S_EVALUATION;

-- 1. Totals, to check the wall against the study (1,309 bench questions; 1,245 text run on 1.1.21).
SELECT COUNT(*) AS BENCH,
       SUM(IFNULL(e.INPUT_KIND, 'text') = 'image') AS IMAGE_QUESTIONS,
       SUM(IFNULL(e.ASSERTION_REFRESH_SQL, '') <> '') AS LIVING
FROM T_WC_T2S_EVALUATION e
WHERE e.IS_EVAL = 1 AND e.DELETED = 0
  AND (IFNULL(e.ASSERTIONS_QUERY_RESULT, '') <> '' OR IFNULL(e.ASSERTIONS_ENTITY_EXTRACTION, '') <> ''
       OR IFNULL(e.ASSERTIONS_SQL_QUERY, '') <> '');

-- 2. The wall: one row per bench question, in category display order, then id.
SELECT e.ID_T2S_EVALUATION AS ID,
       e.ID_T2S_EVALUATION_CATEGORY AS CAT,
       c.DISPLAY_ORDER AS CAT_ORDER,
       REPLACE(REPLACE(REPLACE(c.DESCRIPTION, CHAR(9), ' '), CHAR(10), ' '), CHAR(13), ' ') AS CAT_EN,
       IFNULL(e.INPUT_KIND, 'text') AS KIND,
       IFNULL(e.ASSERTION_REFRESH_SQL, '') <> '' AS LIVING,
       e.DAT_CREAT,
       f.FIRST_API_VERSION,
       en21.SCORE AS EN_121, fr21.SCORE AS FR_121,
       en21.NB_ROWS AS EN_ROWS_121, fr21.NB_ROWS AS FR_ROWS_121,
       en20.SCORE AS EN_120, fr20.SCORE AS FR_120,
       REPLACE(REPLACE(REPLACE(e.QUESTION, CHAR(9), ' '), CHAR(10), ' '), CHAR(13), ' ') AS QUESTION,
       REPLACE(REPLACE(REPLACE(e.QUESTION_FR, CHAR(9), ' '), CHAR(10), ' '), CHAR(13), ' ') AS QUESTION_FR,
       e.INPUT_IMAGE_PATH
FROM T_WC_T2S_EVALUATION e
LEFT JOIN T_WC_T2S_EVALUATION_CATEGORY c ON c.ID_T2S_EVALUATION_CATEGORY = e.ID_T2S_EVALUATION_CATEGORY
LEFT JOIN t_first f ON f.ID_T2S_EVALUATION = e.ID_T2S_EVALUATION
LEFT JOIN t_last en21 ON en21.ID_T2S_EVALUATION = e.ID_T2S_EVALUATION AND en21.LANG = 'en' AND en21.API_VERSION = '001.001.021'
LEFT JOIN t_last fr21 ON fr21.ID_T2S_EVALUATION = e.ID_T2S_EVALUATION AND fr21.LANG = 'fr' AND fr21.API_VERSION = '001.001.021'
LEFT JOIN t_last en20 ON en20.ID_T2S_EVALUATION = e.ID_T2S_EVALUATION AND en20.LANG = 'en' AND en20.API_VERSION = '001.001.020'
LEFT JOIN t_last fr20 ON fr20.ID_T2S_EVALUATION = e.ID_T2S_EVALUATION AND fr20.LANG = 'fr' AND fr20.API_VERSION = '001.001.020'
WHERE e.IS_EVAL = 1 AND e.DELETED = 0
  AND (IFNULL(e.ASSERTIONS_QUERY_RESULT, '') <> '' OR IFNULL(e.ASSERTIONS_ENTITY_EXTRACTION, '') <> ''
       OR IFNULL(e.ASSERTIONS_SQL_QUERY, '') <> '')
ORDER BY c.DISPLAY_ORDER, e.ID_T2S_EVALUATION;
