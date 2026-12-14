-- Look for wrong screenplay answers stored in the production cache under API 1.1.21
-- since 2026-12-12 (LLM-TASKS-015). Read-only: runs under the agent account (route 1).
--
-- Why: until the fix of the answer-entity classifier (fastapi-text2sql e5ca0de, live on
-- brown since 2026-12-13), a question about a film's screenplay figures (scene count,
-- number of locations) could be classified as asking for technical attributes or places;
-- the guard then regenerated the query on the wrong table, and the wrong answer was
-- cached. The campaign's two cases were deleted on 2026-12-13
-- (clear-cache-screenplay-failures-20261213.sql); this looks for others asked by users,
-- by the voice agent or by other sessions between 2026-12-12 and the switch to brown.
--
-- A row is a suspect when its question speaks of a screenplay, a script, scenes, lines or
-- locations of a script, and either its SQL does not read T_WC_T2S_MOVIE_SCRIPT, or it
-- reads it but the answer entity is 'technical' or 'location' (the shape of the two
-- failures). Suspects are listed for reading, nothing is deleted here.

DROP TEMPORARY TABLE IF EXISTS tmp_screenplay_rows;
CREATE TEMPORARY TABLE tmp_screenplay_rows AS
SELECT c.ID_ROW, c.IS_ANONYMIZED, c.UI_LANGUAGE, c.TIM_UPDATED, c.RESULT_ENTITY,
       c.QUESTION, c.SQL_QUERY,
       (c.SQL_QUERY LIKE '%T_WC_T2S_MOVIE_SCRIPT%') AS READS_SCRIPT,
       (c.SQL_QUERY LIKE '%T_WC_T2S_MOVIE_SCRIPT%'
         AND c.RESULT_ENTITY IN ('technical', 'location')) AS WRONG_ENTITY_SHAPE
FROM T_WC_T2S_CACHE c
WHERE c.API_VERSION = '001.001.021'
  AND c.TIM_UPDATED >= '2026-12-12'
  AND (c.QUESTION LIKE '%screenplay%' OR c.QUESTION LIKE '%script%'
       OR c.QUESTION LIKE '%scénario%' OR c.QUESTION LIKE '%scenario%'
       OR c.QUESTION LIKE '%scene%' OR c.QUESTION LIKE '%scène%'
       OR c.QUESTION LIKE '%répliques%' OR c.QUESTION LIKE '%most lines%'
       OR c.SQL_QUERY LIKE '%T_WC_T2S_MOVIE_SCRIPT%');

-- 1. How many rows, how many suspects, by kind of row.
SELECT CASE WHEN IS_ANONYMIZED = 1 THEN 'anonymized' ELSE 'raw' END AS KIND,
       COUNT(*) AS ROWS_FOUND,
       SUM(READS_SCRIPT) AS READ_SCRIPT,
       SUM(READS_SCRIPT = 0) AS NO_SCRIPT_TABLE,
       SUM(WRONG_ENTITY_SHAPE) AS WRONG_ENTITY_SHAPE
FROM tmp_screenplay_rows
GROUP BY KIND;

-- 2. The suspects, to read one by one (a theme question answered by topics without the
--    script table can be right: the reading decides, not the flag).
SELECT ID_ROW, IS_ANONYMIZED AS ANON, UI_LANGUAGE AS LANG, TIM_UPDATED, RESULT_ENTITY,
       READS_SCRIPT, WRONG_ENTITY_SHAPE,
       LEFT(QUESTION, 100) AS QUESTION,
       LEFT(REPLACE(REPLACE(SQL_QUERY, '\n', ' '), '\r', ' '), 300) AS SQL_START
FROM tmp_screenplay_rows
WHERE READS_SCRIPT = 0 OR WRONG_ENTITY_SHAPE = 1
ORDER BY TIM_UPDATED;

-- 3. The rows that look right, for the record (question and answer entity only).
SELECT ID_ROW, IS_ANONYMIZED AS ANON, UI_LANGUAGE AS LANG, TIM_UPDATED, RESULT_ENTITY,
       LEFT(QUESTION, 100) AS QUESTION
FROM tmp_screenplay_rows
WHERE READS_SCRIPT = 1 AND WRONG_ENTITY_SHAPE = 0
ORDER BY TIM_UPDATED;
