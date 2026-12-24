-- Evaluation 2538 "Movies based on a true story" / "Films inspirés d'une histoire vraie"
-- (TMDB-MOVIE-PREPROCESS-087): the assertions now tell the right topic from the wrong one.
--
-- WHY. Until 2026-12-24 the API prompts named a topic 'true story' that does not exist. The search fell back to
-- the small topic 'real story' (28 films, first Shahid) instead of 'based on true story' (about 2,500 films), and
-- 2538 still passed: it asked only for the topic table and at least one row.
--
-- WHAT CHANGES. One row, which carries both languages (QUESTION and QUESTION_FR), so French is covered too:
--   entity extraction: one entity, Topic_name1 = "based on true story";
--   result: Schindler's List (424) and GoodFellas (769), 1st and 2nd of the right topic, absent from 'real story';
--   LONG_DESC says why. The SQL assertion does not change.
-- 2538 belongs to Cinéphile Bench v1: its fingerprint no longer matches the 2026-10-14 manifest, as expected.
--
-- UNDO: ASSERTIONS_ENTITY_EXTRACTION = '' (the admin form stores an empty string, not NULL), ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt; 0'.
-- ROUTING: one UPDATE on the evaluation table, route 1. Expected: 1 row on the first run, 0 on a rerun.
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

UPDATE T_WC_T2S_EVALUATION SET
  ASSERTIONS_ENTITY_EXTRACTION = 'seteq(entity_keys($), ["Topic_name1"]) AND matches($.Topic_name1, /^based on true story$/i)',
  ASSERTIONS_QUERY_RESULT = 'ID_MOVIE IN (424, 769)',
  LONG_DESC = 'No work is named in "based on a true story": it stays on the topic and must not be pulled into the source-work tables by the words "based on". The topic is "based on true story", not the small "real story", where the search lands when the extraction writes "true story": Schindler''s List and GoodFellas are only in the first.',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 2538 AND QUESTION = 'Movies based on a true story'
  AND COALESCE(ASSERTIONS_ENTITY_EXTRACTION, '') = ''
  AND ASSERTIONS_QUERY_RESULT IN ('COUNT(*) &gt; 0', 'COUNT(*) > 0');
SELECT ROW_COUNT() AS ROWS_UPDATED;

SELECT ID_T2S_EVALUATION, QUESTION, QUESTION_FR, IS_EVAL, IS_SAMPLE, ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, LONG_DESC
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION = 2538;

-- Other evaluations on the same topic, so that no second one is written for nothing
SELECT ID_T2S_EVALUATION, QUESTION, QUESTION_FR, IS_EVAL, IS_SAMPLE FROM T_WC_T2S_EVALUATION
WHERE COALESCE(DELETED, 0) = 0 AND (QUESTION LIKE '%true stor%' OR QUESTION LIKE '%real event%' OR QUESTION_FR LIKE '%histoire%vraie%' OR QUESTION_FR LIKE '%faits réels%');

-- Films of the wrong topic among the two anchors: expected 0
SELECT COUNT(*) AS ANCHORS_IN_REAL_STORY
FROM T_WC_T2S_MOVIE_TOPIC mt JOIN T_WC_T2S_TOPIC t ON t.ID_TOPIC = mt.ID_TOPIC
WHERE t.TOPIC_NAME = 'real story' AND mt.ID_MOVIE IN (424, 769);

-- Live 1.1.21 executions: phase 11 skips the configurations that already have one
SELECT LANG, TEXT2SQL_MODEL, COMPLEX_MODEL, EMBEDDING_MODEL, CACHE_PASS, TIM_EXECUTION, ASSERTIONS_TOTAL_SCORE
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE ID_T2S_EVALUATION = 2538 AND DELETED = 0 AND API_VERSION = '001.001.021' ORDER BY TIM_EXECUTION;
