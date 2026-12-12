-- New evaluations for the song performers and usages, written 2026-12-12 before the API learns them
-- (rule "a feature that changes the API's behaviour starts with its evaluations"). Expected to FAIL
-- on the live version and to pass once fastapi-text2sql reads the columns that process 77 of
-- tmdb-movie-preprocess (TMDB-MOVIE-PREPROCESS-077, migration-077-song-performer.sql) adds:
--   T_WC_T2S_SONG.PERFORMER_NAME and T_WC_T2S_SONG_PERFORMER (Wikidata P175, ID_PERSON for a person),
--   USAGE_CODE and PAGE_PERFORMER on T_WC_T2S_MOVIE_SONG / T_WC_T2S_SERIE_SONG,
--   and, as now, PERFORMER and USAGE_CODE of T_WC_T2S_WIKIPEDIA_SONG for the rows not matched.
--
-- WHAT THIS FILE DOES
-- Adds 6 questions with their French twins to the category of the songs of 2996-3000 (74), all IS_EVAL = 1, IS_SAMPLE = 1, IS_SHOWCASE = 0.
--
-- GROUND TRUTH (check-song-performer-evals-ground-truth-20261212.txt, before the process ran, so floors):
-- * Queen and The Beatles are T2S groups (308, 202), David Bowie a T2S person (7487): the extraction
--   names a band as Group_name and a singer as Person_name, so the EE accepts either key for Queen.
-- * Films with a Queen song: 12 through the song items, 30 through the text of the pages; Wayne's
--   World (8872, Bohemian Rhapsody) and Shaun of the Dead (747, Don't Stop Me Now) in both.
-- * Films with a David Bowie song: 14 through the items, 75 through the text.
-- * The Beatles: 121 text rows over 28 films. Le Freak over the end credits: 3 films.
-- * Wayne's World: 8 songs on its page, with their performer.
-- * The last question is a guard: an actor's films stay credits, never the song tables.
--
-- SQL ASSERTIONS: a performer question must read both sources, the matched song items
-- (T_WC_T2S_SONG_PERFORMER or PERFORMER_NAME) and the page text (T_WC_T2S_WIKIPEDIA_SONG).
-- BACKSLASHES: written with ~ and turned into CHAR(92) by REPLACE, as in the earlier batches.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-song-performers-20261212.sql
-- Expected: 6 rows on the first run, 0 on a rerun (NOT EXISTS guards).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;
-- The category of 2996 (Which films use the song Space Oddity?): its description was renamed after the
-- batch of 2026-12-01, so it is found through that evaluation rather than by name.
SET @cat := (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION = 2996);
SELECT @cat AS CATEGORY, (SELECT DESCRIPTION FROM T_WC_T2S_EVALUATION_CATEGORY WHERE ID_T2S_EVALUATION_CATEGORY = @cat) AS DESCRIPTION;

-- 01. films that use a band's songs
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films use a Queen song?', 'Quels films utilisent une chanson de Queen ?', @cat, 1, 1, 0, 0, CURDATE(), 1, 1,
  '(seteq(entity_keys($), [&quot;Group_name1&quot;]) AND matches($.Group_name1, /^Queen$/i)) OR (seteq(entity_keys($), [&quot;Person_name1&quot;]) AND matches($.Person_name1, /^Queen$/i))',
  REPLACE('(?is)(?=.*~b(T_WC_T2S_SONG_PERFORMER|PERFORMER_NAME)~b)(?=.*~bT_WC_T2S_WIKIPEDIA_SONG~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 20 AND ID_MOVIE IN (8872, 747)', NULL
FROM DUAL WHERE @cat IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films use a Queen song?') AS guard);

-- 02. count of films that use a singer's songs
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'How many films use a David Bowie song?', 'Combien de films utilisent une chanson de David Bowie ?', @cat, 1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;]) AND matches($.Person_name1, /^David Bowie$/i)',
  REPLACE('(?is)(?=.*~b(T_WC_T2S_SONG_PERFORMER|PERFORMER_NAME)~b)(?=.*~bT_WC_T2S_WIKIPEDIA_SONG~b)', '~', CHAR(92)),
  'COUNT(*) == 1 AND CELL(0, 0) &gt;= 60', 'result_kind == scalar; representation == number-card'
FROM DUAL WHERE @cat IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'How many films use a David Bowie song?') AS guard);

-- 03. a band's songs used in films (rows of songs)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which Beatles songs are used in films?', 'Quelles chansons des Beatles sont utilisées dans des films ?', @cat, 1, 1, 0, 0, CURDATE(), 1, 1,
  '(seteq(entity_keys($), [&quot;Group_name1&quot;]) AND matches($.Group_name1, /Beatles/i)) OR (seteq(entity_keys($), [&quot;Person_name1&quot;]) AND matches($.Person_name1, /Beatles/i))',
  REPLACE('(?is)(?=.*~b(T_WC_T2S_SONG_PERFORMER|PERFORMER_NAME)~b)(?=.*~bT_WC_T2S_WIKIPEDIA_SONG~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 10', NULL
FROM DUAL WHERE @cat IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which Beatles songs are used in films?') AS guard);

-- 04. a song used in a given way (end credits)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films play Le Freak over the end credits?', 'Quels films passent Le Freak au générique de fin ?', @cat, 1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Song_name1&quot;]) AND matches($.Song_name1, /^Le Freak$/i)',
  REPLACE('(?is)(?=.*~bUSAGE_CODE~b)(?=.*end_credits)', '~', CHAR(92)),
  'COUNT(*) &gt;= 2', NULL
FROM DUAL WHERE @cat IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films play Le Freak over the end credits?') AS guard);

-- 05. the songs of a film with their performer
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Who performs the songs used in Wayne''s World?', 'Qui interprète les chansons utilisées dans Wayne''s World ?', @cat, 1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /Wayne.s World/i)',
  REPLACE('(?is)(?=.*~bPERFORMER(_NAME)?~b)(?=.*~bT_WC_T2S_MOVIE_SONG~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 5', NULL
FROM DUAL WHERE @cat IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who performs the songs used in Wayne''s World?') AS guard);

-- 06. guard: a singer who acts keeps his acting credits
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films did David Bowie act in?', 'Dans quels films David Bowie a-t-il joué ?', @cat, 1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;]) AND matches($.Person_name1, /^David Bowie$/i)',
  REPLACE('(?is)(?!.*~bT_WC_T2S_(MOVIE_|SERIE_|WIKIPEDIA_)?SONG(_PERFORMER)?~b)', '~', CHAR(92)),
  'ID_MOVIE IN (13597, 1124)', NULL
FROM DUAL WHERE @cat IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films did David Bowie act in?') AS guard);

SELECT ID_T2S_EVALUATION, QUESTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT FROM T_WC_T2S_EVALUATION
WHERE QUESTION IN ('Which films use a Queen song?', 'How many films use a David Bowie song?', 'Which Beatles songs are used in films?',
                   'Which films play Le Freak over the end credits?', 'Who performs the songs used in Wayne''s World?',
                   'Which films did David Bowie act in?')
ORDER BY ID_T2S_EVALUATION;

-- Check of the ids named in the guard's assertion.
SELECT ID_MOVIE, MOVIE_TITLE, RELEASE_YEAR FROM T_WC_T2S_MOVIE WHERE ID_MOVIE IN (13597, 1124, 8872, 747);
