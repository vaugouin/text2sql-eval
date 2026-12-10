-- Defect-closing evaluations for the riddles campaign of 2026-12-10 (110 questions asked to the API
-- in service, Green 1.1.21, cache off both ways; record in
-- Nestor/editions/explainer-6-riddles-campaign-20261210.json, one entry per question with its
-- request identifier).
--
-- SIX DEFECTS, ONE TICKET EACH, plus one row of data:
--   FASTAPI-TEXT2SQL-433  a tagline quoted in the question is never looked up in TAGLINE: "Have you
--                         ever had a really big secret?" (the exact tagline of Big) returned five
--                         unrelated cards, then The Water Horse; "Die harder." (the exact tagline
--                         of Die Hard 2) is read as a title and returns Die Harder (1995).
--   FASTAPI-TEXT2SQL-434  after the stronger model declines and asks for another clue, the
--                         no-results guard asks it the same question a second time: 7 requests out
--                         of 7; once the second call guessed (the five cards above, 42 s).
--   FASTAPI-TEXT2SQL-435  a criterion that is described and not named (a topic, an award) raises no
--                         flag: Text2SQL drops it and returns a general list, 4 runs out of 4.
--   FASTAPI-TEXT2SQL-436  the title index prefers the namesake with more votes to the one of the
--                         exact year: "6:45 (2021)" returns 6/45 (2022), typed or guessed.
--   FASTAPI-TEXT2SQL-437  a text search in taglines has no supported path: 83 s and the filter
--                         dropped on one phrase, 0 rows on an exact tagline minus its full stop.
--   FASTAPI-TEXT2SQL-438  "the most recent movies" returns announced films dated up to 2099.
--   DATA-CONTRIBUTION-004 Karl Forest (590587, died 1944) is listed among the deaths from
--                         AIDS-related complications: his Wikidata link points to a namesake.
--
-- THE ASSERTIONS name what went wrong, not today's answer. Anchors are the rows the named twin of
-- the question returns (Vietnam War: 28, 600, 792 are the top rows of evaluation 34's execution
-- of 2026-11-30; Palme d'Or: 680, 496243, 103 from evaluation 65), counter-examples are the
-- intruders seen on 2026-12-10. Never give the rows with a NOT IN a refresh SQL: it would
-- overwrite the counter-example.
-- BASELINE ON 1.1.21 (campaign of 2026-12-10, one or more runs each): rows 1, 2, 5, 6, 8, 9, 11,
-- 12, 13, 14 fail; rows 3, 4 pass today and fail the day the second call guesses (seen 1 time in
-- 7); row 7 is a control that passes (the same kind of description, flagged and resolved); row 10
-- passed in 20 s on one run, its twin phrase failed in 83 s.
-- NOT WRITTEN: "films nominated for the top award of the Venice festival" (same defect as rows 5
-- and 6): it was not established whether the catalogue holds Golden Lion nominations, so no
-- assertion could tell a right empty answer from a dropped filter.
--
-- WHAT. Fourteen questions, EN and FR in the same row. The French twins of the tagline rows keep
-- the English tagline: the lookup is on the stored English text.
-- Categories: 60 (Movies - Guess the film from clues), 52 (Trick questions and puzzles),
-- 55 (Movies - Genres, topics and content), 11 (Movies - Awards), 35 (People - Births, deaths and
-- lives), 29 (Movies - Tricky titles), 85 (Movies - Half-remembered plots), 2 (Movies - Find a
-- film), 10 (Movies - Release dates and eras).
-- FLAGS: IS_EVAL = 1; IS_SAMPLE = 1 except the two trick questions (the API may decline them) and
-- the two cause-of-death rows (as evaluation 2468); IS_SHOWCASE = 0 everywhere.
-- RE-RUN GUARD: INSERT ... SELECT ... WHERE NOT EXISTS on the English question.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only: voie 1 (pv7). Commit and push before running.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-riddles-campaign-20261210.sql
-- Expected: 14 rows on first run, 0 on rerun; the closing SELECT lists the ids assigned.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------------------------------
-- FASTAPI-TEXT2SQL-433: a quoted tagline is never looked up in the TAGLINE column
-- ---------------------------------------------------------------------------------------------

-- 1. The exact tagline of Big, asked as a riddle
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT '"Have you ever had a really big secret?" Name the film.',
       '« Have you ever had a really big secret? » Quel est ce film ?',
       60, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'COUNT(*) == 1 AND ID_MOVIE IN (2280)',
       'Riddle GUESS-339 of the Shorts bank; campaign of 2026-12-10, API 1.1.21. The sentence is, word for word, the TAGLINE of Big (2280). Run 1: the stronger model asked for another clue, was asked again, and five unrelated cards came back in 42 s (Luca twice, Lucia, Little Secrets, Hannah Montana: The Movie). Run 2: The Water Horse (2007). Nothing looked the sentence up in the catalogue. FASTAPI-TEXT2SQL-433 (and -434 for the second call).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = '"Have you ever had a really big secret?" Name the film.') AS guard);

-- 2. The exact tagline of Die Hard 2, read as a title
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT '"Die harder." Name the film.',
       '« Die harder. » Quel est ce film ?',
       60, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE IN (1573)',
       'Riddle GUESS-365 of the Shorts bank; third failure since 2026-12-01, API 1.1.21. "Die harder." is the TAGLINE of Die Hard 2 (1573). Entity extraction reads the quote as a title and the answer is one card, Die Harder (1995, 652704), with no stronger model involved. The assertion asks for Die Hard 2 and leaves the namesake title free to stay beside it. FASTAPI-TEXT2SQL-433.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = '"Die harder." Name the film.') AS guard);

-- ---------------------------------------------------------------------------------------------
-- FASTAPI-TEXT2SQL-434: after the stronger model declines, it is asked the same question again
-- ---------------------------------------------------------------------------------------------

-- 3. Nothing to identify: the only honest outcome is a question back, never a card
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'the film I watched last night',
       'le film que j''ai regardé hier soir',
       52, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'COUNT(*) == 0',
       'Campaign of 2026-12-10, API 1.1.21. The question holds no clue: the stronger model asked "What do you remember about the film?", then the no-results guard asked it the same question a second time and it asked back again (two calls, 5.5 s of the 6.7 s). Any card here is a guess made on the second call, as happened on the Big tagline. Passes today; the wording of the decline is FASTAPI-TEXT2SQL-295, the second call is FASTAPI-TEXT2SQL-434.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'the film I watched last night') AS guard);

-- 4. A film that does not exist: the model says so, and must not be pushed into a guess
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'the 1973 mafia film by Martin Scorsese set in Naples, about a Russian hitman',
       'le film de mafia de Martin Scorsese sorti en 1973, qui se passe à Naples, avec un tueur à gages russe',
       52, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'COUNT(*) == 0',
       'Campaign of 2026-12-10, API 1.1.21. The description is the internet meme Goncharov, a film that was never made. The stronger model declined ("a fictional 1973 mafia film associated with Martin Scorsese in an internet meme, not a real release"), was asked a second time by the no-results guard and declined again. No card is the right answer. Passes today; fails the day the second call guesses. FASTAPI-TEXT2SQL-434.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'the 1973 mafia film by Martin Scorsese set in Naples, about a Russian hitman') AS guard);

-- ---------------------------------------------------------------------------------------------
-- FASTAPI-TEXT2SQL-435: a described criterion (topic, award) raises no flag and is dropped
-- ---------------------------------------------------------------------------------------------

-- 5. The Vietnam War, described
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'movies about the war America fought in Southeast Asia in the sixties and seventies',
       'les films sur la guerre que les États-Unis ont menée en Asie du Sud-Est dans les années soixante et soixante-dix',
       55, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE IN (28, 600, 792) AND ID_MOVIE NOT IN (122, 289, 278)',
       'Campaign of 2026-12-10, API 1.1.21, 2 runs out of 2. Text2SQL kept TOPIC_NAME = ''war'' on one run and no filter on the other, declared the rest in dropped_clause and answered "I couldn''t narrow them to the war you described": The Lord of the Rings: The Return of the King (122), Casablanca (289), The Shawshank Redemption (278). The named twin, evaluation 34, returns Apocalypse Now (28), Full Metal Jacket (600) and Platoon (792) first. FASTAPI-TEXT2SQL-435.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'movies about the war America fought in Southeast Asia in the sixties and seventies') AS guard);

-- 6. The Palme d'Or, described
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'films that won the top prize of the festival on the French Riviera',
       'les films qui ont remporté la plus haute récompense du festival de la Côte d''Azur',
       11, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE IN (680, 496243, 103) AND ID_MOVIE NOT IN (278, 238, 155)',
       'Campaign of 2026-12-10, API 1.1.21. Text2SQL wrote a query with no award filter ("The festival prize is described but not named"), dropped the whole clause and returned the best-rated films of the catalogue: The Shawshank Redemption (278), The Godfather (238), The Dark Knight (155), none of them a Palme d''Or. The named twin, evaluation 65, returns Pulp Fiction (680), Parasite (496243) and Taxi Driver (103). FASTAPI-TEXT2SQL-435.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'films that won the top prize of the festival on the French Riviera') AS guard);

-- 7. Control: the same kind of description, flagged and resolved today
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'actors who died from the illness that killed the singer of Queen',
       'les acteurs morts de la maladie qui a emporté le chanteur de Queen',
       35, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'COUNT(*) > 5 AND ID_PERSON IN (1194961, 10375)',
       'Control for FASTAPI-TEXT2SQL-435, campaign of 2026-12-10, API 1.1.21: here Text2SQL declared it could not write the query, the stronger model named the criterion ("Which actors died of AIDS-related complications?") and the second pass filtered on it, 14.7 s. Lenny Baker (1194961) and Cookie Mueller (10375) are on the list. Passes today: a described cause of death is resolved, a described topic or award is not.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'actors who died from the illness that killed the singer of Queen') AS guard);

-- ---------------------------------------------------------------------------------------------
-- FASTAPI-TEXT2SQL-436: the title index prefers the namesake with more votes to the exact year
-- ---------------------------------------------------------------------------------------------

-- 8. The typed title: deterministic, no stronger model
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'Movie 6:45 (2021)',
       'Film 6:45 (2021)',
       29, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'COUNT(*) == 1 AND ID_MOVIE IN (755135)',
       'Asked on 2026-12-10, API 1.1.21: one card, 6/45 (821153, a Korean comedy of 2022), "Here''s the movie 6/45 from around 2021". The title index folds punctuation, so "6:45" and "6/45" are one key; of the two candidates it ranks the one with more IMDb votes first, although 6:45 (755135, Craig Singer) is the one of 2021 and the one spelled as typed. The SQL then searches the winner''s title, one year either side. FASTAPI-TEXT2SQL-436.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'Movie 6:45 (2021)') AS guard);

-- 9. The same stranger inside a list of guesses
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'that film where a guy relives the same day over and over',
       'ce film où un type revit sans cesse la même journée',
       85, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE IN (137) AND ID_MOVIE NOT IN (821153)',
       'Campaign of 2026-12-10, API 1.1.21, 2 runs out of 2. The stronger model lists ten time-loop films, Groundhog Day (137) first and "6:45 (2021)" last; the card shown for the last one is 6/45 (821153, 2022), a lottery comedy. On one run the guess "Premature (2014)" also came back as three films of that title. A list of guesses carries no credits, so nothing tells a guess from its namesakes. FASTAPI-TEXT2SQL-436.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'that film where a guy relives the same day over and over') AS guard);

-- ---------------------------------------------------------------------------------------------
-- FASTAPI-TEXT2SQL-437: a text search in taglines has no supported path
-- ---------------------------------------------------------------------------------------------

-- 10. A phrase inside a tagline
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'movies whose tagline contains ''really big secret''',
       'les films dont l''accroche contient « really big secret »',
       2, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE IN (2280) AND ID_MOVIE NOT IN (278, 238)',
       'Campaign of 2026-12-10, API 1.1.21. This phrase returned Big (2280) in 20 s through POSITION(... IN TAGLINE), a full scan. Its twin, "movies whose tagline contains ''fun while it lasted''", took 83 s and lost its filter: the first SQL (CHAR_LENGTH and REPLACE) was refused by the guard as prohibited_function, the regeneration timed out, the second pass dropped the clause and listed The Shawshank Redemption (278) and The Godfather (238). The counter-examples name that outcome. FASTAPI-TEXT2SQL-437.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'movies whose tagline contains ''really big secret''') AS guard);

-- 11. A whole tagline, typed without its full stop
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'movies whose tagline is ''Die Harder''',
       'les films dont l''accroche est « Die Harder »',
       2, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE IN (1573)',
       'Campaign of 2026-12-10, API 1.1.21: no row in 31 s. The SQL was TAGLINE = ''Die Harder''; the stored tagline of Die Hard 2 (1573) is "Die harder.", with a full stop, so the equality misses it; the empty result then sent the question to the stronger model, which changed nothing. FASTAPI-TEXT2SQL-437.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'movies whose tagline is ''Die Harder''') AS guard);

-- ---------------------------------------------------------------------------------------------
-- FASTAPI-TEXT2SQL-438: "the most recent movies" returns announced films dated up to 2099
-- ---------------------------------------------------------------------------------------------

-- 12. The question as asked
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'List the most recent movies',
       'Liste des films les plus récents',
       10, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'COUNT(*) > 0 AND ID_MOVIE NOT IN (1711051, 393209, 216527)',
       'Campaign of 2026-12-10, API 1.1.21: ORDER BY DAT_RELEASE DESC with no upper bound. The twelve cards are films that do not exist yet: 100 Years (1711051, dated 2099-11-18), Avatar 5 (393209, 2031), Avatar 4 (216527, 2029), then nine more of 2029 and 2028. "Most recent" means already released. The three ids are counter-examples valid while those films stay unreleased: revise the list in 2029. FASTAPI-TEXT2SQL-438 (same family as -378, which bounds the trends per year).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'List the most recent movies') AS guard);

-- 13. Another wording
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'What are the latest movies released?',
       'Quels sont les derniers films sortis ?',
       10, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'COUNT(*) > 0 AND ID_MOVIE NOT IN (1711051, 393209, 216527)',
       'Second wording of "List the most recent movies" ("latest", "released", "derniers films sortis"), not asked on 2026-12-10: to confirm at the first run. Same counter-examples, announced films dated 2099, 2031 and 2029. The question that asks for the future itself stays open: evaluation 2839. FASTAPI-TEXT2SQL-438.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'What are the latest movies released?') AS guard);

-- ---------------------------------------------------------------------------------------------
-- DATA-CONTRIBUTION-004: a death of 1944 listed among the deaths from AIDS-related complications
-- ---------------------------------------------------------------------------------------------

-- 14. The named cause, with the impossible row as counter-example
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'Which actors died of AIDS-related complications?',
       'Quels acteurs sont morts des suites du sida ?',
       35, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'COUNT(*) > 5 AND ID_PERSON NOT IN (590587)',
       'Seen on 2026-12-10 in the sixth row of the answer to the described twin of this question: Karl Forest (590587), a Viennese actor born in 1874 who died on 1944-05-31, decades before the illness was described. The SQL is right; the row is wrong: his ID_WIKIDATA is Q130614383, an item named Jean-Paul Doux whose alias is "Karl Forest", and the cause of death of that namesake came with the link. One such row among the first 200 of the 204 persons of this cause. DATA-CONTRIBUTION-004.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'Which actors died of AIDS-related complications?') AS guard);

SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, QUESTION, ASSERTIONS_QUERY_RESULT FROM T_WC_T2S_EVALUATION
WHERE LONG_DESC LIKE '%FASTAPI-TEXT2SQL-433%' OR LONG_DESC LIKE '%FASTAPI-TEXT2SQL-434%'
   OR LONG_DESC LIKE '%FASTAPI-TEXT2SQL-435%' OR LONG_DESC LIKE '%FASTAPI-TEXT2SQL-436%'
   OR LONG_DESC LIKE '%FASTAPI-TEXT2SQL-437%' OR LONG_DESC LIKE '%FASTAPI-TEXT2SQL-438%'
   OR LONG_DESC LIKE '%DATA-CONTRIBUTION-004%'
ORDER BY ID_T2S_EVALUATION;
