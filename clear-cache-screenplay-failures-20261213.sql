-- Clear two wrong answers that the screenplay campaign of 2026-12-13 wrote to the cache
-- (API 1.1.21, evaluations 3001-3011 and 3035-3045, LLM-TASKS-015).
--
-- The evaluator stores every answer in the production cache, whether its assertions pass
-- or fail. Two of the 44 answers of this campaign failed and are wrong for a user:
--   3003 en  "How many scenes are in the screenplay of The Godfather?": the scene count is
--            read, but the query lists technical attributes, so it comes back on five rows;
--   3038 fr  "Combien de lieux compte le scénario du Parrain ?": the query lists the two
--            places where the story is set, not the screenplay's number of locations.
--
-- Each request writes two rows (fastapi-text2sql sql_cache.py): a raw row with the question
-- as asked (IS_ANONYMIZED = 0 or NULL) and an anonymized row where the film is replaced by
-- a placeholder (IS_ANONYMIZED = 1). The anonymized row would serve the same wrong SQL for
-- any film, so both go. The raw row is found by its text and language; its anonymized twin
-- by API version, UI language and a TIM_UPDATED within 5 seconds of the raw row (the
-- campaign ran one question at a time, and the nearest French or English neighbour is
-- 9 seconds away). The passing rows of the campaign are left alone.
--
-- Writes only T_WC_T2S_CACHE: runs under the agent account (route 1).
-- Expected: 2 raw rows and 2 anonymized rows deleted, 0 left.


DROP TEMPORARY TABLE IF EXISTS tmp_bad_raw;
CREATE TEMPORARY TABLE tmp_bad_raw AS
SELECT c.ID_ROW, e.ID_T2S_EVALUATION, c.UI_LANGUAGE, c.TIM_UPDATED
FROM T_WC_T2S_CACHE c
JOIN T_WC_T2S_EVALUATION e
  ON TRIM(c.QUESTION) COLLATE utf8mb4_unicode_ci IN (TRIM(e.QUESTION) COLLATE utf8mb4_unicode_ci, TRIM(e.QUESTION_FR) COLLATE utf8mb4_unicode_ci)
WHERE ((e.ID_T2S_EVALUATION = 3003 AND c.UI_LANGUAGE = 'en')
    OR (e.ID_T2S_EVALUATION = 3038 AND c.UI_LANGUAGE = 'fr'))
  AND c.API_VERSION = '001.001.021'
  AND c.TIM_UPDATED >= '2026-12-13'
  AND (c.IS_ANONYMIZED = 0 OR c.IS_ANONYMIZED IS NULL);

DROP TEMPORARY TABLE IF EXISTS tmp_bad_delete;
CREATE TEMPORARY TABLE tmp_bad_delete (ID_ROW int PRIMARY KEY, KIND varchar(10));
INSERT IGNORE INTO tmp_bad_delete SELECT ID_ROW, 'raw' FROM tmp_bad_raw;
INSERT IGNORE INTO tmp_bad_delete
SELECT DISTINCT a.ID_ROW, 'anonymized'
FROM T_WC_T2S_CACHE a
JOIN tmp_bad_raw r
  ON a.UI_LANGUAGE = r.UI_LANGUAGE
 AND a.TIM_UPDATED BETWEEN r.TIM_UPDATED - INTERVAL 5 SECOND AND r.TIM_UPDATED + INTERVAL 5 SECOND
WHERE a.API_VERSION = '001.001.021'
  AND a.IS_ANONYMIZED = 1;

-- 1. The rows about to go: two raw questions and their anonymized twins, nothing else.
SELECT d.KIND, c.ID_ROW, c.UI_LANGUAGE, c.TIM_UPDATED, LEFT(c.QUESTION, 110) AS QUESTION
FROM T_WC_T2S_CACHE c JOIN tmp_bad_delete d ON d.ID_ROW = c.ID_ROW
ORDER BY c.TIM_UPDATED, d.KIND DESC;

-- 2. The delete.
DELETE c FROM T_WC_T2S_CACHE c JOIN tmp_bad_delete d ON d.ID_ROW = c.ID_ROW;
SELECT ROW_COUNT() AS rows_deleted;

-- 3. Check: no row of 2026-12-13 left for these two questions (expected 0).
SELECT COUNT(*) AS bad_rows_left
FROM T_WC_T2S_CACHE c
JOIN T_WC_T2S_EVALUATION e
  ON TRIM(c.QUESTION) COLLATE utf8mb4_unicode_ci IN (TRIM(e.QUESTION) COLLATE utf8mb4_unicode_ci, TRIM(e.QUESTION_FR) COLLATE utf8mb4_unicode_ci)
WHERE ((e.ID_T2S_EVALUATION = 3003 AND c.UI_LANGUAGE = 'en')
    OR (e.ID_T2S_EVALUATION = 3038 AND c.UI_LANGUAGE = 'fr'))
  AND c.API_VERSION = '001.001.021'
  AND c.TIM_UPDATED >= '2026-12-13';

-- 4. What the cache still holds for the screenplay questions of evaluations 3003 and 3038.
SELECT e.ID_T2S_EVALUATION AS ID, c.UI_LANGUAGE AS LANG, c.TIM_UPDATED, LEFT(c.QUESTION, 80) AS QUESTION
FROM T_WC_T2S_CACHE c
JOIN T_WC_T2S_EVALUATION e
  ON TRIM(c.QUESTION) COLLATE utf8mb4_unicode_ci IN (TRIM(e.QUESTION) COLLATE utf8mb4_unicode_ci, TRIM(e.QUESTION_FR) COLLATE utf8mb4_unicode_ci)
WHERE e.ID_T2S_EVALUATION IN (3003, 3038)
  AND c.API_VERSION = '001.001.021'
ORDER BY e.ID_T2S_EVALUATION, c.UI_LANGUAGE, c.TIM_UPDATED;
