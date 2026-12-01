-- Five measures for explainer 5 (the Cinephile Bench video), all on the API 1.1.21 campaign of
-- 2026-11-30 against the 1.1.20 one:
--   1. which bench questions the 1.1.21 campaign did not run (1,245 run out of a 1,309 bench);
--   2. why French lost 0.8 point, question by question;
--   3. why five of the 21 reception evaluations (2946-2966) still fail;
--   4. how many bench questions carry a living assertion, rebuilt every night by
--      tmdb-movie-preprocess process 70 from ASSERTION_REFRESH_SQL;
--   5. how many failures return zero rows, the candidates for "real question, no data in the base".
-- "Bench" = IS_EVAL = 1, DELETED = 0, at least one scored assertion (same filter as cinephile-bench-v1.sql).
-- SELECT only: voie 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/explainer-5-measures-api-1-1-21.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- Latest live execution per question and language, for 1.1.20 and 1.1.21.
CREATE TEMPORARY TABLE t_last AS
SELECT x.ID_T2S_EVALUATION, x.LANG, x.API_VERSION, x.ASSERTIONS_TOTAL_SCORE AS SCORE,
       x.ASSERTIONS_ENTITY_EXTRACTION_SCORE AS S_ENT, x.ASSERTIONS_SQL_QUERY_SCORE AS S_SQL,
       x.ASSERTIONS_RESULT_SCORE AS S_RES,
       JSON_LENGTH(x.JSON_RESULT, '$.result') AS NB_ROWS,
       JSON_UNQUOTE(JSON_EXTRACT(x.JSON_RESULT, '$.error')) AS API_ERROR,
       x.ID_ROW
FROM T_WC_T2S_EVALUATION_EXECUTION x
JOIN (SELECT ID_T2S_EVALUATION, LANG, API_VERSION, MAX(ID_ROW) AS ID_ROW
        FROM T_WC_T2S_EVALUATION_EXECUTION
       WHERE API_VERSION IN ('001.001.020', '001.001.021') AND IFNULL(DELETED, 0) = 0
       GROUP BY ID_T2S_EVALUATION, LANG, API_VERSION) l ON l.ID_ROW = x.ID_ROW;

CREATE TEMPORARY TABLE t_bench AS
SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, DAT_CREAT, INPUT_KIND, RESOLUTION_MODE,
       ASSERTION_REFRESH_SQL, ASSERTION_REFRESH_LAST, QUESTION
FROM T_WC_T2S_EVALUATION
WHERE IS_EVAL = 1 AND DELETED = 0
  AND (IFNULL(ASSERTIONS_QUERY_RESULT, '') <> '' OR IFNULL(ASSERTIONS_ENTITY_EXTRACTION, '') <> ''
       OR IFNULL(ASSERTIONS_SQL_QUERY, '') <> '');

-- 1a. Bench size, and how much of it each language of 1.1.21 covered.
SELECT (SELECT COUNT(*) FROM t_bench) AS BENCH,
       (SELECT COUNT(*) FROM t_bench b JOIN t_last l ON l.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION
         WHERE l.API_VERSION = '001.001.021' AND l.LANG = 'en') AS RUN_EN,
       (SELECT COUNT(*) FROM t_bench b JOIN t_last l ON l.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION
         WHERE l.API_VERSION = '001.001.021' AND l.LANG = 'fr') AS RUN_FR,
       (SELECT COUNT(DISTINCT l.ID_T2S_EVALUATION) FROM t_last l
         LEFT JOIN t_bench b ON b.ID_T2S_EVALUATION = l.ID_T2S_EVALUATION
         WHERE l.API_VERSION = '001.001.021' AND b.ID_T2S_EVALUATION IS NULL) AS RUN_OUTSIDE_BENCH;

-- 1b. Bench questions with no 1.1.21 run in English, grouped by the traits that could explain it.
SELECT IFNULL(b.INPUT_KIND, 'text') AS INPUT_KIND, IFNULL(b.RESOLUTION_MODE, 'any') AS RESOLUTION_MODE,
       b.DAT_CREAT >= '2026-11-30' AS CREATED_AFTER_START,
       COUNT(*) AS MISSING, MIN(b.ID_T2S_EVALUATION) AS FIRST_ID, MAX(b.ID_T2S_EVALUATION) AS LAST_ID
FROM t_bench b
LEFT JOIN t_last l ON l.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION AND l.API_VERSION = '001.001.021' AND l.LANG = 'en'
WHERE l.ID_ROW IS NULL
GROUP BY 1, 2, 3 ORDER BY MISSING DESC;

-- 1c. The missing questions one by one.
SELECT b.ID_T2S_EVALUATION, b.ID_T2S_EVALUATION_CATEGORY AS CAT, b.DAT_CREAT, b.INPUT_KIND,
       (SELECT MAX(API_VERSION) FROM T_WC_T2S_EVALUATION_EXECUTION x
         WHERE x.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION AND IFNULL(x.DELETED, 0) = 0) AS LAST_VERSION_RUN,
       LEFT(b.QUESTION, 90) AS QUESTION
FROM t_bench b
LEFT JOIN t_last l ON l.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION AND l.API_VERSION = '001.001.021' AND l.LANG = 'en'
WHERE l.ID_ROW IS NULL
ORDER BY b.ID_T2S_EVALUATION;

-- 2a. Question by question, 1.1.20 against 1.1.21, on the questions both campaigns ran:
--     how many went up, down or stayed, per language.
SELECT a.LANG,
       COUNT(*) AS COMMON,
       SUM(a.SCORE = 1) AS PASSED_1_1_20, SUM(n.SCORE = 1) AS PASSED_1_1_21,
       SUM(a.SCORE = 1 AND n.SCORE < 1) AS LOST, SUM(a.SCORE < 1 AND n.SCORE = 1) AS GAINED
FROM t_last a
JOIN t_last n ON n.ID_T2S_EVALUATION = a.ID_T2S_EVALUATION AND n.LANG = a.LANG AND n.API_VERSION = '001.001.021'
JOIN t_bench b ON b.ID_T2S_EVALUATION = a.ID_T2S_EVALUATION
WHERE a.API_VERSION = '001.001.020'
GROUP BY a.LANG;

-- 2b. The French questions lost on 1.1.21, with the English side for comparison.
SELECT a.ID_T2S_EVALUATION, b.ID_T2S_EVALUATION_CATEGORY AS CAT,
       n.SCORE AS FR_SCORE, n.S_ENT, n.S_SQL, n.S_RES, a.NB_ROWS AS FR_ROWS_1_1_20, n.NB_ROWS AS FR_ROWS_1_1_21,
       n.API_ERROR, en.SCORE AS EN_SCORE_1_1_21,
       b.ASSERTION_REFRESH_LAST, LEFT(b.QUESTION, 90) AS QUESTION
FROM t_last a
JOIN t_last n ON n.ID_T2S_EVALUATION = a.ID_T2S_EVALUATION AND n.LANG = 'fr' AND n.API_VERSION = '001.001.021'
JOIN t_bench b ON b.ID_T2S_EVALUATION = a.ID_T2S_EVALUATION
LEFT JOIN t_last en ON en.ID_T2S_EVALUATION = a.ID_T2S_EVALUATION AND en.LANG = 'en' AND en.API_VERSION = '001.001.021'
WHERE a.API_VERSION = '001.001.020' AND a.LANG = 'fr' AND a.SCORE = 1 AND n.SCORE < 1
ORDER BY a.ID_T2S_EVALUATION;

-- 2c. Same for the French questions gained, ids only.
SELECT GROUP_CONCAT(a.ID_T2S_EVALUATION ORDER BY a.ID_T2S_EVALUATION) AS FR_GAINED
FROM t_last a
JOIN t_last n ON n.ID_T2S_EVALUATION = a.ID_T2S_EVALUATION AND n.LANG = 'fr' AND n.API_VERSION = '001.001.021'
JOIN t_bench b ON b.ID_T2S_EVALUATION = a.ID_T2S_EVALUATION
WHERE a.API_VERSION = '001.001.020' AND a.LANG = 'fr' AND a.SCORE < 1 AND n.SCORE = 1;

-- 3. The reception evaluations that fail on 1.1.21: assertions, partial scores, what came back.
SELECT e.ID_T2S_EVALUATION, l.LANG, l.SCORE, l.S_ENT, l.S_SQL, l.S_RES, l.NB_ROWS,
       e.ASSERTIONS_ENTITY_EXTRACTION, e.ASSERTIONS_SQL_QUERY, e.ASSERTIONS_QUERY_RESULT,
       e.ASSERTION_REFRESH_SQL,
       JSON_EXTRACT(x.JSON_RESULT, '$.entity_extraction') AS ENTITIES,
       JSON_EXTRACT(x.JSON_RESULT, '$.result[*].data.ID_MOVIE') AS RESULT_ID_MOVIE,
       JSON_UNQUOTE(JSON_EXTRACT(x.JSON_RESULT, '$.sql_query')) AS SQL_QUERY
FROM T_WC_T2S_EVALUATION e
JOIN t_last l ON l.ID_T2S_EVALUATION = e.ID_T2S_EVALUATION AND l.API_VERSION = '001.001.021'
JOIN T_WC_T2S_EVALUATION_EXECUTION x ON x.ID_ROW = l.ID_ROW
WHERE e.ID_T2S_EVALUATION BETWEEN 2946 AND 2966 AND l.SCORE < 1
ORDER BY e.ID_T2S_EVALUATION, l.LANG;

-- 4a. Living assertions in the bench: how many, and how fresh.
SELECT COUNT(*) AS BENCH,
       SUM(IFNULL(ASSERTION_REFRESH_SQL, '') <> '') AS LIVING,
       SUM(IFNULL(ASSERTION_REFRESH_SQL, '') <> '' AND ASSERTION_REFRESH_LAST >= NOW() - INTERVAL 1 DAY) AS REFRESHED_LAST_24H,
       SUM(IFNULL(ASSERTION_REFRESH_SQL, '') <> '' AND ASSERTION_REFRESH_LAST >= NOW() - INTERVAL 7 DAY) AS REFRESHED_LAST_7D,
       SUM(IFNULL(ASSERTION_REFRESH_SQL, '') <> '' AND ASSERTION_REFRESH_LAST IS NULL) AS NEVER_REFRESHED,
       MAX(ASSERTION_REFRESH_LAST) AS LAST_REFRESH
FROM t_bench;

-- 4b. Refresh dates of the last ten days (one day per nightly run).
SELECT DATE(ASSERTION_REFRESH_LAST) AS DAY, COUNT(*) AS LIVING_REFRESHED
FROM t_bench
WHERE IFNULL(ASSERTION_REFRESH_SQL, '') <> '' AND ASSERTION_REFRESH_LAST >= NOW() - INTERVAL 10 DAY
GROUP BY DAY ORDER BY DAY;

-- 4c. Living against static on 1.1.21: pass rate per language.
SELECT l.LANG, IFNULL(b.ASSERTION_REFRESH_SQL, '') <> '' AS LIVING,
       COUNT(*) AS QUESTIONS, SUM(l.SCORE = 1) AS PASSED, ROUND(100 * SUM(l.SCORE = 1) / COUNT(*), 1) AS PCT
FROM t_bench b JOIN t_last l ON l.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION AND l.API_VERSION = '001.001.021'
GROUP BY l.LANG, LIVING ORDER BY l.LANG, LIVING;

-- 5a. Failures on 1.1.21 by what came back: an error, zero rows, or rows judged wrong.
SELECT l.LANG,
       SUM(l.SCORE < 1) AS FAILED,
       SUM(l.SCORE < 1 AND IFNULL(l.API_ERROR, '') <> '') AS WITH_ERROR,
       SUM(l.SCORE < 1 AND IFNULL(l.API_ERROR, '') = '' AND IFNULL(l.NB_ROWS, 0) = 0) AS ZERO_ROWS,
       SUM(l.SCORE < 1 AND IFNULL(l.API_ERROR, '') = '' AND l.NB_ROWS > 0) AS ROWS_JUDGED_WRONG
FROM t_bench b JOIN t_last l ON l.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION AND l.API_VERSION = '001.001.021'
GROUP BY l.LANG;

-- 5b. Questions that return zero rows in BOTH languages on 1.1.21 without an error: the
--     strongest candidates for "the base holds no answer". The assertion shows what was expected.
SELECT b.ID_T2S_EVALUATION, b.ID_T2S_EVALUATION_CATEGORY AS CAT, b.DAT_CREAT,
       en.SCORE AS EN, fr.SCORE AS FR,
       LEFT(e.ASSERTIONS_QUERY_RESULT, 80) AS RESULT_ASSERTION,
       LEFT(b.QUESTION, 100) AS QUESTION
FROM t_bench b
JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION
JOIN t_last en ON en.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION AND en.LANG = 'en' AND en.API_VERSION = '001.001.021'
JOIN t_last fr ON fr.ID_T2S_EVALUATION = b.ID_T2S_EVALUATION AND fr.LANG = 'fr' AND fr.API_VERSION = '001.001.021'
WHERE en.SCORE < 1 AND fr.SCORE < 1
  AND IFNULL(en.NB_ROWS, 0) = 0 AND IFNULL(fr.NB_ROWS, 0) = 0
  AND IFNULL(en.API_ERROR, '') = '' AND IFNULL(fr.API_ERROR, '') = ''
ORDER BY b.ID_T2S_EVALUATION;
