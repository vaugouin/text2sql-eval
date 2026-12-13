-- Three more evaluations for characters as an entity (FASTAPI-TEXT2SQL-444), written 2026-12-13,
-- the day the character resolver went into service.
--
-- WHY
-- The eleven evaluations of new-evaluations-characters-20261212.sql ask for one character under
-- its usual name. They do not cover what the resolver and the prompt added on top: a misspelled
-- name corrected to the character, two characters in one question, and the absence of a
-- character. Each of the three forms below was asked in both languages on the instance in
-- service on 2026-12-13 (cache read off) and passed; they are here so that a later change of the
-- gate, of the prompt or of the alias rule cannot break them unseen.
--
-- WHAT THIS FILE DOES
-- Adds 3 questions with their French twins, IS_EVAL = 1. Not samples and not showcase: a
-- misspelled question is no example to show a user.
--   01 "Sherlok Holmes" is no credit spelling and no alias: it resolves to Sherlock Holmes by
--      the fuzzy gate (ratio 96.6). Basil Rathbone 8727, Jeremy Brett 140914, Robert Downey Jr.
--      3223.
--   02 Batman and the Joker in the same film: The Dark Knight 155, Batman 268. Two placeholders,
--      one derived table per character.
--   03 the James Bond films without Q: Live and Let Die 253, Casino Royale 36557, Quantum of
--      Solace 10764; never Dr. No 646 ("Major Boothroyd"), From Russia with Love 657
--      ("Boothroyd - 'Q'") or Goldfinger 658. The answer is a LEFT JOIN kept where empty.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-characters-resolver-20261213.sql
-- Expected: 3 rows on the first run, 0 on a rerun (NOT EXISTS guards on the English question).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 01. a misspelled character name
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Which actors have played Sherlok Holmes?', 'Quels acteurs ont joué Sherlok Holmes ?', 32, 1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Sherlo/i)',
  'ID_PERSON IN (8727, 140914, 3223)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors have played Sherlok Holmes?') AS guard);

-- 02. two characters in one film
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Which films feature both Batman and the Joker?', 'Quels films réunissent Batman et le Joker ?', 15, 1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;, &quot;Character_name2&quot;])',
  'ID_MOVIE IN (155, 268)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films feature both Batman and the Joker?') AS guard);

-- 03. the absence of a character in a collection
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'James Bond films where Q does not appear', 'Les films de James Bond où Q n''apparaît pas', 15, 1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;, &quot;Collection_name1&quot;]) AND matches($.Character_name1, /^Q$/i) AND matches($.Collection_name1, /Bond/i)',
  'ID_MOVIE IN (253, 36557, 10764) AND ID_MOVIE NOT IN (646, 657, 658)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'James Bond films where Q does not appear') AS guard);

-- Check: the three rows and their ids.
SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, QUESTION, QUESTION_FR, ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION
WHERE QUESTION IN ('Which actors have played Sherlok Holmes?', 'Which films feature both Batman and the Joker?',
                   'James Bond films where Q does not appear')
ORDER BY ID_T2S_EVALUATION;

-- Check: every asserted id exists.
SELECT 'movie' AS KIND, ID_MOVIE AS ID, MOVIE_TITLE AS NAME, RELEASE_YEAR AS YEAR_OR_POP
FROM T_WC_T2S_MOVIE
WHERE ID_MOVIE IN (155, 268, 253, 36557, 10764, 646, 657, 658)
UNION ALL
SELECT 'person', ID_PERSON, PERSON_NAME, ROUND(POPULARITY, 1)
FROM T_WC_T2S_PERSON
WHERE ID_PERSON IN (8727, 140914, 3223);

-- Check: no cast credit is spelled "Sherlok Holmes" (if one were, the resolver would rightly
-- keep the name as typed and evaluation 01 would have to change its spelling).
SELECT (SELECT COUNT(*) FROM T_WC_T2S_PERSON_MOVIE WHERE CREDIT_TYPE = 'cast' AND CAST_CHARACTER = 'Sherlok Holmes') AS MOVIE_CREDITS_SPELLED_SO,
       (SELECT COUNT(*) FROM T_WC_T2S_PERSON_SERIE WHERE CREDIT_TYPE = 'cast' AND CAST_CHARACTER = 'Sherlok Holmes') AS SERIE_CREDITS_SPELLED_SO;
