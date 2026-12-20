-- PROVIDER-INDEP-004, 2026-12-20. Retire every live execution of the all-Gemini configuration on
-- API 1.1.21 (entity extraction and text-to-SQL gemini-3.8-flash, entity identification
-- gemini-4-neon, result entity gemini-3.5-flash-lite, embeddings gemini-embedding-2), English and
-- French: 16 rows expected (13 en, 3 fr), the smoke test of 2026-12-15.
--
-- WHY. That smoke test ran before the per-model embedding thresholds (fastapi-text2sql 77da96c,
-- 2026-12-18) and before the t2scharacters embeddings strategy with its cast-credit test (a7c22d3
-- and dca8fcd, 2026-12-19), all shipped without a version bump. The evaluator skips an evaluation
-- that already has a live execution for the same version, models, embeddings model and language,
-- so the full Gemini campaign would keep these 16 old results instead of asking again. Retired
-- here, every question of the campaign runs on today's code.
-- The OpenAI rows and the production-models rows with Gemini embeddings stay live.
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-all-gemini-smoke-provider-indep-004.sql
-- Expected: section 1 shows en 13 and fr 3 (evaluations listed), section 2 retired = 16,
-- section 3 still_live = 0. The next campaign's phase 10 hard-deletes the retired rows.

-- ===========================================================================
-- 1. Live rows, per language, with their evaluations. Read-only.
-- ===========================================================================
SELECT x.LANG, COUNT(*) AS LIVE,
       GROUP_CONCAT(x.ID_T2S_EVALUATION ORDER BY x.ID_T2S_EVALUATION) AS EVALUATIONS,
       MIN(x.TIM_EXECUTION) AS FIRST_RUN, MAX(x.TIM_EXECUTION) AS LAST_RUN
FROM T_WC_T2S_EVALUATION_EXECUTION x
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND x.ENTITY_EXTRACTION_MODEL = 'gemini-3.8-flash'
  AND x.TEXT2SQL_MODEL = 'gemini-3.8-flash'
  AND x.COMPLEX_MODEL = 'gemini-4-neon'
  AND x.RESULT_ENTITY_MODEL = 'gemini-3.5-flash-lite'
  AND x.EMBEDDING_MODEL = 'gemini-embedding-2'
GROUP BY x.LANG
ORDER BY x.LANG;

-- ===========================================================================
-- 2. Retire them. Soft delete only (DELETED = 1), what every evaluator query filters on.
-- ===========================================================================
UPDATE T_WC_T2S_EVALUATION_EXECUTION x
SET x.DELETED = 1, x.TIM_UPDATED = NOW()
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND x.ENTITY_EXTRACTION_MODEL = 'gemini-3.8-flash'
  AND x.TEXT2SQL_MODEL = 'gemini-3.8-flash'
  AND x.COMPLEX_MODEL = 'gemini-4-neon'
  AND x.RESULT_ENTITY_MODEL = 'gemini-3.5-flash-lite'
  AND x.EMBEDDING_MODEL = 'gemini-embedding-2';
SELECT ROW_COUNT() AS retired;

-- ===========================================================================
-- 3. Check: nothing live left.
-- ===========================================================================
SELECT COUNT(*) AS still_live
FROM T_WC_T2S_EVALUATION_EXECUTION x
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND x.ENTITY_EXTRACTION_MODEL = 'gemini-3.8-flash'
  AND x.TEXT2SQL_MODEL = 'gemini-3.8-flash'
  AND x.COMPLEX_MODEL = 'gemini-4-neon'
  AND x.RESULT_ENTITY_MODEL = 'gemini-3.5-flash-lite'
  AND x.EMBEDDING_MODEL = 'gemini-embedding-2';
