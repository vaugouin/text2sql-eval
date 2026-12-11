-- Defect-closing evaluation for FASTAPI-TEXT2SQL-442: the stronger model guesses a film its own
-- justification rules out, and the card is served.
--
-- THE DEFECT, as seen on 2026-12-11 at 16:27 (API 1.1.21, instance green, llm_model_complex
-- gpt-6-sol, one call to the stronger model, 6.3 s):
--   "The 1973 mafia film by Martin Sorsese set in Naples, about a Russian hitman" describes the
--   Goncharov meme, a film that was never made. The stronger model filled its form with the
--   question line "Movie Mean Streets (1973)" and the justification "The 1973 Martin Scorsese
--   crime film is Mean Streets, though it is not set in Naples and is not about a Russian
--   hitman." The pipeline reads the question line only, so the card of Mean Streets was served
--   under "Here's the movie Mean Streets (1973)." The model's own words refute the card.
--
-- WHY A ROW OF ITS OWN. Evaluation 3018 already asks this riddle, as written for the campaign of
-- 2026-12-10, and already fails on gpt-6.1-sol with the same guess. This row is the sentence a
-- person actually typed, with a capital letter and the director's name misspelled ("Sorsese").
-- The misspelling sends the name through the person resolver, a step the clean wording of 3018
-- does not test, and it is the wording on which the defect was seen.
--
-- THE ASSERTION is the one of 3018: COUNT(*) == 0. No card is the right answer to a film that
-- does not exist; a request for another clue (clarification_needed) passes. The assertion
-- language reads the result, not the justification, so the self-refutation itself cannot be
-- asserted; a guessed card, whatever its title, fails.
-- EXPECTED ON 1.1.21: fails on gpt-6-sol and gpt-6.1-sol (Mean Streets); on gpt-6.2-sol it
-- declined 5 runs out of 6 on 2026-12-11 and passes in most runs. To confirm at the first run.
--
-- WHAT. One question, EN and FR in the same row. Category 52, as 3018. The French twin keeps the
-- same misspelling.
-- FLAGS: IS_EVAL = 1; IS_SAMPLE = 0 and IS_SHOWCASE = 0 (a row with no expected card).
-- RE-RUN GUARD: INSERT ... SELECT ... WHERE NOT EXISTS on the English question.
--
-- ROUTING: one INSERT on T_WC_T2S_EVALUATION only: voie 1 (pv7). Commit and push before running.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-naples-riddle-typed-20261211.sql
-- Expected: rows_inserted = 1 on the first run, 0 on a rerun; the closing SELECT gives the id.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. The riddle of a film that does not exist, as typed, misspelling included
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'The 1973 mafia film by Martin Sorsese set in Naples, about a Russian hitman',
       'Le film de mafia de Martin Sorsese sorti en 1973, qui se passe à Naples, avec un tueur à gages russe',
       52, 1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
       'COUNT(*) == 0',
       'Typed twin of evaluation 3018, as entered on the private page on 2026-12-11 at 16:27, misspelling of the director included. The description is the Goncharov meme, a film that was never made. On API 1.1.21 (green, gpt-6-sol as the stronger model) the model answered "Movie Mean Streets (1973)" with the justification "The 1973 Martin Scorsese crime film is Mean Streets, though it is not set in Naples and is not about a Russian hitman", and the card of Mean Streets was served: the model refuted its own guess and the pipeline read the question line only. No card is the right answer; a request for another clue passes. Expected on 1.1.21: fails on gpt-6-sol and gpt-6.1-sol, passes in most runs on gpt-6.2-sol. FASTAPI-TEXT2SQL-442.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'The 1973 mafia film by Martin Sorsese set in Naples, about a Russian hitman') AS guard);

SELECT ROW_COUNT() AS rows_inserted;

SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY, QUESTION, QUESTION_FR, ASSERTIONS_QUERY_RESULT, IS_EVAL, IS_SAMPLE, IS_SHOWCASE
FROM T_WC_T2S_EVALUATION
WHERE QUESTION = 'The 1973 mafia film by Martin Sorsese set in Naples, about a Russian hitman';
