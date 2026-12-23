-- Evaluations on "movies like X" (FASTAPI-TEXT2SQL-457), written 2026-12-23 before the API reads T_WC_T2S_MOVIE_LIKE.
-- Today the prompt answers a named film from TMDb's T_WC_T2S_MOVIE_RECOMMENDATION, whose list for Inception starts
-- with Paycheck (6.3) and The Dark Tower (5.6).
--
-- GROUND TRUTH: check-457-movie-like-ground-truth-20261223.txt. The table is rebuilt each night by
-- tmdb-movie-preprocess (process 87), so the anchors are taken in the head of each list, from films with hundreds of
-- thousands of IMDb votes whose rating no longer moves.
--
-- WHAT THIS FILE DOES
-- 1. Strengthens 3119 "good movies like Inception" (question 99 of the explainer 6 judge campaign). Its assertion
--    only left out Paycheck and The Dark Tower. Now: the like table is read, The Matrix (1st) and Memento (14th) are
--    in, and the films under IMDb 7 at the head of either list are out, which is the "good" of the question:
--    Revolutions 6.8, The Cell 6.4, Nancy Drew 5.9, The Lawnmower Man 5.5, The Broken 5.4, Boxing Helena 4.8, and
--    TMDb's Paycheck and The Dark Tower. Any floor from 6.9 to 7.2 passes; the floor is the prompt's choice.
-- 2. Adds 5 questions with their French twins in category 50, next to 3119 and 2325, all IS_EVAL = 1:
--    01 like without a quality word, 02 the saga left out, 03 the saga asked for, 04 the fallback on a film the table
--    does not hold, 05 a guard that keeps "I just watched X" on the recommendations.
--    2325 "I just watched Chinatown, what would you recommend?" already guards the same reading and stays as it is:
--    its film, The Two Jakes, is a sequel of Chinatown and would leave a like answer.
--
-- ASSERTIONS. sql_query names the table that must be read (or must not be). Regexes are written with ~ and turned
-- into CHAR(92) by REPLACE. No entity_extraction assertion: the extraction prompt gets no new placeholder.
-- No refresh SQL anywhere: the value of these evaluations is in their NOT IN.
-- FLAGS: IS_SAMPLE = 0 on the new questions until the API answers; then 1 on 01 and 02. IS_SHOWCASE = 0.
--
-- ROUTING: one UPDATE and INSERTs on the evaluation table only, route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-457-movie-like-20261223.sql
-- Expected: 1 row updated and 5 questions on the first run; 0 and 0 on a rerun.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 3119. Strengthened (the rerun guard is the old assertion text)
UPDATE T_WC_T2S_EVALUATION SET
  ASSERTIONS_SQL_QUERY = REPLACE('(?is)~bT_WC_T2S_MOVIE_LIKE~b', '~', CHAR(92)),
  ASSERTIONS_QUERY_RESULT = 'ID_MOVIE IN (603, 77) AND ID_MOVIE NOT IN (605, 8843, 14043, 10163, 3511, 18215, 9620, 353491)',
  LONG_DESC = 'Films sharing the rarest topics of Inception (T_WC_T2S_MOVIE_LIKE), with a floor on the rating for good: The Matrix and Memento in, the head films under IMDb 7 out, and TMDb''s Paycheck and The Dark Tower.',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 3119 AND QUESTION = 'good movies like Inception'
  AND ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt; 0 AND ID_MOVIE NOT IN (9620, 353491)';

-- 01. Inception's head on 2026-12-23: The Matrix 1st, The Science of Sleep 5th, Memento 14th
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Movies like Inception', 'Des films comme Inception',
  50, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_MOVIE_LIKE~b', '~', CHAR(92)),
  'ID_MOVIE IN (603, 300, 77) AND ID_MOVIE NOT IN (9620, 353491)', NULL,
  'Like a named film, without a quality word: the like table in its own order, no rating floor. Paycheck and The Dark Tower are TMDb''s recommendations, not films like it.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Movies like Inception') AS guard);

-- 02. The Matrix's list starts with its three sequels (IS_SAME_COLLECTION = 1); Inception 7th, The Terminator 11th
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Movies similar to The Matrix', 'Des films dans le genre de Matrix',
  50, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_LIKE~b).*~bIS_SAME_COLLECTION~b', '~', CHAR(92)),
  'ID_MOVIE IN (27205, 218) AND ID_MOVIE NOT IN (604, 605, 624860)', NULL,
  'The saga left out: someone who asks for films like The Matrix knows its sequels. Reloaded, Revolutions and Resurrections head the list and must not appear.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Movies similar to The Matrix') AS guard);

-- 03. Same list, the saga asked for
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Movies like The Matrix, sequels included', 'Des films comme Matrix, suites comprises',
  50, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_MOVIE_LIKE~b', '~', CHAR(92)),
  'ID_MOVIE IN (604, 605, 27205)', NULL,
  'The saga asked for: the same list keeps its sequels.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Movies like The Matrix, sequels included') AS guard);

-- 04. A Frozen Flower (2008, 17903): 5,899 IMDb votes, so no row in the like table, and 20 TMDb recommendations.
--     Unique title in the base. If it ever passes 10,000 votes, it enters the table and this question needs another film.
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Movies like A Frozen Flower', 'Des films comme A Frozen Flower',
  50, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_MOVIE_RECOMMENDATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 5', NULL,
  'The fallback: a film under 10,000 IMDb votes has no row in the like table, so the answer comes from TMDb''s recommendations and is never empty.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Movies like A Frozen Flower') AS guard);

-- 05. guard
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'I just watched Inception, what movie would you recommend?', 'Je viens de voir Inception, quel film me recommanderiez-vous ?',
  50, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~A(?!.*~bT_WC_T2S_MOVIE_LIKE~b).*~bT_WC_T2S_MOVIE_RECOMMENDATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 5', NULL,
  'GUARD. A recommendation after a viewing stays on TMDb''s recommendations; only the like or similar wording reads the like table.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'I just watched Inception, what movie would you recommend?') AS guard);

-- Control: 3119 updated, 5 new questions, 2325 unchanged.
SELECT e.ID_T2S_EVALUATION, e.QUESTION, e.QUESTION_FR, e.IS_SAMPLE, e.ASSERTIONS_SQL_QUERY, e.ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION e
WHERE e.ID_T2S_EVALUATION IN (2325, 3119)
   OR e.QUESTION IN ('Movies like Inception', 'Movies similar to The Matrix', 'Movies like The Matrix, sequels included',
                     'Movies like A Frozen Flower', 'I just watched Inception, what movie would you recommend?')
ORDER BY e.ID_T2S_EVALUATION;
