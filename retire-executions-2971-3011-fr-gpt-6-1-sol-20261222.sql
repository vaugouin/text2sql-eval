-- Retire the 41 French executions of evaluations 2971 to 3011 (categories 73 production
-- history, 74 influences, versions and songs, 75 screenplays) in the gpt-6-sol reference arm of
-- API 1.1.21 (entity extraction and text-to-SQL on gpt-6-sol, entity identification on
-- gpt-6.1-sol, result_entity on gpt-6-luna, Flex), so the evaluator asks them again with the
-- same models.
--
-- WHY. This arm ran them on 2026-12-08 and passed 3 of 41, before the data or assertions they
-- need were in place. The production arm (entity identification on gpt-6.2-sol) passes 41 of 41
-- in French since 2026-12-14, Gemini 3.8 Flash too on 2026-12-21. In English the same 41 stale
-- rows gave Claude Sonnet 5.6 a false gain of 37 questions; retired and run again on 2026-12-22,
-- the arm passed 40 of 41. This file does the same before the French Sonnet 5.6 campaign is
-- compared with it. text2sql-eval.py skips any evaluation that already has a live execution for
-- the same API version, models and language, hence the retirement. The production arm and the
-- English rows are left alone. Phase 10 of the next run hard-deletes the retired rows; their JSON
-- exports stay on the PC under
-- shared_data/text2sql-eval/evaluation_execution/001.001.021_fr_gpt-6-sol_gpt-6-sol_gpt-6-1-sol_re-gpt-6-luna/.
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-2971-3011-fr-gpt-6-1-sol-20261222.sql
-- Expected: section 1 shows 41 rows (3 with TOTAL 1), section 2 retires 41, section 3 shows 0.

-- ===========================================================================
-- 1. What is there. Read-only: 41 rows expected, executed on 2026-12-08.
-- ===========================================================================
SELECT ID_ROW, ID_T2S_EVALUATION, TIM_EXECUTION, ASSERTIONS_TOTAL_SCORE AS TOTAL, FIRST_PASS_FAILURE_CODE
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND LANG = 'fr'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND TEXT2SQL_MODEL = 'gpt-6-sol'
  AND COMPLEX_MODEL = 'gpt-6.1-sol'
  AND RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND VISION_MODEL IS NULL
  AND (EMBEDDING_MODEL IS NULL OR EMBEDDING_MODEL = 'text-embedding-3-large')
  AND ID_T2S_EVALUATION BETWEEN 2971 AND 3011
ORDER BY ID_T2S_EVALUATION;

-- ===========================================================================
-- 2. Retire them. Soft delete only (DELETED = 1), what every evaluator query filters on.
-- ===========================================================================
UPDATE T_WC_T2S_EVALUATION_EXECUTION
SET DELETED = 1, TIM_UPDATED = NOW()
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND LANG = 'fr'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND TEXT2SQL_MODEL = 'gpt-6-sol'
  AND COMPLEX_MODEL = 'gpt-6.1-sol'
  AND RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND VISION_MODEL IS NULL
  AND (EMBEDDING_MODEL IS NULL OR EMBEDDING_MODEL = 'text-embedding-3-large')
  AND ID_T2S_EVALUATION BETWEEN 2971 AND 3011;
SELECT ROW_COUNT() AS retired;

-- ===========================================================================
-- 3. Check: 0 live rows left for them in this arm.
-- ===========================================================================
SELECT COUNT(*) AS still_live
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND LANG = 'fr'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND TEXT2SQL_MODEL = 'gpt-6-sol'
  AND COMPLEX_MODEL = 'gpt-6.1-sol'
  AND RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND VISION_MODEL IS NULL
  AND (EMBEDDING_MODEL IS NULL OR EMBEDDING_MODEL = 'text-embedding-3-large')
  AND ID_T2S_EVALUATION BETWEEN 2971 AND 3011;
