-- New evaluations for the movie screenplays (DATA-DISTRIBUTION-005), written 2026-12-06,
-- before the API learns T_WC_T2S_MOVIE_SCRIPT and T_WC_T2S_MOVIE_SCRIPT_CHARACTER: expected to
-- FAIL on the live version (no screenplay table in the SQL) and to pass after it.
--
-- WHAT THIS FILE DOES
-- 1. Adds the category "Movies - Screenplay Queries" under 1 (Root English evaluations), display order 102.
-- 2. Adds 11 questions with their French twins in it, all IS_EVAL = 1.
--
-- THE DATA. 1,274 IMSDb screenplay pages parsed and loaded in T_WC_IMSDB_* (imsdb-scripts-to-tmdb),
-- about 1,180 linked to a TMDb movie. T2S exposes statistics only (pages, words, scenes, interiors
-- and exteriors, day and night, speaking characters, share of dialogue, lines and words per
-- character, the actor when the cue matches a cast character), never the text. Measures taken
-- on 2026-12-06 by check-screenplay-evals.sql, on parser 1.0; parser 1.1 reads more dialogue,
-- so the floors below stay valid after the reload.
--
-- ASSERTIONS
-- * entity_extraction: the usual keys (Movie_title, Person_name); no new placeholder.
-- * sql_query: the screenplay table and, when the question names a quantity, its column.
-- * query_result: a floor at or below the measure, written above each question.
-- * The last question is a regression guard: "who wrote X" stays the TMDb Writing credits.
--
-- FLAGS: IS_SAMPLE = 1 for the list questions (rule of 2026-10-31); IS_SHOWCASE = 0 for all.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION_CATEGORY and T_WC_T2S_EVALUATION only, no DDL: voie 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-screenplays-20261206.sql
-- Expected: 1 category and 11 questions on the first run, 0 on a rerun (NOT EXISTS guards).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

INSERT INTO T_WC_T2S_EVALUATION_CATEGORY
  (DESCRIPTION, DESCRIPTION_FR, LANG, ID_PARENT, DELETED, DISPLAY_ORDER, ID_CREATOR, DAT_CREAT, ID_OWNER, TIM_UPDATED, ID_USER_UPDATED)
SELECT 'Movies - Screenplay Queries', 'Films - Questions sur les scénarios', NULL, 1, 0, 102, 1, CURDATE(), 1, NOW(), 1
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY
    WHERE DESCRIPTION = 'Movies - Screenplay Queries') AS guard);

-- 01. measured 2026-12-06: Casino has a screenplay, ACE first (10,637 words, Sam 'Ace' Rothstein)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Who has the most lines in Casino?', 'Qui a le plus de répliques dans Casino ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^Casino$/i)',
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT_CHARACTER\\b)',
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who has the most lines in Casino?') AS guard);

-- 02. measured: Pulp Fiction, 44 speaking characters (JULES, VINCENT, BUTCH first)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which characters speak the most in the screenplay of Pulp Fiction?', 'Quels personnages parlent le plus dans le scénario de Pulp Fiction ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^Pulp Fiction$/i)',
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT_CHARACTER\\b)',
  'COUNT(*) &gt;= 5', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which characters speak the most in the screenplay of Pulp Fiction?') AS guard);

-- 03. measured: The Godfather, 225 scenes, about 142 pages
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'How many scenes are in the screenplay of The Godfather?', 'Combien de scènes compte le scénario du Parrain ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^(The Godfather|Le Parrain)$/i)',
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bSCENE_COUNT\\b)',
  'COUNT(*) == 1 AND CELL(0, 0) &gt; 100', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'How many scenes are in the screenplay of The Godfather?') AS guard);

-- 04. measured: about 142 pages
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'How long is the screenplay of The Godfather?', 'Quelle est la longueur du scénario du Parrain ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^(The Godfather|Le Parrain)$/i)',
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bPAGE_COUNT\\b)',
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'How long is the screenplay of The Godfather?') AS guard);

-- 05. measured: 6 Tarantino films with a screenplay (director credit)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which Quentin Tarantino screenplays have the most speaking characters?', 'Quels scénarios de Quentin Tarantino ont le plus de personnages qui parlent ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;]) AND matches($.Person_name1, /^Quentin Tarantino$/i)',
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bSPEAKING_CHARACTER_COUNT\\b)',
  'COUNT(*) &gt;= 3', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which Quentin Tarantino screenplays have the most speaking characters?') AS guard);

-- 06. measured: 1,166 screenplays with readable dialogue
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films have the most dialogue-heavy screenplays?', 'Quels films ont les scénarios les plus bavards ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  NULL,
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bDIALOGUE_SHARE\\b)',
  'COUNT(*) &gt;= 10', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films have the most dialogue-heavy screenplays?') AS guard);

-- 07. measured: 943 screenplays with at least one night scene
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which screenplays have the most night scenes?', 'Quels scénarios ont le plus de scènes de nuit ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  NULL,
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bNIGHT_SCENE_COUNT\\b)',
  'COUNT(*) &gt;= 10', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which screenplays have the most night scenes?') AS guard);

-- 08. measured: Robert De Niro's character found in 22 screenplays
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'In which screenplays does Robert De Niro''s character speak the most?', 'Dans quels scénarios le personnage de Robert De Niro parle-t-il le plus ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;]) AND matches($.Person_name1, /^Robert De Niro$/i)',
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT_CHARACTER\\b)(?=.*\\bID_PERSON\\b)',
  'COUNT(*) &gt;= 5', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'In which screenplays does Robert De Niro''s character speak the most?') AS guard);

-- 09. measured: 327 films of the 1990s with a screenplay
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films of the 1990s have a screenplay available?', 'Quels films des années 1990 ont un scénario disponible ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  NULL,
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)',
  'COUNT(*) &gt; 100', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films of the 1990s have a screenplay available?') AS guard);

-- 10. measured: about 1,180 screenplays with a page estimate
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films have the longest screenplays?', 'Quels films ont les scénarios les plus longs ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  NULL,
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)',
  'COUNT(*) &gt;= 10', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films have the longest screenplays?') AS guard);

-- 11. regression guard: the writers of a film stay the TMDb Writing credits, never the screenplay table
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Who wrote Casino?', 'Qui a écrit Casino ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^Casino$/i)',
  '(?is)^(?!.*MOVIE_SCRIPT)(?=.*\\bCREW_DEPARTMENT\\b)',
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who wrote Casino?') AS guard);

SELECT e.ID_T2S_EVALUATION, e.QUESTION, e.QUESTION_FR, e.IS_SAMPLE
FROM T_WC_T2S_EVALUATION e JOIN T_WC_T2S_EVALUATION_CATEGORY c ON c.ID_T2S_EVALUATION_CATEGORY = e.ID_T2S_EVALUATION_CATEGORY
WHERE c.DESCRIPTION = 'Movies - Screenplay Queries' ORDER BY e.ID_T2S_EVALUATION;
