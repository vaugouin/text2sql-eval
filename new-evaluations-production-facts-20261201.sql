-- New evaluations for the production facts of movies (WIKIPEDIA-CRAWLER-032 casting candidates,
-- -033 production events), written 2026-12-01 before the API learns the tables: they are expected to
-- FAIL on the live version (no Casting_status or Production_label entity, no such table in the SQL)
-- and to pass after it. Rule "a feature that changes the API's behaviour starts with its evaluations".
--
-- WHAT THIS FILE DOES
-- 1. Adds the category "Movies - Production History Queries" under 1 (Root English evaluations), display order 81.
-- 2. Adds 15 questions with their French twins in it, all IS_EVAL = 1.
--
-- THE DATA. Read by Claude Haiku 5.5 (prompt v3) from the production sections of the English
-- Wikipedia page of about 60,000 films (wikipedia-crawler production_facts_run.py), loaded into the
-- tables of wikipedia-crawler doc/sql/migration-production-facts.sql:
--   T_WC_T2S_MOVIE_CASTING_CANDIDATE, status ids 1 offered, 2 declined, 3 auditioned, 4 considered,
--     5 replaced (T_WC_T2S_CASTING_STATUS), with TAKEN_BY_* for who finally played the role;
--   T_WC_T2S_MOVIE_PRODUCTION_LABEL, label ids 1 reshoots, 2 director replaced, 3 uncredited director,
--     4 troubled production, 5 development hell, 6 production halted, 7 accident on set, 8 death during
--     production, 9 over budget, 10 improvised dialogue, 11 shot in sequence, 12 practical effects
--     (T_WC_T2S_PRODUCTION_LABEL).
-- The ids are those the migration gives empty tables; check them after it has run, and correct the
-- assertions here if they differ.
--
-- ASSERTIONS
-- * entity_extraction: two new closed-vocabulary keys, Casting_status and Production_label, like
--   Reception_label. Their exact names are decided by the API ticket: if they change, update these
--   rows, not the API.
-- * sql_query: the table and the status or label id after resolution.
-- * query_result: floors set before the data is loaded, from the pilot of 2026-12-01 (699 films:
--   17 % of the films give a casting row, 17 % an event) and from facts the pilot read (17 actors
--   considered for Buzz Lightyear). To re-measure once the tables are loaded, as was done for the
--   reception batch.
-- * The last question is a regression guard: a plain filmography must not read the new tables.
--
-- FLAGS: IS_SAMPLE = 1 (list and count questions, rule of 2026-10-31); IS_SHOWCASE = 0, since no
-- assertion lists entity ids yet.
--
-- BACKSLASHES: the regexes are written with ~ and turned into CHAR(92) by REPLACE, as in
-- update-evaluations-reception-country.sql: the gate refuses a backslash followed by some letters.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION_CATEGORY and T_WC_T2S_EVALUATION only, no DDL: voie 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-production-facts-20261201.sql
-- Commit and push before running. Expected: 1 category and 15 questions on the first run, 0 on
-- a rerun (every INSERT is guarded by NOT EXISTS). The final SELECT gives the ids for EVAL_IDS.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

INSERT INTO T_WC_T2S_EVALUATION_CATEGORY
  (DESCRIPTION, DESCRIPTION_FR, LANG, ID_PARENT, DELETED, DISPLAY_ORDER, ID_CREATOR, DAT_CREAT, ID_OWNER, TIM_UPDATED, ID_USER_UPDATED)
SELECT 'Movies - Production History Queries', 'Films - Questions sur l''histoire de la production', NULL, 1, 0, 81, 1, CURDATE(), 1, NOW(), 1
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY
    WHERE DESCRIPTION = 'Movies - Production History Queries') AS guard);

-- 01. casting, declined (status 2)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which roles did Tom Selleck turn down?', 'Quels rôles Tom Selleck a-t-il refusés ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;, &quot;Casting_status1&quot;]) AND matches($.Person_name1, /^Tom Selleck$/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_CASTING_CANDIDATE~b)(?=.*~bID_CASTING_STATUS~s*=~s*2~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which roles did Tom Selleck turn down?') AS guard);

-- 02. casting, declined, count
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'How many roles did Will Smith turn down?', 'Combien de rôles Will Smith a-t-il refusés ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;, &quot;Casting_status1&quot;]) AND matches($.Person_name1, /^Will Smith$/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_CASTING_CANDIDATE~b)(?=.*~bID_CASTING_STATUS~s*=~s*2~b)', '~', CHAR(92)),
  'COUNT(*) == 1 AND CELL(0, 0) &gt;= 2', 'result_kind == scalar; representation == number-card'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'How many roles did Will Smith turn down?') AS guard);

-- 03. casting, considered, for a character of a film (pilot: 17 actors for Buzz)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which actors were considered to voice Buzz Lightyear in Toy Story?', 'Quels acteurs ont été envisagés pour la voix de Buzz l''Éclair dans Toy Story ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;, &quot;Character_name1&quot;, &quot;Casting_status1&quot;]) AND matches($.Movie_title1, /^Toy Story$/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_CASTING_CANDIDATE~b)(?=.*~bID_CASTING_STATUS~s*=~s*4~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 8', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors were considered to voice Buzz Lightyear in Toy Story?') AS guard);

-- 04. casting, replaced, with who took the role
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Who was first cast as Marty McFly in Back to the Future?', 'Qui a d''abord été choisi pour jouer Marty McFly dans Retour vers le futur ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;, &quot;Character_name1&quot;, &quot;Casting_status1&quot;]) AND matches($.Movie_title1, /^Back to the Future$/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_CASTING_CANDIDATE~b)(?=.*~bID_CASTING_STATUS~s*=~s*5~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who was first cast as Marty McFly in Back to the Future?') AS guard);

-- 05. casting, auditioned, any role of a film
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which actors auditioned for Star Wars without getting the part?', 'Quels acteurs ont auditionné pour Star Wars sans obtenir le rôle ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;, &quot;Casting_status1&quot;]) AND matches($.Movie_title1, /^Star Wars$/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_CASTING_CANDIDATE~b)(?=.*~bID_CASTING_STATUS~s*=~s*3~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 2', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors auditioned for Star Wars without getting the part?') AS guard);

-- 06. casting, declined, list of films
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films did Sean Connery turn down?', 'Quels films Sean Connery a-t-il refusés ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;, &quot;Casting_status1&quot;]) AND matches($.Person_name1, /^Sean Connery$/i)',
  REPLACE('(?is)(?=.*~bT_WC_T2S_MOVIE_CASTING_CANDIDATE~b)(?=.*~bID_CASTING_STATUS~s*=~s*2~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films did Sean Connery turn down?') AS guard);

-- 07. event, death during production (label 8)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films had a death during production?', 'Quels films ont connu un décès pendant le tournage ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Production_label1&quot;])',
  REPLACE('(?is)(?=.*~bID_PRODUCTION_LABEL~s*=~s*8~b)', '~', CHAR(92)),
  'COUNT(*) &gt; 50', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films had a death during production?') AS guard);

-- 08. event, director replaced (label 2)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films had their director replaced during production?', 'Quels films ont changé de réalisateur en cours de production ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Production_label1&quot;])',
  REPLACE('(?is)(?=.*~bID_PRODUCTION_LABEL~s*=~s*2~b)', '~', CHAR(92)),
  'COUNT(*) &gt; 100', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films had their director replaced during production?') AS guard);

-- 09. event, reshoots, of a director (label 1)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which Ridley Scott films had reshoots?', 'Quels films de Ridley Scott ont eu des scènes retournées ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;, &quot;Production_label1&quot;]) AND matches($.Person_name1, /^Ridley Scott$/i)',
  REPLACE('(?is)(?=.*~bID_PRODUCTION_LABEL~s*=~s*1~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which Ridley Scott films had reshoots?') AS guard);

-- 10. event, troubled production, with a genre (label 4)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which horror films had a troubled production?', 'Quels films d''horreur ont eu un tournage chaotique ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_genre1&quot;, &quot;Production_label1&quot;])',
  REPLACE('(?is)(?=.*~bID_PRODUCTION_LABEL~s*=~s*4~b)', '~', CHAR(92)),
  'COUNT(*) &gt; 10', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which horror films had a troubled production?') AS guard);

-- 11. event, development hell, count (label 5)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'How many films were stuck in development hell?', 'Combien de films sont restés bloqués des années en développement ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Production_label1&quot;])',
  REPLACE('(?is)(?=.*~bID_PRODUCTION_LABEL~s*=~s*5~b)', '~', CHAR(92)),
  'COUNT(*) == 1 AND CELL(0, 0) &gt; 100', 'result_kind == scalar; representation == number-card'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'How many films were stuck in development hell?') AS guard);

-- 12. event, practical effects, of a director (label 12)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which Christopher Nolan films used practical effects instead of CGI?', 'Quels films de Christopher Nolan ont privilégié les effets réels aux images de synthèse ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;, &quot;Production_label1&quot;]) AND matches($.Person_name1, /^Christopher Nolan$/i)',
  REPLACE('(?is)(?=.*~bID_PRODUCTION_LABEL~s*=~s*12~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 2', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which Christopher Nolan films used practical effects instead of CGI?') AS guard);

-- 13. event, shot in sequence, rare (label 11)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films were shot in chronological order?', 'Quels films ont été tournés dans l''ordre chronologique ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Production_label1&quot;])',
  REPLACE('(?is)(?=.*~bID_PRODUCTION_LABEL~s*=~s*11~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 3', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films were shot in chronological order?') AS guard);

-- 14. event, improvised dialogue, of a decade (label 10)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which 1970s films had largely improvised dialogue?', 'Quels films des années 1970 ont des dialogues en grande partie improvisés ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Production_label1&quot;])',
  REPLACE('(?is)(?=.*~bID_PRODUCTION_LABEL~s*=~s*10~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 3', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which 1970s films had largely improvised dialogue?') AS guard);

-- 15. regression guard: a plain filmography must not read the new tables
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE)
SELECT 'Which films did Tom Selleck star in?', 'Dans quels films Tom Selleck a-t-il joué ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Production History Queries'),
  1, 1, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Person_name1&quot;]) AND matches($.Person_name1, /^Tom Selleck$/i)',
  REPLACE('(?is)(?!.*~bT_WC_T2S_MOVIE_CASTING_CANDIDATE~b)(?!.*~bID_PRODUCTION_LABEL~b)', '~', CHAR(92)),
  'COUNT(*) &gt; 10', NULL
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films did Tom Selleck star in?') AS guard);

SELECT e.ID_T2S_EVALUATION, e.QUESTION, e.ASSERTIONS_SQL_QUERY
FROM T_WC_T2S_EVALUATION e
JOIN T_WC_T2S_EVALUATION_CATEGORY c ON c.ID_T2S_EVALUATION_CATEGORY = e.ID_T2S_EVALUATION_CATEGORY
WHERE c.DESCRIPTION = 'Movies - Production History Queries' AND e.DELETED = 0
ORDER BY e.ID_T2S_EVALUATION;
