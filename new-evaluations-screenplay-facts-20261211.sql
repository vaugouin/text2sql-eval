-- New evaluations for the screenplay facts (LLM-TASKS-015), written 2026-12-11 before any of it
-- is implemented: what the screenplays can add to the API beyond the figures of evaluations 3001 to 3011.
--
-- WHAT THIS FILE DOES
-- Adds 11 questions with their French twins, all IS_EVAL = 1, in three existing categories:
--   01 to 05  two figures that need a new column of T_WC_T2S_MOVIE_SCRIPT: the share of night scenes
--             (NIGHT_SCENE_SHARE) and the number of locations (LOCATION_COUNT). Expected to FAIL today.
--   06, 07    regression guards: the share of interiors and a character's share of the dialogue, which
--             the API already computes by itself. Expected to PASS today and after.
--   08 to 11  facts that only reading the screenplays gives: a theme of the story as a topic of the
--             film, its main setting as a place of the film. Expected to FAIL today, and to pass once the
--             full extraction is loaded and its links reach the tables the API reads.
--
-- THE BASELINE. Each question was asked to the live API (1.1.21, brown) on 2026-12-11, cache writes
-- off; what it answered is written above each question. The measures come from
-- imsdb-scripts-to-tmdb: check-refresh-t2s-movie-script-dry-run-20261211.txt for 01 to 05, the
-- 20-script pilot of script_facts_pilot.py and its Opus 5.5 judge for 08 to 11.
--
-- ASSERTIONS
-- * sql_query, 01 to 07: the screenplay table and the column that carries the figure.
-- * query_result: a floor, then the figure itself on every row (NIGHT_SCENE_SHARE > 0.5), then an
--   anchor: a film or a place the answer must hold and does not hold today.
-- * 08 to 11 assert the result only: where the links are stored is not decided, the answer is.
--
-- FLAGS: IS_SAMPLE = 1 for the list questions (rule of 2026-10-31); IS_SHOWCASE = 0 for all.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only, no DDL: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-screenplay-facts-20261211.sql
-- Expected: 11 questions on the first run, 0 on a rerun (NOT EXISTS guards). Ids are AUTO_INCREMENT.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 01. FAILS today: the API divides NIGHT_SCENE_COUNT by SCENE_COUNT and finds 66 screenplays; 252 main screenplays have a share over 0.5
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which films have a screenplay set mostly at night?', 'Quels films ont un scénario qui se passe surtout de nuit ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bNIGHT_SCENE_SHARE\\b)',
  'COUNT(*) &gt;= 10 AND NIGHT_SCENE_SHARE &gt; 0.5', NULL,
  'LLM-TASKS-015. A third of the scenes of the screenplays say neither day nor night, so a night share over all the scenes misses most of the films set at night (66 found on API 1.1.21 on 2026-12-11, 252 measured). The answer must read NIGHT_SCENE_SHARE, the share over the scenes that say day or night, and every row must be over 0.5.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films have a screenplay set mostly at night?') AS guard);

-- 02. FAILS today (no share column). Measured: Collateral 56 night scenes, 5 day scenes, share 0.918
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Is the screenplay of Collateral set mostly at night?', 'Le scénario de Collatéral se passe-t-il surtout de nuit ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^Collat[ée]ral$/i)',
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bNIGHT_SCENE_SHARE\\b)',
  'COUNT(*) == 1 AND NIGHT_SCENE_SHARE &gt; 0.8', NULL,
  'LLM-TASKS-015. One film, and its night share shown: the row of Collateral with NIGHT_SCENE_SHARE (0.918 measured on 2026-12-11), not two counts left for the reader to divide.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Is the screenplay of Collateral set mostly at night?') AS guard);

-- 03. FAILS today: no column, the API lists screenplays by rating. Measured: 70 screenplays with 150 locations or more; Heat 227, Casino 223
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which screenplays have the most different locations?', 'Quels scénarios comptent le plus de lieux différents ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bLOCATION_COUNT\\b)',
  'COUNT(*) &gt;= 10 AND LOCATION_COUNT &gt;= 100 AND ID_MOVIE IN (949, 524)', NULL,
  'LLM-TASKS-015. The number of different locations named by the scene headings of a screenplay. On API 1.1.21 the question returned the screenplays in rating order, with no figure. Heat and Casino are in the first six.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which screenplays have the most different locations?') AS guard);

-- 04. FAILS today: the API counts the Wikidata places of the film (5). Measured: 170 locations in the screenplay
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'How many locations does the screenplay of The Godfather have?', 'Combien de lieux compte le scénario du Parrain ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^(The Godfather|Le Parrain)$/i)',
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bLOCATION_COUNT\\b)',
  'COUNT(*) == 1 AND LOCATION_COUNT &gt; 100', NULL,
  'LLM-TASKS-015. The locations of a screenplay are its sets, counted in its scene headings (170 for The Godfather), not the real places where the story is set: on API 1.1.21 the question answered 5, the count of T_WC_T2S_MOVIE_LOCATION.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'How many locations does the screenplay of The Godfather have?') AS guard);

-- 05. FAILS today (no column). Measured: 143 screenplays under 50 locations; Chasing Sleep 9, sex, lies, and videotape 12
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which screenplays take place in the fewest locations?', 'Quels scénarios se déroulent dans le moins de lieux ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\bLOCATION_COUNT\\b)',
  'COUNT(*) &gt;= 10 AND LOCATION_COUNT &lt; 50 AND ID_MOVIE IN (32166, 1412)', NULL,
  'LLM-TASKS-015. The ascending twin of the ranking by number of locations: a count the parser could not read is NULL and must not come first.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which screenplays take place in the fewest locations?') AS guard);

-- 06. GUARD, passes today: the API computes INT_SCENE_COUNT / SCENE_COUNT >= 0.9 by itself (14 screenplays, Chasing Sleep and Panic Room among them)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which screenplays take place almost entirely indoors?', 'Quels scénarios se déroulent presque entièrement en intérieur ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT\\b)(?=.*\\b(INT|EXT)_SCENE_COUNT\\b)',
  'COUNT(*) &gt;= 5 AND ID_MOVIE IN (32166, 4547)', NULL,
  'LLM-TASKS-015, regression guard. Every scene is inside or outside, so the share of interiors is computed from the two counts and needs no column; the night share added beside it must not change this answer.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which screenplays take place almost entirely indoors?') AS guard);

-- 07. GUARD, passes today: the API divides each character's words by the sum of its screenplay (Jules 22 %, Samuel L. Jackson first)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'What share of the dialogue does each character speak in Pulp Fiction?', 'Quelle part du dialogue revient à chaque personnage dans Pulp Fiction ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Screenplay Queries'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^Pulp Fiction$/i)',
  '(?is)(?=.*\\bT_WC_T2S_MOVIE_SCRIPT_CHARACTER\\b)(?=.*\\bDIALOGUE_WORD_COUNT\\b)(?=.*\\bSUM\\b)',
  'COUNT(*) &gt;= 5 AND ID_PERSON IN (2231, 8891)', NULL,
  'LLM-TASKS-015, regression guard. A character''s share of the dialogue is computed from DIALOGUE_WORD_COUNT over the sum of its screenplay; Samuel L. Jackson and John Travolta must be listed.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What share of the dialogue does each character speak in Pulp Fiction?') AS guard);

-- 08. FAILS today: 11 films carry the topic and Gladiator (98) is not one of them. The screenplay shows it (pilot of 2026-12-11, confirmed by the judge)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which films show gladiator fights?', 'Quels films montrent des combats de gladiateurs ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Topics Queries'),
  1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  NULL,
  'COUNT(*) &gt;= 5 AND ID_MOVIE IN (98)', NULL,
  'LLM-TASKS-015. The topics of a film come from its TMDb keywords alone, and Gladiator has no keyword for its gladiator fights. Reading its screenplay gives the link (topic gladiator fight, confidence high, graded correct by the Opus 5.5 judge). Passes once the themes read in the screenplays reach the topics the API reads.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films show gladiator fights?') AS guard);

-- 09. FAILS today: 50 rows, JFK (820) absent while the documentary JFK Revisited is there. Same source as 08
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which films are about a political assassination?', 'Quels films parlent d''un assassinat politique ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Topics Queries'),
  1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  NULL,
  'COUNT(*) &gt;= 10 AND ID_MOVIE IN (820)', NULL,
  'LLM-TASKS-015. JFK carries the topics assassination and conspiracy from its TMDb keywords, not political assassination; its screenplay gives it (confidence high, graded correct by the judge). Passes once the themes read in the screenplays reach the topics the API reads.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films are about a political assassination?') AS guard);

-- 10. FAILS today: no row, Wikidata gives the film no narrative place. The screenplay is set in Dublin (place 234), scope main
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Where is the story of Flora and Son set?', 'Où se déroule l''histoire de Flora and Son ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Where the story takes place'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^Flora and Son$/i)',
  NULL,
  'COUNT(*) &gt;= 1 AND ID_LOCATION IN (234)', NULL,
  'LLM-TASKS-015. 204 of the 1,220 films with a screenplay have no narrative place in Wikidata. Flora and Son is one; its screenplay names Dublin all through (main setting, graded correct by the judge). Passes once the settings read in the screenplays reach the places the API reads.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Where is the story of Flora and Son set?') AS guard);

-- 11. FAILS today: one row, Netherlands (the Amsterdam trip). The screenplay is set mainly in Indianapolis (place 3650)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Where is the story of The Fault in Our Stars set?', 'Où se déroule l''histoire de Nos étoiles contraires ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Where the story takes place'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^(The Fault in Our Stars|Nos [ée]toiles contraires)$/i)',
  NULL,
  'COUNT(*) &gt;= 1 AND ID_LOCATION IN (3650)', NULL,
  'LLM-TASKS-015. Wikidata gives the film the Netherlands only, where a part of the story happens; most of it happens in Indianapolis, which the screenplay names (main setting, graded correct by the judge). Passes once the settings read in the screenplays reach the places the API reads.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Where is the story of The Fault in Our Stars set?') AS guard);

SELECT e.ID_T2S_EVALUATION, c.DESCRIPTION AS CATEGORY, e.QUESTION, e.IS_SAMPLE, e.ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION e JOIN T_WC_T2S_EVALUATION_CATEGORY c ON c.ID_T2S_EVALUATION_CATEGORY = e.ID_T2S_EVALUATION_CATEGORY
WHERE e.LONG_DESC LIKE 'LLM-TASKS-015%' ORDER BY e.ID_T2S_EVALUATION;
