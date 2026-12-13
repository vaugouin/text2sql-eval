-- Retire the live executions of category 52 (descriptions of a film that may not exist) and of
-- evaluation 3034 on API 1.1.21 in the production namespace (entity extraction and text-to-SQL on
-- gpt-6-sol, entity identification on gpt-6.2-sol), English and French, so the evaluator asks
-- them again on the SAME version after a fix of the API.
--
-- WHY. 3018 ("the 1973 mafia film by Martin Scorsese set in Naples, about a Russian hitman", a
-- film never made) and its typed twin 3034 failed in French on 2026-12-12: the entity
-- identification model guessed Mean Streets while writing that it is not set in Naples, and the
-- card was served. The API received a guard the next day (fastapi-text2sql PR #55, main 2727dd9,
-- version unchanged at 1.1.21): the model lists the clues its guess does not satisfy, and a
-- non-empty list withholds the guess and asks the user instead. Green loaded it on 2026-12-13 at
-- about 15:09 UTC. text2sql-eval.py skips an evaluation that already has a live execution for the
-- same API version, models and language, so without this file the evaluator would keep the runs
-- made before the guard. The whole of category 52 is retired, not only the two failures: the
-- riddles that do have a film (Groundhog Day, Taxi Driver, The Office, Hachi) are the regression
-- check, since a guard that lists clues too eagerly would turn their answers into questions.
-- Rows of other namespaces (gpt-6-sol, gpt-6.1-sol entity identification) are left alone. Phase 10
-- of the next run hard-deletes the retired rows; their JSON exports stay under
-- shared_data/text2sql-eval/evaluation_execution/.
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-442-category-52-20261213.sql
-- Expected: section 1 lists the evaluations of category 52 plus 3034, section 2 their live rows,
-- section 3 retires that many, section 4 shows no gpt-6.2-sol row left, section 5 prints the
-- EVAL_IDS list. Then the rerun, both languages (the evaluator targets green for 1.1.21):
--   EVAL_IDS=<list of section 5> EVAL_LANGUAGE=fr ./text2sql-eval.sh
--   EVAL_IDS=<list of section 5> EVAL_LANGUAGE=en ./text2sql-eval.sh
-- The ticket asks for three runs of 3018 and 3034: rerun this file between runs.

-- ===========================================================================
-- 1. The evaluations concerned. Read-only.
-- ===========================================================================
SELECT ID_T2S_EVALUATION, ID_T2S_EVALUATION_CATEGORY AS CAT, LEFT(QUESTION, 90) AS QUESTION, ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION
WHERE DELETED = 0
  AND IS_EVAL = 1
  AND (ID_T2S_EVALUATION_CATEGORY = 52 OR ID_T2S_EVALUATION = 3034)
ORDER BY ID_T2S_EVALUATION;

-- ===========================================================================
-- 2. Their live executions in the production namespace. Read-only.
-- ===========================================================================
SELECT x.ID_ROW, x.ID_T2S_EVALUATION, x.LANG, x.TIM_EXECUTION, x.ASSERTIONS_TOTAL_SCORE AS TOTAL, x.FIRST_PASS_FAILURE_CODE
FROM T_WC_T2S_EVALUATION_EXECUTION x
JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION = x.ID_T2S_EVALUATION
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND x.ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND x.TEXT2SQL_MODEL = 'gpt-6-sol'
  AND x.COMPLEX_MODEL = 'gpt-6.2-sol'
  AND e.DELETED = 0
  AND e.IS_EVAL = 1
  AND (e.ID_T2S_EVALUATION_CATEGORY = 52 OR e.ID_T2S_EVALUATION = 3034)
ORDER BY x.ID_T2S_EVALUATION, x.LANG;

-- ===========================================================================
-- 3. Retire them. Soft delete only (DELETED = 1), what every evaluator query filters on.
-- ===========================================================================
UPDATE T_WC_T2S_EVALUATION_EXECUTION x
JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION = x.ID_T2S_EVALUATION
SET x.DELETED = 1, x.TIM_UPDATED = NOW()
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND x.ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND x.TEXT2SQL_MODEL = 'gpt-6-sol'
  AND x.COMPLEX_MODEL = 'gpt-6.2-sol'
  AND e.DELETED = 0
  AND e.IS_EVAL = 1
  AND (e.ID_T2S_EVALUATION_CATEGORY = 52 OR e.ID_T2S_EVALUATION = 3034);
SELECT ROW_COUNT() AS retired;

-- ===========================================================================
-- 4. Check: no live gpt-6.2-sol row left; rows of other namespaces untouched.
-- ===========================================================================
SELECT x.COMPLEX_MODEL, COUNT(*) AS still_live
FROM T_WC_T2S_EVALUATION_EXECUTION x
JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION = x.ID_T2S_EVALUATION
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND e.DELETED = 0
  AND e.IS_EVAL = 1
  AND (e.ID_T2S_EVALUATION_CATEGORY = 52 OR e.ID_T2S_EVALUATION = 3034)
GROUP BY x.COMPLEX_MODEL;

-- ===========================================================================
-- 5. The EVAL_IDS list for the rerun.
-- ===========================================================================
SELECT GROUP_CONCAT(ID_T2S_EVALUATION ORDER BY ID_T2S_EVALUATION SEPARATOR ',') AS EVAL_IDS
FROM T_WC_T2S_EVALUATION
WHERE DELETED = 0
  AND IS_EVAL = 1
  AND (ID_T2S_EVALUATION_CATEGORY = 52 OR ID_T2S_EVALUATION = 3034);
