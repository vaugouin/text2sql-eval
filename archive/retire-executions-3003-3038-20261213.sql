-- Retire the 4 live executions of evaluations 3003 and 3038 (screenplay figures of one film) on
-- API 1.1.21 in the production namespace (entity extraction and text-to-SQL on gpt-6-sol, entity
-- identification on gpt-6.2-sol), English and French, so the evaluator asks them again on the
-- SAME version after a fix of the API.
--
-- WHY. The campaign of 2026-12-13 (report-screenplay-campaign-api-1-1-21-20261213.txt) failed
-- twice: 3003 en "How many scenes are in the screenplay of The Godfather?" and 3038 fr "Combien
-- de lieux compte le scénario du Parrain ?". In both the SQL step had read the right column on
-- the film's row; the answer-entity classifier of the API then expected 'technical' or
-- 'location', and its guard made the query regenerate on the wrong table. The API received one
-- example in the classifier rules the same day (fastapi-text2sql main e5ca0de, version unchanged
-- at 1.1.21), loaded by the green instance at 14:33 UTC. text2sql-eval.py skips an evaluation
-- that already has a live execution for the same API version, models and language, so without
-- this file the evaluator would keep the four runs of the morning. The two passing runs (3003 fr,
-- 3038 en) are retired too: the same classifier decides them, and before the fix it gave the
-- same wrong 'location' to the English twin of 3038 (5 calls of 5, measured off production).
-- The 2 rows of the 2026-12-08 baseline of 3003 (entity identification on gpt-6.1-sol, another
-- namespace) are left alone; 3038 has no baseline. Phase 10 of the next run hard-deletes the
-- retired rows; their JSON exports stay under shared_data/text2sql-eval/evaluation_execution/.
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-3003-3038-20261213.sql
-- Expected: section 1 shows 4 rows (3003 en and 3038 fr below 1, 3003 fr and 3038 en at 1),
-- section 2 retires 4, section 3 shows no gpt-6.2-sol row left and 2 gpt-6.1-sol rows untouched.
-- Then the rerun, both languages (the evaluator targets the green instance for 1.1.21):
--   EVAL_IDS=3003,3038 API_VERSION=1.1.21 ./text2sql-eval.sh

-- ===========================================================================
-- 1. What is there. Read-only: 4 rows expected, 2 per evaluation.
-- ===========================================================================
SELECT ID_ROW, ID_T2S_EVALUATION, LANG, TIM_EXECUTION, ASSERTIONS_TOTAL_SCORE AS TOTAL, FIRST_PASS_FAILURE_CODE
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND TEXT2SQL_MODEL = 'gpt-6-sol'
  AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND ID_T2S_EVALUATION IN (3003, 3038)
ORDER BY ID_T2S_EVALUATION, LANG;

-- ===========================================================================
-- 2. Retire them. Soft delete only (DELETED = 1), what every evaluator query filters on.
-- ===========================================================================
UPDATE T_WC_T2S_EVALUATION_EXECUTION
SET DELETED = 1, TIM_UPDATED = NOW()
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND TEXT2SQL_MODEL = 'gpt-6-sol'
  AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND ID_T2S_EVALUATION IN (3003, 3038);
SELECT ROW_COUNT() AS retired;

-- ===========================================================================
-- 3. Check: no live row left in the production namespace, the 2 baseline rows of 3003 still live.
-- ===========================================================================
SELECT COMPLEX_MODEL, COUNT(*) AS still_live
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND ID_T2S_EVALUATION IN (3003, 3038)
GROUP BY COMPLEX_MODEL;
