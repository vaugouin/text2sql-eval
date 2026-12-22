-- Assertion fixes from the 2026-12-11 run of evaluations 2971 to 3011 on API 1.1.21 (green).
--   2978, 3009: the result check asked for more than 100 rows, but every list answer is capped at
--               LIMIT 100, so the right SQL could never pass. "> 100" becomes ">= 100".
--   2974, 2998: the entity-extraction check accepted only the English title, while the French
--               question keeps the French title ("Retour vers le futur", "Les Gardiens de la
--               Galaxie"), which the resolver handles. The regex now accepts both.
-- The stored assertions are HTML-escaped by the back office ("&gt;", "&quot;"), hence REPLACE on
-- the stored text rather than a rewrite. Writes only T_WC_T2S_EVALUATION (route 1), 4 rows.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

SELECT ID_T2S_EVALUATION, ASSERTIONS_QUERY_RESULT, ASSERTIONS_ENTITY_EXTRACTION
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION IN (2974, 2978, 2998, 3009);

UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_QUERY_RESULT = REPLACE(ASSERTIONS_QUERY_RESULT, 'COUNT(*) &gt; 100', 'COUNT(*) &gt;= 100'),
    TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION IN (2978, 3009) AND ASSERTIONS_QUERY_RESULT LIKE '%COUNT(*) &gt; 100%';

UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_ENTITY_EXTRACTION = REPLACE(ASSERTIONS_ENTITY_EXTRACTION, '/^Back to the Future$/i', '/^(Back to the Future|Retour vers le futur)$/i'),
    TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 2974 AND ASSERTIONS_ENTITY_EXTRACTION LIKE '%/^Back to the Future$/i%';

UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_ENTITY_EXTRACTION = REPLACE(ASSERTIONS_ENTITY_EXTRACTION, '/Guardians of the Galaxy/i', '/(Guardians of the Galaxy|Gardiens de la Galaxie)/i'),
    TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 2998 AND ASSERTIONS_ENTITY_EXTRACTION LIKE '%/Guardians of the Galaxy/i%';

SELECT ID_T2S_EVALUATION, ASSERTIONS_QUERY_RESULT, ASSERTIONS_ENTITY_EXTRACTION
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION IN (2974, 2978, 2998, 3009);
