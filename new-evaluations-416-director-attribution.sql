-- Defect-closing evaluations for FASTAPI-TEXT2SQL-416: a work the person did not direct as a whole
-- is ranked as "his film".
--
-- THE DEFECTS (found 2026-11-24 with the verify-api skill on violet 1.1.20, cache read and write off).
-- 1. Anthology. "What are the 5 longest films directed by Christopher Nolan?" ranks first
--    "Cinema16: British Short Films" (ID_MOVIE 126444, tt0368644): a 2003 DVD compilation of 15
--    shorts by 15 directors (VIDEO = 1, RUNTIME 203, IS_SHORT_FILM 0), where Nolan directed one
--    short. The SQL is literally right (CREW_DEPARTMENT = 'Directing', ORDER BY RUNTIME DESC), but
--    203 minutes is the sum of fifteen films, none of them his except one. The same row tops "the
--    3 longest films directed by Ridley Scott" (Scott is one of the fifteen too), and would top any
--    of them: Martin Parr, Peter Greenaway, Brian Percival, John Smith, Adrian McDowall, Lynne
--    Ramsay, Stephen Daldry, Simon Ellis, Jim Gillespie, Charles Guard, Mike Leigh, Toby
--    MacDonald, Asif Kapadia.
-- 2. Possessive. "What is Christopher Nolan's longest film?" returns "Zack Snyder's Justice League"
--    (ID_MOVIE 791373, 242 min): the SQL keeps every crew job except Thanks and In Memory Of, so
--    an executive-producer credit counts. Evaluation 2725 already pins two producer credits of
--    his (49521 Man of Steel, 209112 Batman v Superman) as counter-examples on a list question.
--
-- THE ASSERTIONS name what went wrong, not today's answer: the intruders as NOT IN counter-examples
-- (never give these rows a refresh SQL: process 70 would overwrite the NOT IN), plus the row
-- count. No IN list, so they do not age when a new film is added.
--
-- WHAT. Four questions, EN and FR in the same row, category 4 (Movies, cast and crew) like 2571
-- "The five longest films directed by Martin Scorsese". Question 4 is French-native.
-- FLAGS: IS_EVAL = 1, IS_SAMPLE = 1, IS_SHOWCASE = 0 (a counter-example lists no entity to show).
-- RE-RUN GUARD: INSERT ... SELECT ... WHERE NOT EXISTS on the English question.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only: voie 1. Commit and push before running.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-416-director-attribution.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. Anthology, the reported case
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'What are the 5 longest films directed by Christopher Nolan?',
       'Quels sont les 5 films les plus longs réalisés par Christopher Nolan ?',
       4, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE NOT IN (126444) AND COUNT(*) == 5',
       'representation == ranked-bars; intent.task == rank',
       'Found 2026-11-24 by the verify-api smoke probe (violet 1.1.20): the anthology Cinema16: British Short Films (126444, a DVD of 15 shorts by 15 directors, 203 min) ranks first because Nolan directed one of its shorts. FASTAPI-TEXT2SQL-416.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'What are the 5 longest films directed by Christopher Nolan?') AS guard);

-- 2. Anthology, another of its fifteen directors
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'What are the 3 longest films directed by Ridley Scott?',
       'Quels sont les 3 films les plus longs réalisés par Ridley Scott ?',
       4, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE NOT IN (126444) AND COUNT(*) == 3',
       'representation == ranked-bars; intent.task == rank',
       'Same defect as the Nolan question, checked 2026-11-24 on violet 1.1.20: Cinema16: British Short Films (126444) ranks first, ahead of House of Gucci and Napoleon, because Ridley Scott directed one of its fifteen shorts. FASTAPI-TEXT2SQL-416.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'What are the 3 longest films directed by Ridley Scott?') AS guard);

-- 3. Possessive: "his film" counts a producer credit
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'What is Christopher Nolan''s longest film?',
       'Quel est le film le plus long de Christopher Nolan ?',
       4, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE NOT IN (126444, 791373, 209112, 49521) AND COUNT(*) == 1',
       'intent.task == rank',
       'Found 2026-11-24 with the verify-api skill (violet 1.1.20): the SQL keeps every crew job, so Zack Snyder''s Justice League (791373, 242 min, Nolan executive producer) is returned as his longest film. Counter-examples: that film, the anthology 126444, and his two producer credits already pinned by 2725 (49521, 209112). FASTAPI-TEXT2SQL-416.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'What is Christopher Nolan''s longest film?') AS guard);

-- 4. Anthology, French-native, superlative on one row
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'What is the longest film directed by Mike Leigh?',
       'Quel est le plus long film réalisé par Mike Leigh ?',
       4, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE NOT IN (126444) AND COUNT(*) == 1',
       'intent.task == rank',
       'Checked 2026-11-24 in French on violet 1.1.20: returns Cinema16: British Short Films (126444, 203 min), the anthology of fifteen shorts where Mike Leigh directed one, instead of one of his features. French-native question. FASTAPI-TEXT2SQL-416.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'What is the longest film directed by Mike Leigh?') AS guard);

SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, LEFT(QUESTION, 70) AS QUESTION, ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION
WHERE LONG_DESC LIKE '%FASTAPI-TEXT2SQL-416%'
ORDER BY ID_T2S_EVALUATION;
