-- Defect-closing evaluations for FASTAPI-TEXT2SQL-295 (2026-12-09): a question the API cannot
-- turn into a search must say so in words a visitor can read.
--
-- THE DEFECT. On the public demo (t2s-front, API 1.1.21), an LLM judge asked 100 new questions
-- on 2026-12-07. Three came back with no row and the page printed
-- "Error: Complex entity resolution is required before SQL generation": a sentence written for
-- whoever maintains the pipeline, in `error`, with no `error_code`. Two others hit the 60 s
-- statement cap: the page showed the sentence written before the query ran ("Here are..."),
-- then the timeout error, then a red "No", the verdict of an empty result that no query had
-- returned. The same bare `error` is in the two 1.1.21 campaigns: 4 executions in English and 3
-- in French (2458, 2977, 2988, 2989, 2998), found by the new bank-wide invariant of
-- check-result-shape.py.
--
-- THE ASSERTIONS name what went wrong, not today's answer, and none of them asks the question to
-- fail: a run that returns rows passes them all. They live in ASSERTIONS_RESULT_SHAPE (out of
-- score, read by check-result-shape.py), with the clauses added to result_shape_assertions.py
-- for this ticket:
--   error_worded == true                  an `error`, if any, carries an `error_code`, and no
--                                         `verdict` representation stands on it
--   error !~ Complex entity resolution    the internal sentence itself never comes back
--   representation != verdict             on a "which" question, never a Yes / No
-- The three scored columns stay empty on purpose: the right answer to these questions is not
-- settled (rows, a question back, or "the database cannot say"), only the way to fail is.
--
-- WHAT. Five questions, EN and FR in the same row, the five the judge campaign flagged. The
-- French wording of row 3 is the judge's; the others were asked in English.
-- Categories: 85 (Movies - Half-remembered plots), 35 (People - Births, deaths and lives),
-- 27 (People - Cast, crew and collaborations), 52 (Trick questions and puzzles).
-- FLAGS: IS_EVAL = 1, IS_SAMPLE = 0 (a question the API may decline is not one to offer on the
-- samples page), IS_SHOWCASE = 0.
-- RE-RUN GUARD: INSERT ... SELECT ... WHERE NOT EXISTS on the English question.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only: voie 1 (pv7). Commit and push before running.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-declined-question-20261209.sql
-- Expected: 5 rows on first run, 0 on rerun; the closing SELECT lists the ids assigned.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. A description that identifies no film: the stronger model asks a question back, which was
--    thrown away for the internal sentence.
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'What is the Woody Allen movie with a bird and a snail?',
       'Quel est le film de Woody Allen avec un oiseau et un escargot ?',
       85, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'error_worded == true AND error !~ Complex entity resolution',
       'Public demo, judge campaign of 2026-12-07: no row and the page printed "Error: Complex entity resolution is required before SQL generation". The clues identify no film; the API must return rows or say so with an error_code and an answer a visitor can read. FASTAPI-TEXT2SQL-295.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'What is the Woody Allen movie with a bird and a snail?') AS guard);

-- 2. A circumstance the base does not record as such (who died during a shoot).
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Who died while filming Harry Potter?',
       'Qui est mort pendant le tournage de Harry Potter ?',
       35, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'error_worded == true AND error !~ Complex entity resolution',
       'Public demo, judge campaign of 2026-12-07: no row and the page printed the internal error sentence. Replayed on 2026-12-09 the same question returned rows through the best-effort filter, so the outcome varies from one run to the next; whatever it is, the error is never bare. FASTAPI-TEXT2SQL-295.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'Who died while filming Harry Potter?') AS guard);

-- 3. A family link the schema does not hold (the sons of a named person).
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'In which films did Louis de Funès act with his sons?',
       'Dans quels films Louis de Funès a-t-il joué avec ses fils ?',
       27, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'error_worded == true AND error !~ Complex entity resolution',
       'Public demo, judge campaign of 2026-12-07, asked in French: the page showed an honest sentence and the internal error sentence under it. Family links are not in the schema; the API must return rows or say so with an error_code. FASTAPI-TEXT2SQL-295.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'In which films did Louis de Funès act with his sons?') AS guard);

-- 4. A pairing over the whole credits table: interrupted at the 60 s statement cap.
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which actor and director have worked together the most?',
       'Quel acteur et quel réalisateur ont le plus travaillé ensemble ?',
       27, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'error_worded == true AND representation != verdict',
       'Public demo, judge campaign of 2026-12-07: the query was interrupted at the 60 s cap; the page announced a result, then showed the error and a red No. A "which" question never gets a Yes / No, and a timeout says the search was too heavy. FASTAPI-TEXT2SQL-295.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'Which actor and director have worked together the most?') AS guard);

-- 5. A yes / no question whose query is too heavy: no row then is not the answer "No".
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Is there an actor who appeared in every movie by one director?',
       'Y a-t-il un acteur qui a joué dans tous les films d''un même réalisateur ?',
       52, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'error_worded == true',
       'Public demo, judge campaign of 2026-12-07: the query was interrupted at the 60 s cap and the page drew a red No above the timeout error. A verdict needs a query that answered: with an error, no row is not a No. A Yes or a No from a query that ran passes. FASTAPI-TEXT2SQL-295.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'Is there an actor who appeared in every movie by one director?') AS guard);

SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, QUESTION, ASSERTIONS_RESULT_SHAPE FROM T_WC_T2S_EVALUATION
WHERE LONG_DESC LIKE '%FASTAPI-TEXT2SQL-295%' ORDER BY ID_T2S_EVALUATION;
