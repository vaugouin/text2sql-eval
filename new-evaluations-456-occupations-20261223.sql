-- Evaluations on the occupations of persons (FASTAPI-TEXT2SQL-456), written 2026-12-23
-- before the API can read the occupation tables: today it refuses any SQL that names them.
--
-- BEFORE RUNNING, both done on 2026-12-23
-- 1. check-456-occupations-ground-truth.sql and check-456-painters-wrestlers.sql played on pv7, floors and anchors
--    set from their results.
-- 2. Baseline on the live API 1.1.21, cache off: the 11 first questions fail in both languages, the 4 guards pass.
--
-- WHAT THIS FILE DOES
-- 1. Adds the category "People - Occupations" under 78 (People).
-- 2. Adds 15 questions with their French twins, all IS_EVAL = 1: 11 that need the occupations, then 4 guards
--    that must never read them.
-- Two existing evaluations change later, once the feature answers, because their assertions are too weak or
-- come from the model's memory: 2323 "List all professions" passes today with technical formats (COUNT(*) > 0),
-- 2288 "actors that had previously a career in the circus" stays as it is: none of its four persons has a circus
-- occupation in Wikidata, so the stronger model keeps answering it and the second pass must not open on it.
--
-- The rest of the guards is already in the bank: 67 Composer Frederic Chopin, 101 and 2205 Japanese directors,
-- 467 English writers, 773 Author Mary Shelley, 2692 King of Pop, 3021 singer of Queen, 3078 Tom Hanks movies.
--
-- ASSERTIONS. sql_query: the link table is read, or neither table is. Regexes are written with ~ and turned into
-- CHAR(92) by REPLACE. No entity_extraction assertion: the extraction prompt gets no new placeholder.
-- FLAGS: IS_SAMPLE = 0 everywhere while the API cannot answer. Once it can, set it to 1 on questions 01, 03, 04, 06
-- and 08, which a visitor may try. IS_SHOWCASE = 0.
--
-- ROUTING: INSERTs on the evaluation tables only, route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-456-occupations-20261223.sql
-- Expected: 1 category and 15 questions on the first run, 0 on a rerun (NOT EXISTS guards).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

INSERT INTO T_WC_T2S_EVALUATION_CATEGORY
  (DESCRIPTION, DESCRIPTION_FR, LANG, ID_PARENT, DELETED, DISPLAY_ORDER, ID_CREATOR, DAT_CREAT, ID_OWNER, TIM_UPDATED, ID_USER_UPDATED)
SELECT 'People - Occupations', 'Personnes - Métiers', NULL, 78, 0, 45, 1, CURDATE(), 1, NOW(), 1
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY
    WHERE DESCRIPTION = 'People - Occupations') AS guard);

-- 01. 15 occupations on 2026-12-22
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'What are the occupations of Clint Eastwood?', 'Quels sont les métiers de Clint Eastwood ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 10', NULL,
  'An attribute question: it names no trade, so only the word occupation can lead to the table. Politician and mayor are in no credit.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What are the occupations of Clint Eastwood?') AS guard);

-- 02. politician and governor
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Was Arnold Schwarzenegger a politician?', 'Arnold Schwarzenegger a-t-il été un homme politique ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 1', NULL,
  'A yes or no question about a trade no department and no credit holds.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Was Arnold Schwarzenegger a politician?') AS guard);

-- 03. 3,098 before any limit; Schwarzenegger ranks 7th and Eastwood 8th by popularity on 2026-12-23
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Actors who were also politicians', 'Acteurs qui ont aussi été des hommes politiques',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 20 AND ID_PERSON IN (1100)', NULL,
  'A film job and another trade in one question: the actors stay on the department, the politicians on the occupation.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Actors who were also politicians') AS guard);

-- 04. painters and not photographers: a still-photography credit is a fair answer to the latter. 583 before any limit;
--     Kurosawa (5026) ranks 3rd and Lynch (5602) 4th by popularity on 2026-12-23
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Directors who are also painters', 'Réalisateurs qui sont aussi peintres',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 20 AND ID_PERSON IN (5026, 5602)', NULL,
  'Same mix with directors, on a trade that no department and no credit holds.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Directors who are also painters') AS guard);

-- 05. 1,256 before any limit on 2026-12-23
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Actors who are both singers and dancers', 'Acteurs qui sont à la fois chanteurs et danseurs',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 20', NULL,
  'Two other trades held by the same person: two links, not one link with two names.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Actors who are both singers and dancers') AS guard);

-- 06. 6,437 movies when any cast credit counts, The Godfather first: starring needs a limit on the billing order.
--     2,386 when a wrestler is billed first, 3,281 up to third: They Live (8337) is in both, The Godfather (238) in neither.
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Movies starring a professional wrestler', 'Films avec un catcheur professionnel',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)(?=.*~bT_WC_T2S_PERSON_OCCUPATION~b).*~bDISPLAY_ORDER~s*(?:&lt;|BETWEEN)', '~', CHAR(92)),
  'COUNT(*) &gt;= 20 AND ID_MOVIE IN (8337) AND ID_MOVIE NOT IN (238)', NULL,
  'The trade is the performer''s, not the character''s. Starring means a leading role: the SQL must limit the billing order (DISPLAY_ORDER), or any bit part counts.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Movies starring a professional wrestler') AS guard);

-- 07. 9,214 before any limit on 2026-12-23
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Films directed by a journalist', 'Films réalisés par un journaliste',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 20', NULL,
  'The verb stays on the credits (Director), the trade goes to the occupation.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Films directed by a journalist') AS guard);

-- 08. 244 persons born in France on 2026-12-23
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'List French novelists', 'Liste des romanciers français',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 20', NULL,
  'Novelist is narrower than the Writing department, which also holds the screenwriters.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'List French novelists') AS guard);

-- 09. 3,951 on 2026-12-22
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'How many politicians are in the database?', 'Combien de personnalités politiques y a-t-il dans la base ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'CELL(0, 0) &gt;= 3000', NULL,
  'A count over the occupation, with a floor since the table is rebuilt each night.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'How many politicians are in the database?') AS guard);

-- 10. 7 on 2026-12-22: film director, screenwriter, film producer, director, cinematographer, film editor, photographer
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which occupations do Agnès Varda and Stanley Kubrick have in common?', 'Quels métiers Agnès Varda et Stanley Kubrick ont-ils en commun ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 5 AND COUNT(*) &lt;= 10', NULL,
  'An intersection of two persons on the occupation.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which occupations do Agnès Varda and Stanley Kubrick have in common?') AS guard);

-- 11. film director first with 32,165
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'What are the most common occupations among directors?', 'Quels sont les métiers les plus fréquents chez les réalisateurs ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~bT_WC_T2S_PERSON_OCCUPATION~b', '~', CHAR(92)),
  'COUNT(*) &gt;= 5', NULL,
  'A ranking of the occupations inside a department: directors stays on the department.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What are the most common occupations among directors?') AS guard);

-- 12. guard
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Films about a boxer', 'Films sur un boxeur',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~A(?!.*~bT_WC_T2S_(?:PERSON_)?OCCUPATION~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 5', NULL,
  'GUARD. The trade is the subject of the films, not the job of a person: topics answer, never the occupations.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Films about a boxer') AS guard);

-- 13. guard
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'What was Clint Eastwood''s job on Unforgiven?', 'Quel était le rôle de Clint Eastwood dans l''équipe d''Impitoyable ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~A(?!.*~bT_WC_T2S_(?:PERSON_)?OCCUPATION~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1', NULL,
  'GUARD. Job on a named work means the credits (director, producer, cast).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What was Clint Eastwood''s job on Unforgiven?') AS guard);

-- 14. guard; 423 to verify
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Movie The Pianist', 'Film Le Pianiste',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~A(?!.*~bT_WC_T2S_(?:PERSON_)?OCCUPATION~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1 AND ID_MOVIE IN (423)', NULL,
  'GUARD. A title made of a trade.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Movie The Pianist') AS guard);

-- 15. guard; 491 John Williams, to verify
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Who composed the music of Jaws?', 'Qui a composé la musique des Dents de la mer ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'People - Occupations'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  NULL,
  REPLACE('(?is)~A(?!.*~bT_WC_T2S_(?:PERSON_)?OCCUPATION~b)', '~', CHAR(92)),
  'COUNT(*) &gt;= 1 AND ID_PERSON IN (491)', NULL,
  'GUARD. A verb and a named work mean the credits.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who composed the music of Jaws?') AS guard);

-- Control: 1 category, 15 questions, 11 on the link table and 4 guards, no sample.
SELECT c.ID_T2S_EVALUATION_CATEGORY, c.DESCRIPTION, c.DESCRIPTION_FR, c.ID_PARENT, COUNT(e.ID_T2S_EVALUATION) AS QUESTIONS,
  SUM(e.LONG_DESC LIKE 'GUARD%') AS GUARDS, SUM(e.IS_EVAL) AS EVALS, SUM(e.IS_SAMPLE) AS SAMPLES
FROM T_WC_T2S_EVALUATION_CATEGORY c LEFT JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION_CATEGORY = c.ID_T2S_EVALUATION_CATEGORY
WHERE c.DESCRIPTION = 'People - Occupations' GROUP BY c.ID_T2S_EVALUATION_CATEGORY, c.DESCRIPTION, c.DESCRIPTION_FR, c.ID_PARENT;
SELECT e.ID_T2S_EVALUATION, e.QUESTION, e.QUESTION_FR, e.ASSERTIONS_SQL_QUERY, e.ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION e JOIN T_WC_T2S_EVALUATION_CATEGORY c ON c.ID_T2S_EVALUATION_CATEGORY = e.ID_T2S_EVALUATION_CATEGORY
WHERE c.DESCRIPTION = 'People - Occupations' ORDER BY e.ID_T2S_EVALUATION;
