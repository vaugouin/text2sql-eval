-- Evaluations of the explainer 6 judge campaign, written 2026-12-14 (Philippe: "Create all the
-- questions that failed once or more as evaluations with assertions so they are now part of the bench").
--
-- WHY
-- On 2026-12-13 an LLM judge scored 100 questions asked on the demo (pv8, API 1.1.21); 50 scored
-- under 6. On 2026-12-14 all 100 were replayed three times on pv7 (complex_question_processing on,
-- cache off), and 15 again on brown after the fixes FASTAPI-TEXT2SQL-397 (Oscar), -448 (cast or crew)
-- and -449 (nationality). Every question that failed at least once, 55, is here, minus two already in
-- the bank (3029 Woody Allen bird and snail, 3031 Louis de Funès and his sons). Scores and notes:
-- Nestor/editions/explainer-6-thumbs-down-loop-notes.md section 7.
--
-- WHAT THIS FILE DOES
-- Adds 53 evaluations, English and French, IS_EVAL = 1, not samples, each with a result assertion
-- (floor, anchor, counter-example) and its rationale in LONG_DESC. Ids checked by
-- check-explainer6-evaluation-ids.sql (result of 2026-12-14). Four stay red on a known data gap
-- (episode ratings: 23, 30, 32; Breaking Bad directing credits: 25): kept so the gap shows.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-explainer6-judge-20261214.sql
-- Expected: 53 rows inserted on the first run, 0 on a rerun (NOT EXISTS guards on the English question).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- judge question 1
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which actors have played Batman?', 'Quels acteurs ont joué Batman ?', 32, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt;= 4 AND ID_PERSON IN (3894, 11288)', NULL, 'A character played by many actors across films: every actor, not one film''s cast.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors have played Batman?') AS guard);

-- judge question 2
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which actor and director have worked together the most?', 'Quel acteur et quel réalisateur ont le plus travaillé ensemble ?', 27, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0', NULL, 'A pair ranking over all credits: hit the 60 s statement cap on pv7 (2026-12-14), must answer within it.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actor and director have worked together the most?') AS guard);

-- judge question 3
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Who played James Bond the most times?', 'Quel acteur a joué James Bond le plus de fois ?', 32, 1, 0, 0, 0, CURDATE(), 1, 1,
  '(ID_PERSON IN (738) OR ID_PERSON IN (10222))', NULL, 'Counting the films of one character per actor: Sean Connery or Roger Moore, seven official films each.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who played James Bond the most times?') AS guard);

-- judge question 4
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Is there an actor who appeared in every movie by one director?', 'Existe-t-il un acteur qui a joué dans tous les films d''un même réalisateur ?', 90, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0', NULL, 'A relational yes/no over every filmography: timed out on pv7 (2026-12-14); the answer is yes.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Is there an actor who appeared in every movie by one director?') AS guard);

-- judge question 5
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Movies where the dog dies', 'Films où le chien meurt', 55, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0 AND (ID_MOVIE IN (22660) OR ID_MOVIE IN (14306))', NULL, 'A plot element read from topics: Old Yeller or Marley & Me; the replay of 2026-12-14 gave an empty result once out of three.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Movies where the dog dies') AS guard);

-- judge question 6
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which film directors starred in more than one of their own movies?', 'Quels réalisateurs ont joué dans plusieurs de leurs propres films ?', 27, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (190, 1243)', NULL, 'Cast and crew of the same person on the same film, counted: Clint Eastwood, Woody Allen.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which film directors starred in more than one of their own movies?') AS guard);

-- judge question 7
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Who is the youngest person to win the Oscar for best actress?', 'Qui est la plus jeune lauréate de l''Oscar de la meilleure actrice ?', 49, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (19797)', NULL, '''Oscar for best actress'' must resolve to the Academy Award for Best Actress (it became the Ophir award, FASTAPI-TEXT2SQL-397): Marlee Matlin.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who is the youngest person to win the Oscar for best actress?') AS guard);

-- judge question 9
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What films did Leonardo DiCaprio and Kate Winslet make together?', 'Quels films Leonardo DiCaprio et Kate Winslet ont-ils tournés ensemble ?', 4, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (597, 4148)', NULL, 'Two persons on the same film: Titanic and Revolutionary Road; was empty in the campaign of 2026-12-13.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What films did Leonardo DiCaprio and Kate Winslet make together?') AS guard);

-- judge question 12
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What is the highest grossing movie of all time, what was its budget, and was it also a critical success?', 'Quel est le film le plus rentable de tous les temps, quel était son budget, et a-t-il aussi été un succès critique ?', 22, 1, 0, 0, 0, CURDATE(), 1, 1,
  '(ID_MOVIE IN (19995) OR ID_MOVIE IN (299534))', NULL, 'Box office plus budget plus reception for one film; in the base Avengers: Endgame is first by revenue, ahead of Avatar.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What is the highest grossing movie of all time, what was its budget, and was it also a critical success?') AS guard);

-- judge question 13
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Tom Hanks movies from the 90s', 'Les films de Tom Hanks des années 90', 4, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 10 AND ID_MOVIE IN (13, 857)', NULL, 'A person named with no verb is read by KNOWN_FOR_DEPARTMENT: an actor''s films are his roles, not his one directing credit (That Thing You Do!, FASTAPI-TEXT2SQL-448).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Tom Hanks movies from the 90s') AS guard);

-- judge question 14
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What is the biggest box office flop of all time?', 'Quel est le plus gros échec au box-office de tous les temps ?', 22, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0 AND ID_MOVIE NOT IN (29266)', NULL, 'A flop is the largest loss, not a top grosser labelled flop; War and Peace (1968) carries a 700 M budget in TMDb that is a data error.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What is the biggest box office flop of all time?') AS guard);

-- judge question 16
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Has a sequel ever beaten its original at the box office, and how much did each make?', 'Une suite a-t-elle déjà dépassé l''original au box-office, et combien chacun a-t-il rapporté ?', 22, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0 AND ID_MOVIE IN (361743)', NULL, 'A sequel is a later film of the same collection, not a remake: Top Gun: Maverick beat Top Gun.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Has a sequel ever beaten its original at the box office, and how much did each make?') AS guard);

-- judge question 17
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What was Heath Ledger''s last film?', 'Quel a été le dernier film de Heath Ledger ?', 4, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (8054)', NULL, 'Last film of an actor, his roles only: The Imaginarium of Doctor Parnassus, never a documentary about him.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What was Heath Ledger''s last film?') AS guard);

-- judge question 23
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which Friends episode has the highest rating?', 'Quel épisode de Friends a la meilleure note ?', 86, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0', NULL, 'Episode ratings: a data gap on 2026-12-14 (honest refusal); stays red until the episodes carry ratings.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which Friends episode has the highest rating?') AS guard);

-- judge question 25
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Who directed the most episodes of Breaking Bad?', 'Qui a réalisé le plus d''épisodes de Breaking Bad ?', 28, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (29779)', NULL, 'Episode directing credits: Michelle MacLaren directed eleven; the base holds one directing credit per director on 2026-12-14, a data gap.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who directed the most episodes of Breaking Bad?') AS guard);

-- judge question 26
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which American television series has the most seasons?', 'Quelle série télévisée américaine compte le plus de saisons ?', 6, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0 AND ID_SERIE NOT IN (6480)', NULL, 'A television series is not a reality show: House Hunters (284 TMDb seasons, SERIE_TYPE Reality) must not win.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which American television series has the most seasons?') AS guard);

-- judge question 29
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'French comedies from the 2000s', 'Les comédies françaises des années 2000', 55, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (194) AND ID_MOVIE NOT IN (4638, 134)', NULL, 'A nationality is not a production country: Hot Fuzz and O Brother have French money, not French nationality (FASTAPI-TEXT2SQL-449).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'French comedies from the 2000s') AS guard);

-- judge question 30
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which episodes of any series have a perfect 10/10 IMDb score?', 'Quels épisodes de séries ont une note IMDb parfaite de 10/10 ?', 86, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0', NULL, 'Episode ratings: a data gap on 2026-12-14; stays red until the episodes carry ratings.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which episodes of any series have a perfect 10/10 IMDb score?') AS guard);

-- judge question 32
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What is the highest IMDb rating for a Doctor Who episode?', 'Quelle est la meilleure note IMDb d''un épisode de Doctor Who ?', 86, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0', NULL, 'Episode ratings: a data gap on 2026-12-14; stays red until the episodes carry ratings.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What is the highest IMDb rating for a Doctor Who episode?') AS guard);

-- judge question 35
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which actors died in 2016?', 'Quels acteurs sont morts en 2016 ?', 35, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 20 AND ID_PERSON IN (4566, 4)', NULL, 'Actors by death year, the known ones first: Alan Rickman, Carrie Fisher.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors died in 2016?') AS guard);

-- judge question 40
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Has a child actor ever won an Oscar?', 'Un enfant acteur a-t-il déjà gagné un Oscar ?', 49, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (68890, 10690)', NULL, '''Oscar'' is the Academy Awards family and its categories, never the award ''Osgar'' (red No on 2026-12-13, FASTAPI-TEXT2SQL-397): Tatum O''Neal, Anna Paquin.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Has a child actor ever won an Oscar?') AS guard);

-- judge question 41
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Black and white movies made after 2000', 'Les films en noir et blanc sortis après 2000', 3, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (74643) AND ID_MOVIE NOT IN (496243, 872585)', NULL, 'A film shot in black and white, not one with a black-and-white edition or sequences: Parasite and Oppenheimer are colour films.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Black and white movies made after 2000') AS guard);

-- judge question 42
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which actresses were nominated for Oscars several times without ever winning?', 'Quelles actrices ont été nommées plusieurs fois aux Oscars sans jamais gagner ?', 49, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (515, 9273)', NULL, 'Nominations minus wins on the Academy Awards family: Glenn Close, Amy Adams; the SQL searched a nomination name that does not exist.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actresses were nominated for Oscars several times without ever winning?') AS guard);

-- judge question 43
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which movie has the biggest budget of all time?', 'Quel film a le plus gros budget de tous les temps ?', 22, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0 AND ID_MOVIE NOT IN (29266)', NULL, 'War and Peace (1968) carries a 700 M budget in TMDb, a data error that must not be the answer.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which movie has the biggest budget of all time?') AS guard);

-- judge question 44
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What was the last black and white film to win the Best Picture Oscar?', 'Quel est le dernier film en noir et blanc à avoir gagné l''Oscar du meilleur film ?', 11, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (74643) AND ID_MOVIE NOT IN (872585)', NULL, 'Black and white means shot in black and white: The Artist, not Oppenheimer (colour with black-and-white sequences).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What was the last black and white film to win the Best Picture Oscar?') AS guard);

-- judge question 47
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Who was the voice of Woody in Toy Story?', 'Qui faisait la voix de Woody dans Toy Story ?', 15, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (31)', NULL, 'A voice role is a cast credit of the character: Tom Hanks.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who was the voice of Woody in Toy Story?') AS guard);

-- judge question 48
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Has a sequel ever won an Oscar?', 'Une suite a-t-elle déjà gagné un Oscar ?', 11, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (240, 122)', NULL, '''Oscar'' is the family and its categories (FASTAPI-TEXT2SQL-397); a sequel is a later film of a collection, not a remake: The Godfather Part II, The Return of the King.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Has a sequel ever won an Oscar?') AS guard);

-- judge question 51
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What did Quentin Tarantino do before Reservoir Dogs?', 'Qu''a fait Quentin Tarantino avant Reservoir Dogs ?', 27, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0 AND ID_MOVIE NOT IN (500)', NULL, 'Credits before a given film, any role: Reservoir Dogs itself is not before it.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What did Quentin Tarantino do before Reservoir Dogs?') AS guard);

-- judge question 52
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What movie did The Color Purple lose the Oscar to?', 'À quel film La Couleur pourpre a-t-il perdu l''Oscar ?', 11, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (606)', NULL, 'A nomination lost to the winner of the same category and year: Out of Africa.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What movie did The Color Purple lose the Oscar to?') AS guard);

-- judge question 55
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which directors have won the Palme d''Or twice?', 'Quels réalisateurs ont gagné deux fois la Palme d''or ?', 49, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (1776, 6011)', NULL, 'Wins counted per director through the films: Francis Ford Coppola, Michael Haneke.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which directors have won the Palme d''Or twice?') AS guard);

-- judge question 56
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Who died while filming Harry Potter?', 'Qui est mort pendant le tournage de Harry Potter ?', 35, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (194)', NULL, 'A death during the series of films: Richard Harris, the first Dumbledore, died in 2002.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who died while filming Harry Potter?') AS guard);

-- judge question 58
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What was the last film John Wayne made before his death?', 'Quel est le dernier film tourné par John Wayne avant sa mort ?', 4, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (12584) AND COUNT(*) == 1', NULL, 'Last film of an actor: The Shootist (1976).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What was the last film John Wayne made before his death?') AS guard);

-- judge question 60
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'How old was Dwayne Johnson in his first movie?', 'Quel âge avait Dwayne Johnson dans son premier film ?', 88, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (1734)', NULL, 'First film of an actor, his roles without self appearances: The Mummy Returns (2001).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'How old was Dwayne Johnson in his first movie?') AS guard);

-- judge question 66
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which actors appeared in both Game of Thrones and the Harry Potter movies?', 'Quels acteurs ont joué à la fois dans Game of Thrones et dans les films Harry Potter ?', 59, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (8785, 11180)', NULL, 'Cast of a series crossed with the cast of a film collection: Ciarán Hinds, David Bradley; was empty.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which actors appeared in both Game of Thrones and the Harry Potter movies?') AS guard);

-- judge question 68
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Is there an actor who was in Doctor Who, Harry Potter and The Lord of the Rings?', 'Existe-t-il un acteur qui a joué dans Doctor Who, Harry Potter et Le Seigneur des anneaux ?', 59, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (5049)', NULL, 'Three works crossed; John Hurt (Doctor Who, Ollivander, Aragorn''s voice in 1978): an empty result was drawn as a red No.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Is there an actor who was in Doctor Who, Harry Potter and The Lord of the Rings?') AS guard);

-- judge question 71
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What was Scarlett Johansson''s first film?', 'Quel a été le premier film de Scarlett Johansson ?', 4, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (31586) AND COUNT(*) == 1', NULL, 'First film of an actress is her first role, not her first crew credit (FASTAPI-TEXT2SQL-448): North (1994).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What was Scarlett Johansson''s first film?') AS guard);

-- judge question 75
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'French series on Netflix', 'Séries françaises diffusées sur Netflix', 36, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_SERIE IN (96677) AND ID_SERIE NOT IN (94605)', NULL, 'A nationality is not a production country: Arcane is an American-French co-production in English (FASTAPI-TEXT2SQL-449).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'French series on Netflix') AS guard);

-- judge question 76
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Are there directors who made only one film, and it was really good?', 'Y a-t-il des réalisateurs qui n''ont fait qu''un seul film, et qu''il était vraiment bon ?', 27, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (10921)', NULL, 'Directing credits only, not the whole Directing department: Charles Laughton directed The Night of the Hunter alone.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Are there directors who made only one film, and it was really good?') AS guard);

-- judge question 78
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Are there any good French films that came out from 2010 to 2024?', 'Y a-t-il de bons films français sortis entre 2010 et 2024 ?', 8, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (77338) AND ID_MOVIE NOT IN (60243, 776503)', NULL, 'A nationality is not a production country: A Separation and CODA have French money (FASTAPI-TEXT2SQL-449).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Are there any good French films that came out from 2010 to 2024?') AS guard);

-- judge question 79
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Movies with Alain Delon and Jean-Paul Belmondo', 'Les films avec Alain Delon et Jean-Paul Belmondo', 4, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (25251)', NULL, 'Two actors in the same fiction film, documentaries about them after: Borsalino.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Movies with Alain Delon and Jean-Paul Belmondo') AS guard);

-- judge question 81
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Who played the Joker?', 'Qui a joué le Joker ?', 32, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (1810, 73421)', NULL, 'A character played by many actors: Heath Ledger, Joaquin Phoenix.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who played the Joker?') AS guard);

-- judge question 83
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Disney movies from when I was a kid, 1990 to 1999', 'Les films Disney de mon enfance, de 1990 à 1999', 7, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (8587, 812)', NULL, '''Disney'' is Walt Disney Pictures and its animation studio, not Disney Television Animation: The Lion King, Aladdin.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Disney movies from when I was a kid, 1990 to 1999') AS guard);

-- judge question 85
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which movie won best picture the year I was born, 1984?', 'Quel film a gagné l''Oscar du meilleur film l''année de ma naissance, en 1984 ?', 11, 1, 0, 0, 0, CURDATE(), 1, 1,
  '(ID_MOVIE IN (279) OR ID_MOVIE IN (11050))', NULL, 'Award year is the ceremony: Terms of Endearment (ceremony 1984) or Amadeus (film of 1984); was empty once.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which movie won best picture the year I was born, 1984?') AS guard);

-- judge question 86
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which films switch aspect ratio during the film, as Top Gun: Maverick does?', 'Quels films changent de format d''image en cours de film, comme Top Gun : Maverick ?', 3, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0 AND (ID_MOVIE IN (155) OR ID_MOVIE IN (157336))', NULL, 'A technical format shared by IMAX sequences: The Dark Knight, Interstellar.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films switch aspect ratio during the film, as Top Gun: Maverick does?') AS guard);

-- judge question 88
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What is the longest-running TV series, in seasons and episodes, excluding soap operas?', 'Quelle est la série TV la plus longue, en saisons et en nombre d''épisodes, hors soaps ?', 6, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0 AND ID_SERIE NOT IN (6480)', NULL, 'A television series excluding soaps is not a reality show: House Hunters must not win.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What is the longest-running TV series, in seasons and episodes, excluding soap operas?') AS guard);

-- judge question 89
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'What is the average length of a Marvel movie?', 'Quelle est la durée moyenne d''un film Marvel ?', 88, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) == 1', '(?i)AVG ?[(]', 'One average over Marvel feature films; 99 min on 2026-12-14 came from shorts and animated films counted in.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'What is the average length of a Marvel movie?') AS guard);

-- judge question 91
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Is there a sequel to Blade Runner?', 'Existe-t-il une suite à Blade Runner ?', 47, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (335984)', NULL, 'A sequel read from the collection: Blade Runner 2049.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Is there a sequel to Blade Runner?') AS guard);

-- judge question 93
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Who wrote the book The Godfather is based on?', 'Qui a écrit le livre dont Le Parrain est adapté ?', 83, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (3083)', NULL, 'The author of the source work: Mario Puzo.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Who wrote the book The Godfather is based on?') AS guard);

-- judge question 95
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Christopher Nolan vs Denis Villeneuve: who has the better ratings?', 'Christopher Nolan contre Denis Villeneuve : qui a les meilleures notes ?', 91, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_PERSON IN (525, 137427)', NULL, 'Two directors compared on their directing credits; timed out on pv7 (2026-12-14).'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Christopher Nolan vs Denis Villeneuve: who has the better ratings?') AS guard);

-- judge question 96
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which film has won the most Oscars in history?', 'Quel est le film le plus primé de l''histoire des Oscars ?', 11, 1, 0, 0, 0, CURDATE(), 1, 1,
  '(ID_MOVIE IN (665) OR ID_MOVIE IN (597) OR ID_MOVIE IN (122))', NULL, 'Wins counted over the Academy Awards categories (FASTAPI-TEXT2SQL-397): Ben-Hur, Titanic, The Return of the King, eleven each.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which film has won the most Oscars in history?') AS guard);

-- judge question 98
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Which French film has been the most successful worldwide of all time?', 'Quel est le film français qui a eu le plus de succès dans le monde, toutes époques confondues ?', 22, 1, 0, 0, 0, CURDATE(), 1, 1,
  'ID_MOVIE IN (77338) AND ID_MOVIE NOT IN (280)', NULL, 'A nationality is not a production country: Terminator 2 has French money (FASTAPI-TEXT2SQL-449); The Intouchables.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which French film has been the most successful worldwide of all time?') AS guard);

-- judge question 99
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'good movies like Inception', 'de bons films comme Inception', 50, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0 AND ID_MOVIE NOT IN (9620, 353491)', NULL, 'Similar films of quality: Paycheck and The Dark Tower are neither.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'good movies like Inception') AS guard);

-- judge question 100
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, LONG_DESC)
SELECT 'Has a Louis de Funès film ever been released in theatres in the United States?', 'Est-ce qu''un film de Louis de Funès est déjà sorti en salles aux États-Unis ?', 90, 1, 0, 0, 0, CURDATE(), 1, 1,
  'COUNT(*) &gt; 0', NULL, 'A US theatrical release date of an actor''s films (yes: Rabbi Jacob); read as ''directed by'' once.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Has a Louis de Funès film ever been released in theatres in the United States?') AS guard);

-- Check: the new rows.
SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, QUESTION, ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION WHERE QUESTION IN ('Which actors have played Batman?', 'Which actor and director have worked together the most?', 'Who played James Bond the most times?', 'Is there an actor who appeared in every movie by one director?', 'Movies where the dog dies', 'Which film directors starred in more than one of their own movies?', 'Who is the youngest person to win the Oscar for best actress?', 'What films did Leonardo DiCaprio and Kate Winslet make together?', 'What is the highest grossing movie of all time, what was its budget, and was it also a critical success?', 'Tom Hanks movies from the 90s', 'What is the biggest box office flop of all time?', 'Has a sequel ever beaten its original at the box office, and how much did each make?', 'What was Heath Ledger''s last film?', 'Which Friends episode has the highest rating?', 'Who directed the most episodes of Breaking Bad?', 'Which American television series has the most seasons?', 'French comedies from the 2000s', 'Which episodes of any series have a perfect 10/10 IMDb score?', 'What is the highest IMDb rating for a Doctor Who episode?', 'Which actors died in 2016?', 'Has a child actor ever won an Oscar?', 'Black and white movies made after 2000', 'Which actresses were nominated for Oscars several times without ever winning?', 'Which movie has the biggest budget of all time?', 'What was the last black and white film to win the Best Picture Oscar?', 'Who was the voice of Woody in Toy Story?', 'Has a sequel ever won an Oscar?', 'What did Quentin Tarantino do before Reservoir Dogs?', 'What movie did The Color Purple lose the Oscar to?', 'Which directors have won the Palme d''Or twice?', 'Who died while filming Harry Potter?', 'What was the last film John Wayne made before his death?', 'How old was Dwayne Johnson in his first movie?', 'Which actors appeared in both Game of Thrones and the Harry Potter movies?', 'Is there an actor who was in Doctor Who, Harry Potter and The Lord of the Rings?', 'What was Scarlett Johansson''s first film?', 'French series on Netflix', 'Are there directors who made only one film, and it was really good?', 'Are there any good French films that came out from 2010 to 2024?', 'Movies with Alain Delon and Jean-Paul Belmondo', 'Who played the Joker?', 'Disney movies from when I was a kid, 1990 to 1999', 'Which movie won best picture the year I was born, 1984?', 'Which films switch aspect ratio during the film, as Top Gun: Maverick does?', 'What is the longest-running TV series, in seasons and episodes, excluding soap operas?', 'What is the average length of a Marvel movie?', 'Is there a sequel to Blade Runner?', 'Who wrote the book The Godfather is based on?', 'Christopher Nolan vs Denis Villeneuve: who has the better ratings?', 'Which film has won the most Oscars in history?', 'Which French film has been the most successful worldwide of all time?', 'good movies like Inception', 'Has a Louis de Funès film ever been released in theatres in the United States?')
ORDER BY ID_T2S_EVALUATION;
