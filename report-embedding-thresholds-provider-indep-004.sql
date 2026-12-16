-- PROVIDER-INDEP-004, 2026-12-16. Scores of the 62 evaluations of
-- embedding-thresholds-provider-indep-004-ids.txt on API 1.1.21, production models (entity
-- extraction and text-to-SQL gpt-6-sol, entity identification gpt-6.2-sol, result entity
-- gpt-6-luna), in two arms that differ only by the embeddings model of the ChromaDB searches:
-- openai (text-embedding-3-large, EMBEDDING_MODEL NULL or that name) and gemini
-- (gemini-embedding-2, the <name>_gemini768 copies).
--
-- WHY. fastapi-text2sql gives each embeddings model its own min_fuzz_ratio where they disagree
-- (topics, locations) and raises the shared cut of nominations, collections and movements, after
-- checks/bench-entity-resolution.py measured both models on the same corpus. A threshold decides
-- whether a neighbour is accepted, so it changes answers: these evaluations are run before the
-- change (the baseline) and after it, and this file is read after each run, its result kept as
-- report-embedding-thresholds-provider-indep-004-<date>.txt.
--
-- Read-only (route 1): ssh vps-agent run text2sql-eval/report-embedding-thresholds-provider-indep-004.sql

-- ===========================================================================
-- 1. Per arm and language: executions, passes, mean total score.
-- ===========================================================================
SELECT CASE WHEN x.EMBEDDING_MODEL = 'gemini-embedding-2' THEN 'gemini' ELSE 'openai' END AS ARM, x.LANG, COUNT(*) AS N,
       SUM(x.ASSERTIONS_TOTAL_SCORE = 1) AS PASS,
       ROUND(AVG(x.ASSERTIONS_TOTAL_SCORE), 3) AS MEAN_TOTAL,
       MIN(x.TIM_EXECUTION) AS FIRST_RUN, MAX(x.TIM_EXECUTION) AS LAST_RUN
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
GROUP BY ARM, x.LANG
ORDER BY ARM, x.LANG;

-- ===========================================================================
-- 2. Per evaluation: the score of each arm and language side by side.
-- ===========================================================================
SELECT x.ID_T2S_EVALUATION AS ID,
       MAX(CASE WHEN CASE WHEN x.EMBEDDING_MODEL = 'gemini-embedding-2' THEN 'gemini' ELSE 'openai' END = 'openai' AND x.LANG = 'en' THEN x.ASSERTIONS_TOTAL_SCORE END) AS OAI_EN,
       MAX(CASE WHEN CASE WHEN x.EMBEDDING_MODEL = 'gemini-embedding-2' THEN 'gemini' ELSE 'openai' END = 'openai' AND x.LANG = 'fr' THEN x.ASSERTIONS_TOTAL_SCORE END) AS OAI_FR,
       MAX(CASE WHEN CASE WHEN x.EMBEDDING_MODEL = 'gemini-embedding-2' THEN 'gemini' ELSE 'openai' END = 'gemini' AND x.LANG = 'en' THEN x.ASSERTIONS_TOTAL_SCORE END) AS GEM_EN,
       MAX(CASE WHEN CASE WHEN x.EMBEDDING_MODEL = 'gemini-embedding-2' THEN 'gemini' ELSE 'openai' END = 'gemini' AND x.LANG = 'fr' THEN x.ASSERTIONS_TOTAL_SCORE END) AS GEM_FR,
       LEFT(MAX(e.QUESTION), 70) AS QUESTION
FROM T_WC_T2S_EVALUATION_EXECUTION x
JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION = x.ID_T2S_EVALUATION
WHERE x.DELETED = 0
  AND x.API_VERSION = '001.001.021'
  AND x.ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND x.TEXT2SQL_MODEL = 'gpt-6-sol'
  AND x.COMPLEX_MODEL = 'gpt-6.2-sol'
  AND x.RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND x.VISION_MODEL IS NULL
  AND (x.CACHE_PASS IS NULL OR x.CACHE_PASS = 0)
  AND x.ID_T2S_EVALUATION IN (30,31,34,43,68,71,119,291,292,424,495,501,502,677,723,2147,2149,2150,2226,2231,2232,2233,2234,2236,2237,2248,2295,2298,2299,2300,2448,2456,2467,2468,2469,2470,2504,2517,2518,2527,2538,2540,2541,2542,2543,2544,2545,2546,2547,2711,2922,2923,2926,2927,2928,3019,3021,3028,3042,3043,3046,3048)
GROUP BY x.ID_T2S_EVALUATION
ORDER BY x.ID_T2S_EVALUATION;

-- ===========================================================================
-- 3. The failures, with the weakest accepted match of the request.
-- ===========================================================================
SELECT x.ID_T2S_EVALUATION AS ID, CASE WHEN x.EMBEDDING_MODEL = 'gemini-embedding-2' THEN 'gemini' ELSE 'openai' END AS ARM, x.LANG, x.ASSERTIONS_TOTAL_SCORE AS TOTAL,
       x.ENTITY_MATCH_WORST_FUZZ_RATIO AS WORST_RATIO, x.ENTITY_RAW_FALLBACK_COUNT AS RAW_FALLBACKS,
       x.FIRST_PASS_FAILURE_CODE, x.TIM_EXECUTION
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
  AND (x.ASSERTIONS_TOTAL_SCORE IS NULL OR x.ASSERTIONS_TOTAL_SCORE < 1)
ORDER BY x.ID_T2S_EVALUATION, ARM, x.LANG;
