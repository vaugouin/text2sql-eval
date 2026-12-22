-- Retire the seven French executions of evaluations 2971-3011 that failed on API 1.1.21 on
-- 2026-12-11 (2978, 2981, 2982, 2984, 2990, 3003, 3004), so the evaluator re-runs them on the
-- SAME version after the API fixes deployed on brown and green that afternoon
-- (fastapi-text2sql 30ed3d4: French production labels inside long phrases, no STATUS filter on
-- a production event, film sources by TARGET_ID_MOVIE, "du Parrain" extracted as "Le Parrain").
--
-- WHY. text2sql-eval.py skips any evaluation that already has a live execution row for the
-- same API_VERSION, models and LANG. The second campaign of 2026-12-11 therefore re-ran
-- nothing: it only re-scored the stored answers with the corrected assertions. Philippe keeps
-- 1.1.21 (decision of 2026-12-10), so these 7 rows are soft-deleted here; phase 10 of the next
-- run hard-deletes them. Their exports stay on the PC under
-- shared_data/text2sql-eval/evaluation_execution/001.001.021_fr_gpt-6-sol_gpt-6-sol_gpt-6-2-sol_re-gpt-6-luna/.
-- The English runs all pass and keep their rows.
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-2971-3011-fr-20261211.sql
-- Expected: section 1 shows 7 rows, section 2 updates 7 rows, section 3 shows 0.
-- Then the rerun, French only:
--   EVAL_LANGUAGE=fr EVAL_IDS=2978,2981,2982,2984,2990,3003,3004 API_VERSION=1.1.21 ./text2sql-eval.sh

-- ===========================================================================
-- 1. What is there. Read-only: 7 rows expected.
-- ===========================================================================
SELECT ID_ROW, ID_T2S_EVALUATION, LANG, TIM_EXECUTION, ASSERTIONS_TOTAL_SCORE, FIRST_PASS_FAILURE_CODE
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND LANG = 'fr'
  AND ID_T2S_EVALUATION IN (2978, 2981, 2982, 2984, 2990, 3003, 3004)
ORDER BY ID_T2S_EVALUATION;

-- ===========================================================================
-- 2. Retire them. Soft delete only (DELETED = 1), what every evaluator query filters on.
-- ===========================================================================
UPDATE T_WC_T2S_EVALUATION_EXECUTION
SET DELETED = 1, TIM_UPDATED = NOW()
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND LANG = 'fr'
  AND ID_T2S_EVALUATION IN (2978, 2981, 2982, 2984, 2990, 3003, 3004);
SELECT ROW_COUNT() AS retired;

-- ===========================================================================
-- 3. Check: 0 live rows left for them.
-- ===========================================================================
SELECT COUNT(*) AS still_live
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND LANG = 'fr'
  AND ID_T2S_EVALUATION IN (2978, 2981, 2982, 2984, 2990, 3003, 3004);
