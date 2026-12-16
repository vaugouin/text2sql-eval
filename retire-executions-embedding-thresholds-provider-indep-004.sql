-- PROVIDER-INDEP-004, 2026-12-16. Retire the live executions of the 62 evaluations of
-- embedding-thresholds-provider-indep-004-ids.txt on API 1.1.21, production models (entity
-- extraction and text-to-SQL gpt-6-sol, entity identification gpt-6.2-sol, result entity
-- gpt-6-luna), in both embeddings arms (text-embedding-3-large and gemini-embedding-2), so the
-- evaluator asks them again on the SAME version.
--
-- WHY. text2sql-eval.py skips an evaluation that already has a live execution for the same API
-- version, models, embeddings model and language. The embeddings thresholds of fastapi-text2sql
-- change without a version bump (data/entity_resolution.json is hot-reloaded), so the
-- before-and-after measurement needs this file twice: once before the baseline run (the live rows
-- of these ids come from older code), once between the baseline and the run after the change.
-- Read report-embedding-thresholds-provider-indep-004.sql and keep its result BEFORE the second
-- pass: phase 10 of the next run hard-deletes retired rows (their JSON exports stay under
-- shared_data/text2sql-eval/evaluation_execution/).
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-embedding-thresholds-provider-indep-004.sql
-- Expected: section 1 counts the live rows per arm, section 2 retires that many, section 3 shows none left.

-- ===========================================================================
-- 1. Live rows, per arm and language. Read-only.
-- ===========================================================================
SELECT CASE WHEN x.EMBEDDING_MODEL = 'gemini-embedding-2' THEN 'gemini' ELSE 'openai' END AS ARM, x.LANG, COUNT(*) AS LIVE
FROM T_WC_T2S_EVALUATION_EXECUTION x
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND x.ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND x.TEXT2SQL_MODEL = 'gpt-6-sol'
  AND x.COMPLEX_MODEL = 'gpt-6.2-sol'
  AND x.RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND x.VISION_MODEL IS NULL
  AND (x.CACHE_PASS IS NULL OR x.CACHE_PASS = 0)
  AND x.ID_T2S_EVALUATION IN (30,31,34,43,68,71,119,291,292,424,495,501,502,677,723,2147,2149,2150,2226,2231,2232,2233,2234,2236,2237,2248,2295,2298,2299,2300,2448,2456,2467,2468,2469,2470,2504,2517,2518,2527,2538,2540,2541,2542,2543,2544,2545,2546,2547,2711,2922,2923,2926,2927,2928,3019,3021,3028,3042,3043,3046,3048)
  AND (x.EMBEDDING_MODEL IS NULL OR x.EMBEDDING_MODEL IN ('text-embedding-3-large', 'gemini-embedding-2'))
GROUP BY ARM, x.LANG
ORDER BY ARM, x.LANG;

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
  AND x.ID_T2S_EVALUATION IN (30,31,34,43,68,71,119,291,292,424,495,501,502,677,723,2147,2149,2150,2226,2231,2232,2233,2234,2236,2237,2248,2295,2298,2299,2300,2448,2456,2467,2468,2469,2470,2504,2517,2518,2527,2538,2540,2541,2542,2543,2544,2545,2546,2547,2711,2922,2923,2926,2927,2928,3019,3021,3028,3042,3043,3046,3048)
  AND (x.EMBEDDING_MODEL IS NULL OR x.EMBEDDING_MODEL IN ('text-embedding-3-large', 'gemini-embedding-2'));
SELECT ROW_COUNT() AS retired;

-- ===========================================================================
-- 3. Check: nothing live left in either arm.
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
  AND x.ID_T2S_EVALUATION IN (30,31,34,43,68,71,119,291,292,424,495,501,502,677,723,2147,2149,2150,2226,2231,2232,2233,2234,2236,2237,2248,2295,2298,2299,2300,2448,2456,2467,2468,2469,2470,2504,2517,2518,2527,2538,2540,2541,2542,2543,2544,2545,2546,2547,2711,2922,2923,2926,2927,2928,3019,3021,3028,3042,3043,3046,3048)
  AND (x.EMBEDDING_MODEL IS NULL OR x.EMBEDDING_MODEL IN ('text-embedding-3-large', 'gemini-embedding-2'));
