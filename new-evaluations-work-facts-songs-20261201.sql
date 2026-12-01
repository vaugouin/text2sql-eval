-- New evaluations for three more facts of movies read from Wikipedia, written 2026-12-01 before the API
-- learns them: they are expected to FAIL on the live version and to pass after it.
--   influence and homage between works (wikipedia-crawler WIKIPEDIA-CRAWLER-034): T_WC_T2S_WORK_INFLUENCE,
--     relation ids 1 influenced_by, 2 influenced, 3 homage_to, 4 parody_of, 5 references
--     (T_WC_T2S_INFLUENCE_RELATION; migration-work-facts.sql);
--   versions of a film (WIKIPEDIA-CRAWLER-035): T_WC_T2S_MOVIE_VERSION, type ids 1 theatrical,
--     2 directors_cut, 3 extended, 4 unrated, 5 censored, 6 restored, 7 alternate_ending, 8 television,
--     9 colorized, 10 re_edited (T_WC_T2S_VERSION_TYPE);
--   songs used in a film (TMDB-MOVIE-PREPROCESS-077): T_WC_T2S_SONG and T_WC_T2S_MOVIE_SONG
--     (tmdb-movie-preprocess migration-t2s-songs.sql).
-- Rule "a feature that changes the API's behaviour starts with its evaluations".
--
-- WHAT THIS FILE DOES
-- 1. Adds the category "Movies - Influence, Versions and Songs Queries" under 1 (Root English evaluations), display order 82.
-- 2. Adds 15 questions with their French twins in it, all IS_EVAL = 1.
--
-- ASSERTIONS
-- * entity_extraction: new closed-vocabulary keys Influence_relation and Version_type (like
--   Reception_label), and a new key Song_name for a song title. Their names are decided by the API
--   ticket: if they change, update these rows, not the API.
-- * sql_query: the table, and the relation or type id where the question names one. The ids are those
--   the migrations give empty tables; check them after the migrations, and correct here if they differ.
-- * query_result: floors from the pilot of 2026-12-01 (influence and versions: about a quarter of the
--   pages give a row) and from the links counted by check-songs-wikidata-coverage-20261201.txt
--   (Space Oddity and In the Air Tonight 15 works each, La Marseillaise 28). To re-measure once loaded.
-- * The last question is a regression guard: a composer's films must not read the song tables.
--
-- FLAGS: IS_SAMPLE = 1; IS_SHOWCASE = 0 (no assertion lists entity ids yet).
-- BACKSLASHES: written with ~ and turned into CHAR(92) by REPLACE, as in the production facts batch.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION_CATEGORY and T_WC_T2S_EVALUATION only, no DDL: voie 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-work-facts-songs-20261201.sql
-- Expected: 1 category and 15 questions on the first run, 0 on a rerun (NOT EXISTS guards).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

INSERT INTO T_WC_T2S_EVALUATION_CATEGORY
  (DESCRIPTION, DESCRIPTION_FR, LANG, ID_PARENT, DELETED, DISPLAY_ORDER, ID_CREATOR, DAT_CREAT, ID_OWNER, TIM_UPDATED, ID_USER_UPDATED)
SELECT 'Movies - Influence, Versions and Songs Queries', 'Films - Questions sur les influences, les versions et les chansons', NULL, 1, 0, 82, 1, CURDATE(), 1, NOW(), 1
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY
    WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries') AS guard);

-- 01. influence, both directions, of a film
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films influenced Star Wars?', 'Quels films ont influencé Star Wars ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^Star Wars$/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_WORK_INFLUENCE~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 2', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films influenced Star Wars?') AS guard);

-- 02. influence, films influenced by a film
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films were influenced by Psycho?', 'Quels films ont été influencés par Psychose ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /Psycho/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_WORK_INFLUENCE~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 2', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films were influenced by Psycho?') AS guard);

-- 03. influence, homage (relation 3)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films pay homage to Vertigo?', 'Quels films rendent hommage à Sueurs froides ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;, &quot;Influence_relation1&quot;])',
  REPLACE('(?is)(?=.*~bT_WC_T2S_WORK_INFLUENCE~b)(?=.*~bID_INFLUENCE_RELATION~s*=~s*3~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films pay homage to Vertigo?') AS guard);

-- 04. influence, parodies (relation 4)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films are parodies of other films?', 'Quels films sont des parodies d''autres films ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Influence_relation1&quot;])',
  REPLACE('(?is)(?=.*~bT_WC_T2S_WORK_INFLUENCE~b)(?=.*~bID_INFLUENCE_RELATION~s*=~s*4~b)', '~', CHAR(92)),
  'COUNT(*) &gt; 20', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films are parodies of other films?') AS guard);

-- 05. influence, references of a director (relation 5)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which Quentin Tarantino films reference other films?', 'Quels films de Quentin Tarantino font référence à d''autres films ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;, &quot;Influence_relation1&quot;]) AND matches($.Person_name1, /^Quentin Tarantino$/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_WORK_INFLUENCE~b)(?=.*~bID_INFLUENCE_RELATION~s*=~s*5~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which Quentin Tarantino films reference other films?') AS guard);

-- 06. versions, director's cut (type 2)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films have a director''s cut?', 'Quels films ont une version du réalisateur ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Version_type1&quot;])',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_VERSION~b)(?=.*~bID_VERSION_TYPE~s*=~s*2~b)', '~', CHAR(92)),
  'COUNT(*) &gt; 50', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films have a director''s cut?') AS guard);

-- 07. versions, director's cut with a runtime
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films have a director''s cut longer than three hours?', 'Quels films ont une version du réalisateur de plus de trois heures ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Version_type1&quot;])',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_VERSION~b)(?=.*~bID_VERSION_TYPE~s*=~s*2~b)(?=.*~bRUNTIME_MINUTES~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films have a director''s cut longer than three hours?') AS guard);

-- 08. versions, colorized (type 9)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which black-and-white films were colorized?', 'Quels films en noir et blanc ont été colorisés ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Version_type1&quot;])',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_VERSION~b)(?=.*~bID_VERSION_TYPE~s*=~s*9~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 5', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which black-and-white films were colorized?') AS guard);

-- 09. versions, alternate ending (type 7)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films have an alternate ending?', 'Quels films ont une fin alternative ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Version_type1&quot;])',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_VERSION~b)(?=.*~bID_VERSION_TYPE~s*=~s*7~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 10', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films have an alternate ending?') AS guard);

-- 10. versions, restored, of a decade (type 6)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which 1980s films were restored in 4K?', 'Quels films des années 1980 ont été restaurés en 4K ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Version_type1&quot;])',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_VERSION~b)(?=.*~bID_VERSION_TYPE~s*=~s*6~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 5', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which 1980s films were restored in 4K?') AS guard);

-- 11. songs, films using a song (15 works linked on 2026-12-01)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films use the song Space Oddity?', 'Quels films utilisent la chanson Space Oddity ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Song_name1&quot;]) AND matches($.Song_name1, /Space Oddity/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_SONG~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 5', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films use the song Space Oddity?') AS guard);

-- 12. songs, films using a song (15 works linked on 2026-12-01)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films feature the song In the Air Tonight?', 'Quels films utilisent la chanson In the Air Tonight ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Song_name1&quot;]) AND matches($.Song_name1, /In the Air Tonight/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_SONG~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 5', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films feature the song In the Air Tonight?') AS guard);

-- 13. songs, songs of a film
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which songs are used in Guardians of the Galaxy?', 'Quelles chansons sont utilisées dans Les Gardiens de la Galaxie ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /Guardians of the Galaxy/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_SONG~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 3', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which songs are used in Guardians of the Galaxy?') AS guard);

-- 14. songs, count (28 works linked on 2026-12-01)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'How many films use La Marseillaise?', 'Combien de films utilisent La Marseillaise ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Song_name1&quot;]) AND matches($.Song_name1, /Marseillaise/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_SONG~b)', '~', CHAR(92)),
  'COUNT(*) == 1 AND CELL(0, 0) &gt;= 10', 'result_kind == scalar; representation == number-card'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'How many films use La Marseillaise?') AS guard);

-- 15. regression guard: a composer's films must not read the song tables
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films did Hans Zimmer compose the music for?', 'Pour quels films Hans Zimmer a-t-il composé la musique ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Influence, Versions and Songs Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;]) AND matches($.Person_name1, /^Hans Zimmer$/i)',
  REPLACE('(?is)(?!.*~bT_WC_T2S_MOVIE_SONG~b)(?!.*~bT_WC_T2S_SONG~b)', '~', CHAR(92)),
  'COUNT(*) &gt; 20', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films did Hans Zimmer compose the music for?') AS guard);

SELECT e.ID_T2S_EVALUATION, e.QUESTION, e.ASSERTIONS_SQL_QUERY
FROM T_WC_T2S_EVALUATION e
JOIN T_WC_T2S_EVALUATION_CATEGORY c ON c.ID_T2S_EVALUATION_CATEGORY = e.ID_T2S_EVALUATION_CATEGORY
WHERE c.DESCRIPTION = 'Movies - Influence, Versions and Songs Queries' AND e.DELETED = 0
ORDER BY e.ID_T2S_EVALUATION;
