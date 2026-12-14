-- Evaluations of the model step of TMDB-MOVIE-PREPROCESS-079 and of the alias fix that comes
-- with it, written 2026-12-14, before the change (house rule: the evaluation comes first).
--
-- WHY
-- 01. The character table folds Jamie Moriarty (Q77930734, the Moriarty of the series
--     Elementary, who is also its Irene Adler) into Professor Moriarty, and takes the Wikidata
--     aliases of that item with it: Moriarty carries "Irene Adler" as a name that resolves,
--     with 34 works against 12 for Irene Adler herself, so the resolver picks him. Measured
--     on brown (1.1.21) that day: "Films with Irene Adler as a character" wrote
--     CHARACTER_NAME = 'Professor Moriarty' and listed Moriarty's films.
-- 02. A film whose credit spells Napoleon another way ("Napoléon Ier", "Napoléon 1er",
--     "Napoleon I.") is linked to the character only when Wikidata names the role. The SQL of
--     a character adds the credits spelled exactly as the name, never the other spellings,
--     so Kolberg (1945), Madame Sans-Gêne (1941) and Andreas Hofer (2002) are missing from
--     "Napoleon" today. The model step judges such credits and links the ones that are him.
--
-- WHAT THIS FILE DOES
-- Adds 2 questions with their French twins, IS_EVAL = 1, category 15 (characters).
--   01 "Films with Irene Adler as a character": The Masks of Death 28771, The Royal Scandal
--      59013, Sherlock Holmes (2009) 10528; never The Woman in Green 34327 nor The
--      Adventures of Sherlock Holmes (1939) 17481, films of Moriarty without her. Sample and
--      showcase.
--   02 "Movies in which Napoleon Bonaparte is a character": Kolberg 8418, Madame Sans-Gêne
--      444373, Andreas Hofer 89594. Not a sample: it asserts what a model verdict adds.
-- Ids from check-079-model-step-ground-truth.sql (result of 2026-12-14).
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-079-model-step-20261214.sql
-- Expected: 2 rows inserted on the first run, 0 on a rerun (NOT EXISTS guards).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 01. a name another character carries through a folded item
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Films with Irene Adler as a character', 'Films avec Irène Adler comme personnage', 15, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Ir[eè]ne Adler/i)',
  'ID_MOVIE IN (28771, 59013, 10528) AND ID_MOVIE NOT IN (34327, 17481)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Films with Irene Adler as a character') AS guard);

-- 02. credits that spell the character another way
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Movies in which Napoleon Bonaparte is a character', 'Films où Napoléon Bonaparte est un personnage', 15, 1, 0, 0, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Napol[eé]on/i)',
  'ID_MOVIE IN (8418, 444373, 89594)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Movies in which Napoleon Bonaparte is a character') AS guard);

-- Check: the new rows.
SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, QUESTION, QUESTION_FR, ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION
WHERE QUESTION IN ('Films with Irene Adler as a character', 'Movies in which Napoleon Bonaparte is a character');
