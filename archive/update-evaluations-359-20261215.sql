-- FASTAPI-TEXT2SQL-359: evaluation 2584 asks for the list of the James Bond actors instead of
-- their count (decision of Philippe, 2026-12-15).
--
-- WHY
-- "How many actors have played James Bond?" asserted 6, the Eon actors. With the character
-- entity in service (API 1.1.21) the API counts 16, and all 16 are in the data for a reason:
-- the six, Bob Simmons (James Bond of the gunbarrel sequence of Dr. No, per Wikidata), Barry
-- Nelson and David Niven (Casino Royale 1954 and 1967), and seven credits spelled "James Bond"
-- in other films (parodies, a documentary, a 1917 namesake, a placeholder film).
-- Scoped to the James Bond collection the count would still be 7 or 8, never 6
-- (tmdb-movie-preprocess doc/sql/check-079-charlot-and-bond-20261215.txt). A count of 6 would
-- need a rule written for this one question. So the question becomes the list, and the
-- assertion asks that the six Eon actors be in it: Sean Connery 738, George Lazenby 10167,
-- Roger Moore 10222, Timothy Dalton 10669, Pierce Brosnan 517, Daniel Craig 8784. The other
-- portrayals are allowed.
--
-- Guarded on the id and the old English question: 1 row updated on the first run, 0 after.
--
-- ROUTING: UPDATE on T_WC_T2S_EVALUATION only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/update-evaluations-359-20261215.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- Before.
SELECT ID_T2S_EVALUATION, QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE,
       ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION = 2584;

UPDATE T_WC_T2S_EVALUATION
  SET QUESTION = 'Which actors have played James Bond?',
      QUESTION_FR = 'Quels acteurs ont joué James Bond ?',
      ASSERTIONS_QUERY_RESULT = 'ID_PERSON IN (738, 10167, 10222, 10669, 517, 8784)',
      ASSERTIONS_RESULT_SHAPE = 'result_kind == entity_rows',
      TIM_UPDATED = NOW()
  WHERE ID_T2S_EVALUATION = 2584
    AND QUESTION = 'How many actors have played James Bond?'
    AND ASSERTIONS_QUERY_RESULT = 'COUNT(*) == 1 AND CELL(0, 0) == 6';
SELECT ROW_COUNT() AS ROWS_UPDATED;

-- After.
SELECT ID_T2S_EVALUATION, QUESTION, QUESTION_FR, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION = 2584;
