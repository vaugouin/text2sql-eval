-- Retire the 22 live executions of evaluations 3001 to 3011 (first screenplay lot) on API 1.1.21
-- in the production namespace (entity extraction and text-to-SQL on gpt-6-sol, entity
-- identification on gpt-6.2-sol), English and French, so the evaluator asks them again on the
-- SAME version as a regression test.
--
-- WHY. On 2026-12-12 the text-to-SQL prompt of the API gained two columns of
-- T_WC_T2S_MOVIE_SCRIPT (LOCATION_COUNT, NIGHT_SCENE_SHARE) and their rules (night share,
-- locations, interiors, a character's share of the dialogue), under the unchanged version 1.1.21.
-- Evaluations 3001 to 3011 read the same table and all 22 runs passed on 2026-12-11 (rows listed
-- in check-screenplay-campaign-20261212-20261212.txt, section 3): they are the regression set of
-- that prompt change. text2sql-eval.py skips an evaluation that already has a live execution for
-- the same API version, models and language, so without this file the campaign would only
-- re-score the answers stored on 2026-12-11 and prove nothing about the new prompt.
-- The 22 rows of the 2026-12-08 baseline (entity identification on gpt-6.1-sol, another
-- namespace) are left alone. Phase 10 of the next run hard-deletes the retired rows; their JSON
-- exports stay under shared_data/text2sql-eval/evaluation_execution/.
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-3001-3011-20261212.sql
-- Expected: section 1 shows 22 rows (all TOTAL 1), section 2 retires 22, section 3 shows 0 live
-- rows left and 22 baseline rows untouched.
-- Then the campaign, both languages, with the 11 new screenplay questions 3035 to 3045:
--   EVAL_IDS=3001,3002,3003,3004,3005,3006,3007,3008,3009,3010,3011,3035,3036,3037,3038,3039,3040,3041,3042,3043,3044,3045 API_VERSION=1.1.21 ./text2sql-eval.sh

-- ===========================================================================
-- 1. What is there. Read-only: 22 rows expected, 11 per language.
-- ===========================================================================
SELECT ID_ROW, ID_T2S_EVALUATION, LANG, TIM_EXECUTION, ASSERTIONS_TOTAL_SCORE AS TOTAL, FIRST_PASS_FAILURE_CODE
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND TEXT2SQL_MODEL = 'gpt-6-sol'
  AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND ID_T2S_EVALUATION BETWEEN 3001 AND 3011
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
  AND ID_T2S_EVALUATION BETWEEN 3001 AND 3011;
SELECT ROW_COUNT() AS retired;

-- ===========================================================================
-- 3. Check: 0 live rows left in the production namespace, the 22 baseline rows still live.
-- ===========================================================================
SELECT COMPLEX_MODEL, COUNT(*) AS still_live
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND ID_T2S_EVALUATION BETWEEN 3001 AND 3011
GROUP BY COMPLEX_MODEL;
