-- PROVIDER-INDEP-004, 2026-12-18. Retire the live executions of evaluation 2538 ("Movies based on
-- a true story") on API 1.1.21, production models, Gemini embeddings arm only
-- (gemini-embedding-2), English and French: 2 rows expected.
--
-- WHY. On 2026-12-17 the Gemini topic threshold 82.85 refused both "based on true story" (69.0)
-- and the right topic "real story" (80.0), and 2538 failed in both languages. fastapi-text2sql
-- 77da96c (2026-12-18) drops that override, so Gemini topics share 73.85 and "real story" should
-- now be accepted, as it is under text-embedding-3-large. The evaluator skips an evaluation that
-- already has a live execution for the same version, models, embeddings model and language, and
-- the threshold changed without a version bump: these two rows must be retired before re-running.
-- The OpenAI rows of 2538 stay live.
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-2538-gemini-provider-indep-004.sql
-- Expected: section 1 shows en 1 and fr 1, section 2 retired = 2, section 3 still_live = 0.

-- ===========================================================================
-- 1. Live rows, per language. Read-only.
-- ===========================================================================
SELECT x.LANG, COUNT(*) AS LIVE
FROM T_WC_T2S_EVALUATION_EXECUTION x
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND x.ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND x.TEXT2SQL_MODEL = 'gpt-6-sol'
  AND x.COMPLEX_MODEL = 'gpt-6.2-sol'
  AND x.RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND x.VISION_MODEL IS NULL
  AND (x.CACHE_PASS IS NULL OR x.CACHE_PASS = 0)
  AND x.ID_T2S_EVALUATION = 2538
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
  AND x.ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND x.TEXT2SQL_MODEL = 'gpt-6-sol'
  AND x.COMPLEX_MODEL = 'gpt-6.2-sol'
  AND x.RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND x.VISION_MODEL IS NULL
  AND (x.CACHE_PASS IS NULL OR x.CACHE_PASS = 0)
  AND x.ID_T2S_EVALUATION = 2538
  AND x.EMBEDDING_MODEL = 'gemini-embedding-2';
SELECT ROW_COUNT() AS retired;

-- ===========================================================================
-- 3. Check: nothing live left.
-- ===========================================================================
SELECT COUNT(*) AS still_live
FROM T_WC_T2S_EVALUATION_EXECUTION x
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND x.ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND x.TEXT2SQL_MODEL = 'gpt-6-sol'
  AND x.COMPLEX_MODEL = 'gpt-6.2-sol'
  AND x.RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND x.VISION_MODEL IS NULL
  AND (x.CACHE_PASS IS NULL OR x.CACHE_PASS = 0)
  AND x.ID_T2S_EVALUATION = 2538
  AND x.EMBEDDING_MODEL = 'gemini-embedding-2';
