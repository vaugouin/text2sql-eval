-- Evaluations of FASTAPI-TEXT2SQL-446 and -447, written 2026-12-13, before the fix (the house
-- rule: a defect of the API closes by an evaluation, and the evaluation comes first).
--
-- WHY
-- -446: the collection resolver read "Bond films" and "Bond" as "Boon Collection" (2 films):
-- the right collection, "James Bond Collection", was rejected as a partial name (ratio 57.1
-- under 73.5), then the fuzzy stage of the lexicon accepted "boon" for "bond" at 75.0.
-- Measured on blue that day: "List the Bond films" and "Liste les films de Bond" both returned
-- Boon and Red Stone. Evaluation 3054 (English) fails for the same reason; no bank question
-- named the franchise "Bond" alone.
-- -447: a character name typed without its accents did not resolve: "Cleopatre" scored 77.8
-- against the alias "Cléopâtre", under the gate of 88, and fell to the generic substitution,
-- which compares the typed name to the credits; the films credited "Cleopatra" were lost.
-- Evaluation 3061 in French ("Napoléon", 87.5 against "Napoleon") passes on its rows only
-- because the collation ignores accents; its SQL was not tied to the character.
--
-- WHAT THIS FILE DOES
-- Adds 3 questions with their French twins, IS_EVAL = 1, and one SQL assertion on 3061.
--   01 "List the Bond films": Dr. No 646, From Russia with Love 657, Goldfinger 658, never Boon
--      944865 or Red Stone 823216. Sample and showcase (films with posters).
--   02 guard, the collection that must keep resolving: "Films of the Boon collection": Boon
--      944865. Not a sample.
--   03 "Films avec Cleopatre comme personnage" (French, typed without accents), English twin
--      "Films with Cleopatra as a character": Cleopatra (1963) 8095, A Queen for Caesar 330627,
--      Antony and Cleopatra (1972) 98632, three films of the character Cleopatra (wd:Q635)
--      whose credit is spelled "Cleopatra". Not a sample: a misspelled question is no example.
--   3061: ASSERTIONS_SQL_QUERY requires the literal 'Napoleon' in the SQL, the English name
--      the resolver substitutes; the generic substitution writes 'Napoléon' and fails it.
-- Ids checked by check-446-447-evaluation-ids.sql (result of 2026-12-13).
--
-- ROUTING: INSERTs and one UPDATE on T_WC_T2S_EVALUATION only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-446-447-20261213.sql
-- Expected: 3 rows inserted on the first run, 0 on a rerun (NOT EXISTS guards on the English
-- question); 1 row updated (0 on a rerun).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 01. the franchise named by its hero's surname alone
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'List the Bond films', 'Liste les films de Bond', 47, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Collection_name1&quot;]) AND matches($.Collection_name1, /Bond/i)',
  'ID_MOVIE IN (646, 657, 658) AND ID_MOVIE NOT IN (944865, 823216)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'List the Bond films') AS guard);

-- 02. guard: the four-letter collection one letter away keeps resolving when named
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Films of the Boon collection', 'Les films de la collection Boon', 47, 1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Collection_name1&quot;]) AND matches($.Collection_name1, /Boon/i)',
  'ID_MOVIE IN (944865)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Films of the Boon collection') AS guard);

-- 03. a French character name typed without its accents
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Films with Cleopatra as a character', 'Films avec Cleopatre comme personnage', 15, 1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Cl[eé]op/i)',
  'ID_MOVIE IN (8095, 330627, 98632)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Films with Cleopatra as a character') AS guard);

-- 3061. the SQL must name the character by the English name the resolver substitutes
UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_SQL_QUERY = '(?i)[&#039;&quot;]Napoleon[&#039;&quot;]'
WHERE ID_T2S_EVALUATION = 3061 AND QUESTION = 'Films with Napoleon as a character'
  AND (ASSERTIONS_SQL_QUERY IS NULL OR ASSERTIONS_SQL_QUERY = '');

-- Check: the new rows and 3061.
SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, QUESTION, QUESTION_FR,
       ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY
FROM T_WC_T2S_EVALUATION
WHERE QUESTION IN ('List the Bond films', 'Films of the Boon collection', 'Films with Cleopatra as a character')
   OR ID_T2S_EVALUATION = 3061
ORDER BY ID_T2S_EVALUATION;
