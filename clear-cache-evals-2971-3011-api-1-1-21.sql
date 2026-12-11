-- Clear the API 1.1.21 cache rows for evaluations 2971 to 3011 (2026-12-11).
--
-- The Wikipedia facts, songs and screenplays features were deployed on green under the
-- same API version, 1.1.21, as this morning's run of these 41 evaluations. The cache is
-- keyed by API version, so the SQL cached by that run would be served again instead of
-- the new SQL. This file deletes those rows, and only those.
--
-- Two kinds of rows serve a cached answer (fastapi-text2sql sql_cache.py):
--   1. raw rows (IS_ANONYMIZED = 0 or NULL), matched on the question text or its hash;
--   2. anonymized rows (IS_ANONYMIZED = 1), matched on the question with its entities
--      replaced by placeholders ("Which roles did {{Person_name1}} turn down?").
-- A raw row is found by its text (English or French question of the evaluation). Its
-- anonymized twin is written by the same request, so it is found by API version, UI
-- language and a TIM_UPDATED within 5 seconds of the raw row. A neighbour caught by that
-- window only loses a cache entry, which the next call rebuilds.
-- The ChromaDB embeddings cache is disabled (USE_ANONYMIZEDQUERIES_EMBEDDINGS_CACHE = False),
-- so there is nothing to clear there.
--
-- Writes only T_WC_T2S_CACHE: runs under the agent account (route 1).


DROP TEMPORARY TABLE IF EXISTS tmp_eval_raw;
CREATE TEMPORARY TABLE tmp_eval_raw AS
SELECT c.ID_ROW, e.ID_T2S_EVALUATION, c.UI_LANGUAGE, c.TIM_UPDATED
FROM T_WC_T2S_CACHE c
JOIN T_WC_T2S_EVALUATION e
  ON TRIM(c.QUESTION) COLLATE utf8mb4_unicode_ci IN (TRIM(e.QUESTION) COLLATE utf8mb4_unicode_ci, TRIM(e.QUESTION_FR) COLLATE utf8mb4_unicode_ci)
WHERE e.ID_T2S_EVALUATION BETWEEN 2971 AND 3011
  AND c.API_VERSION = '001.001.021'
  AND (c.IS_ANONYMIZED = 0 OR c.IS_ANONYMIZED IS NULL);

DROP TEMPORARY TABLE IF EXISTS tmp_eval_delete;
CREATE TEMPORARY TABLE tmp_eval_delete (ID_ROW int PRIMARY KEY, KIND varchar(10));
INSERT IGNORE INTO tmp_eval_delete SELECT ID_ROW, 'raw' FROM tmp_eval_raw;
INSERT IGNORE INTO tmp_eval_delete
SELECT DISTINCT a.ID_ROW, 'anonymized'
FROM T_WC_T2S_CACHE a
JOIN tmp_eval_raw r
  ON a.UI_LANGUAGE = r.UI_LANGUAGE
 AND a.TIM_UPDATED BETWEEN r.TIM_UPDATED - INTERVAL 5 SECOND AND r.TIM_UPDATED + INTERVAL 5 SECOND
WHERE a.API_VERSION = '001.001.021'
  AND a.IS_ANONYMIZED = 1;

-- Preview: cached raw rows per evaluation (an evaluation missing here had no cache row).
SELECT ID_T2S_EVALUATION, UI_LANGUAGE, COUNT(*) AS raw_rows
FROM tmp_eval_raw
GROUP BY ID_T2S_EVALUATION, UI_LANGUAGE
ORDER BY ID_T2S_EVALUATION, UI_LANGUAGE;

SELECT KIND, COUNT(*) AS rows_to_delete FROM tmp_eval_delete GROUP BY KIND;

-- The anonymized questions about to go, to check none is unrelated to these evaluations.
SELECT c.ID_ROW, c.UI_LANGUAGE, c.TIM_UPDATED, LEFT(c.QUESTION, 120) AS question
FROM T_WC_T2S_CACHE c JOIN tmp_eval_delete d ON d.ID_ROW = c.ID_ROW AND d.KIND = 'anonymized'
ORDER BY c.TIM_UPDATED;

DELETE c FROM T_WC_T2S_CACHE c JOIN tmp_eval_delete d ON d.ID_ROW = c.ID_ROW;
SELECT ROW_COUNT() AS rows_deleted;

-- Check: nothing left for these questions under 1.1.21.
SELECT COUNT(*) AS raw_rows_left
FROM T_WC_T2S_CACHE c
JOIN T_WC_T2S_EVALUATION e
  ON TRIM(c.QUESTION) COLLATE utf8mb4_unicode_ci IN (TRIM(e.QUESTION) COLLATE utf8mb4_unicode_ci, TRIM(e.QUESTION_FR) COLLATE utf8mb4_unicode_ci)
WHERE e.ID_T2S_EVALUATION BETWEEN 2971 AND 3011
  AND c.API_VERSION = '001.001.021';
