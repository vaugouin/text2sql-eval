-- New evaluations for characters as an entity (TMDB-MOVIE-PREPROCESS-079), written 2026-12-12
-- before any code (rule "a feature that changes the API's behaviour starts with its evaluations").
--
-- WHY
-- A character has no entity today: the API substitutes the raw name into CAST_CHARACTER = '...'.
-- That comparison misses every credit spelled otherwise (Jack Nicholson is "Joker / Jack Napier",
-- Peter Burton "Major Boothroyd", Christian Bale "Bruce Wayne / Batman", Joaquin Phoenix
-- "Napoleon Bonaparte", James Earl Jones "Darth Vader (voice)"), returns homonyms (a gang member
-- nicknamed Joker in Police Story 2), and finds nothing for a French name ("Dark Vador").
-- The entity to build takes its identity from Wikidata (the role qualifier of a cast statement,
-- the characters of a work) and its spellings from the TMDb credits of the same work and actor.
--
-- WHAT THIS FILE DOES
-- Adds 11 questions with their French twins, IS_EVAL = 1, IS_SAMPLE = 1, IS_SHOWCASE = 1 (every
-- id has a poster or a portrait). Category 15 for the films of a character, 32 for its actors.
-- Expected to FAIL on the live version (1.1.21) and to pass once the character entity serves.
--
-- GROUND TRUTH (check-character-evals-ground-truth-20261212-20261212.txt):
--   01 the Joker's films: The Dark Knight 155 (credited "Joker"), Batman 268 ("Joker / Jack
--      Napier"), Joker 475557 ("Arthur Fleck"), Suicide Squad 297761 ("The Joker"); homonyms
--      Police Story 2 10753, Bound by Honor 9702, The Foreigner 379149.
--   02 the Joker's actors: Heath Ledger 1810, Jack Nicholson 514, Joaquin Phoenix 73421, Jared
--      Leto 7499, Cesar Romero 4355; homonyms Tai Bo 83629, Charlie Bewley 84221.
--   03 Q in the 27 films of the James Bond Collection: 23 films, of which Dr. No 646 ("Major
--      Boothroyd") and From Russia with Love 657 ("Boothroyd - 'Q'") carry no credit "Q"; no Q
--      in Live and Let Die 253, Casino Royale 36557, Quantum of Solace 10764.
--   04 Q's actors: Desmond Llewelyn 9906, John Cleese 8930, Ben Whishaw 17064, Peter Burton 9879.
--   05 Sherlock Holmes, films and series: Robert Downey Jr. 3223, Benedict Cumberbatch 71580,
--      Jeremy Brett 140914 (a series only), Basil Rathbone 8727, Roger Moore 10222 (credited
--      "William Sherlock Scott Holmes").
--   06 Batman in the movies: Christian Bale 3894, Michael Keaton 2232, Ben Affleck 880, Robert
--      Pattinson 11288, George Clooney 1461, Val Kilmer 5576, none of them credited "Batman" alone.
--   07 Count Dracula: Bela Lugosi 1547, Christopher Lee 113, Gary Oldman 64 ("Dracula"), Luke
--      Evans 114019 ("Vlad Tepes / Dracula"), Richard Roxburgh 12206 ("Count Vladislaus Dracula").
--   08 Maigret, films and series: Jean Gabin 11544, Bruno Cremer 32364, Rowan Atkinson 10730,
--      Gerard Depardieu 16927, Charles Laughton 10921, none credited "Maigret" alone.
--   09 Darth Vader, "Dark Vador" in French: David Prowse 24342, James Earl Jones 15152 (voice),
--      Hayden Christensen 17244 ("Anakin Skywalker / Darth Vader").
--   10 Napoleon as a character: Napoleon 753342 and Night at the Museum 2 18360 ("Napoleon
--      Bonaparte"), The Count of Monte Cristo 11362, Bill and Ted 1648, Time Bandits 36819.
--   11 Miss Moneypenny: Lois Maxwell 9878, Caroline Bliss 10675, Samantha Bond 10699, Naomie
--      Harris 2038 ("Eve", "Moneypenny").
-- Already in the bank and expected to turn green with the same work: 2215, 2584, 2719, 2720,
-- 2929, 41, 2148. Regression guards that must stay green: 2294 (a character named Philippe,
-- which is no entity), 2443, 2529.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-characters-20261212.sql
-- Expected: 11 rows on the first run, 0 on a rerun (NOT EXISTS guards on the English question).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

SELECT ID_T2S_EVALUATION_CATEGORY, DESCRIPTION FROM T_WC_T2S_EVALUATION_CATEGORY
WHERE ID_T2S_EVALUATION_CATEGORY IN (15, 32);

-- 01. the films of a character, with homonyms as counter-examples
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Films with the Joker', 'Films avec le Joker', 15, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Joker/i)',
  'ID_MOVIE IN (155, 268, 475557, 297761) AND ID_MOVIE NOT IN (10753, 9702, 379149)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Films with the Joker') AS guard);

-- 02. the actors of a character, with homonyms as counter-examples
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Which actors have played the Joker?', 'Quels acteurs ont joué le Joker ?', 32, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Joker/i)',
  'ID_PERSON IN (1810, 514, 73421, 7499, 4355) AND ID_PERSON NOT IN (83629, 84221)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors have played the Joker?') AS guard);

-- 03. a character inside a collection, under credits that do not carry its name
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Bond films where Q appears', 'Les films de James Bond où Q apparaît', 15, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;, &quot;Collection_name1&quot;]) AND matches($.Character_name1, /^Q$/i) AND matches($.Collection_name1, /Bond/i)',
  'ID_MOVIE IN (646, 657, 658, 36669, 37724) AND ID_MOVIE NOT IN (253, 36557, 10764)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Bond films where Q appears') AS guard);

-- 04. the actors of a character inside a collection
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Who played Q in the James Bond films?', 'Qui a joué Q dans les films de James Bond ?', 32, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;, &quot;Collection_name1&quot;]) AND matches($.Character_name1, /^Q$/i) AND matches($.Collection_name1, /Bond/i)',
  'ID_PERSON IN (9906, 8930, 17064, 9879)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who played Q in the James Bond films?') AS guard);

-- 05. every actor of a character, films and series together
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'List every actor who played Sherlock Holmes', 'Liste tous les acteurs qui ont joué Sherlock Holmes', 32, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /^Sherlock Holmes$/i)',
  'ID_PERSON IN (3223, 71580, 140914, 8727, 10222)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'List every actor who played Sherlock Holmes') AS guard);

-- 06. a character always credited with its civil name
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Who played Batman in the movies?', 'Qui a joué Batman au cinéma ?', 32, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /^Batman$/i)',
  'ID_PERSON IN (3894, 2232, 880, 11288, 1461, 5576)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who played Batman in the movies?') AS guard);

-- 07. a character with many spellings
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Which actors have played Count Dracula?', 'Quels acteurs ont joué le comte Dracula ?', 32, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Dracula/i)',
  'ID_PERSON IN (1547, 113, 64, 114019, 12206)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors have played Count Dracula?') AS guard);

-- 08. a character credited under a rank and a first name
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Which actors have played Maigret?', 'Quels acteurs ont joué Maigret ?', 32, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Maigret/i)',
  'ID_PERSON IN (11544, 32364, 10730, 16927, 10921)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors have played Maigret?') AS guard);

-- 09. a character whose French name differs
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Which actors have played Darth Vader?', 'Quels acteurs ont joué Dark Vador ?', 32, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /^(Darth Vader|Dark Vador)$/i)',
  'ID_PERSON IN (24342, 15152, 17244)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors have played Darth Vader?') AS guard);

-- 10. a real person portrayed as a character
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Films with Napoleon as a character', 'Films avec Napoléon comme personnage', 15, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Napol[eé]on/i)',
  'ID_MOVIE IN (753342, 18360, 11362, 1648, 36819)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Films with Napoleon as a character') AS guard);

-- 11. a character credited with or without its title
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT)
SELECT 'Which actresses have played Miss Moneypenny?', 'Quelles actrices ont joué Miss Moneypenny ?', 32, 1, 1, 1, 0, CURDATE(), 1, 1,
  'seteq(entity_keys($), [&quot;Character_name1&quot;]) AND matches($.Character_name1, /Moneypenny/i)',
  'ID_PERSON IN (9878, 10675, 10699, 2038)'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actresses have played Miss Moneypenny?') AS guard);

-- Check: the eleven rows and their ids.
SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, QUESTION, QUESTION_FR, ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION
WHERE QUESTION IN ('Films with the Joker', 'Which actors have played the Joker?', 'Bond films where Q appears',
                   'Who played Q in the James Bond films?', 'List every actor who played Sherlock Holmes',
                   'Who played Batman in the movies?', 'Which actors have played Count Dracula?',
                   'Which actors have played Maigret?', 'Which actors have played Darth Vader?',
                   'Films with Napoleon as a character', 'Which actresses have played Miss Moneypenny?')
ORDER BY ID_T2S_EVALUATION;

-- Check: every asserted id exists, with an image.
SELECT 'movie' AS KIND, ID_MOVIE AS ID, MOVIE_TITLE AS NAME, RELEASE_YEAR AS YEAR_OR_POP,
       CASE WHEN POSTER_PATH IS NOT NULL AND POSTER_PATH <> '' THEN 1 ELSE 0 END AS HAS_IMG
FROM T_WC_T2S_MOVIE
WHERE ID_MOVIE IN (155, 268, 475557, 297761, 10753, 9702, 379149, 646, 657, 658, 36669, 37724, 253, 36557, 10764,
                   753342, 18360, 11362, 1648, 36819)
UNION ALL
SELECT 'person', ID_PERSON, PERSON_NAME, ROUND(POPULARITY, 1),
       CASE WHEN PROFILE_PATH IS NOT NULL AND PROFILE_PATH <> '' THEN 1 ELSE 0 END
FROM T_WC_T2S_PERSON
WHERE ID_PERSON IN (1810, 514, 73421, 7499, 4355, 83629, 84221, 9906, 8930, 17064, 9879, 3223, 71580, 140914, 8727,
                    10222, 3894, 2232, 880, 11288, 1461, 5576, 1547, 113, 64, 114019, 12206, 11544, 32364, 10730,
                    16927, 10921, 24342, 15152, 17244, 9878, 10675, 10699, 2038);
