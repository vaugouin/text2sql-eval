-- Evaluations of the bank (IS_EVAL = 1, live) that have no live execution on API 1.1.21, the version
-- in service, per language: the new questions to run before the features they describe are built
-- (their baseline, expected to fail). API_VERSION is stored zero-padded ('001.001.021'). Read-only, voie 1.
--   1. the list: id, category, creation date, which language is missing, English question;
--   2. the ids alone, comma-separated per language, ready for EVAL_IDS.

SET SESSION group_concat_max_len = 100000;

SELECT e.ID_T2S_EVALUATION AS ID, e.ID_T2S_EVALUATION_CATEGORY AS CAT, e.DAT_CREAT,
       COALESCE(SUM(x.LANG = 'en'), 0) AS EN_RUNS, COALESCE(SUM(x.LANG = 'fr'), 0) AS FR_RUNS, LEFT(e.QUESTION, 90) AS QUESTION
FROM T_WC_T2S_EVALUATION e
LEFT JOIN T_WC_T2S_EVALUATION_EXECUTION x
       ON x.ID_T2S_EVALUATION = e.ID_T2S_EVALUATION AND x.API_VERSION = '001.001.021' AND (x.DELETED IS NULL OR x.DELETED = 0)
WHERE e.IS_EVAL = 1 AND (e.DELETED IS NULL OR e.DELETED = 0)
GROUP BY e.ID_T2S_EVALUATION
HAVING EN_RUNS = 0 OR FR_RUNS = 0
ORDER BY e.ID_T2S_EVALUATION;

SELECT l.LANG, COUNT(*) AS EVALUATIONS, GROUP_CONCAT(e.ID_T2S_EVALUATION ORDER BY e.ID_T2S_EVALUATION) AS EVAL_IDS
FROM T_WC_T2S_EVALUATION e
JOIN (SELECT 'en' AS LANG UNION ALL SELECT 'fr') l
WHERE e.IS_EVAL = 1 AND (e.DELETED IS NULL OR e.DELETED = 0)
  AND NOT EXISTS (SELECT 1 FROM T_WC_T2S_EVALUATION_EXECUTION x
                  WHERE x.ID_T2S_EVALUATION = e.ID_T2S_EVALUATION AND x.LANG = l.LANG AND x.API_VERSION = '001.001.021'
                    AND (x.DELETED IS NULL OR x.DELETED = 0))
GROUP BY l.LANG;
