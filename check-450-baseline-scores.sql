-- FASTAPI-TEXT2SQL-450: baseline of the replay. For every evaluation whose latest 1.1.21 run
-- carries a closed-vocabulary placeholder (the 401 runs of check-450-closed-vocab-placeholders),
-- the result and SQL assertion scores of that run, to compare with the replay of the placeholder
-- notes on violet, scored locally with the same assertions. Read-only.
--
-- ROUTING: SELECT only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-450-baseline-scores.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

SELECT x.ID_T2S_EVALUATION AS ID_EVAL, x.LANG,
       x.ASSERTIONS_RESULT_SCORE AS RESULT_SCORE, x.ASSERTIONS_SQL_QUERY_SCORE AS SQL_SCORE,
       x.ASSERTIONS_ENTITY_EXTRACTION_SCORE AS EE_SCORE, x.ASSERTIONS_TOTAL_SCORE AS TOTAL_SCORE
FROM T_WC_T2S_EVALUATION_EXECUTION x
JOIN T_WC_T2S_EVALUATION e ON e.ID_T2S_EVALUATION = x.ID_T2S_EVALUATION AND COALESCE(e.DELETED, 0) = 0
WHERE x.API_VERSION = '001.001.021' AND COALESCE(x.DELETED, 0) = 0
  AND x.ID_ROW = (SELECT MAX(x2.ID_ROW) FROM T_WC_T2S_EVALUATION_EXECUTION x2
                  WHERE x2.ID_T2S_EVALUATION = x.ID_T2S_EVALUATION AND x2.LANG = x.LANG
                    AND x2.API_VERSION = '001.001.021' AND COALESCE(x2.DELETED, 0) = 0)
  AND (JSON_UNQUOTE(JSON_EXTRACT(x.JSON_RESULT, '$.question_anonymized')) REGEXP
         'Technical_format|Department_name|Production_label|Reception_label|Movie_genre|Serie_genre|Serie_type|Status_name|Award_name|Nomination_name|Casting_status|Version_type|Influence_relation'
       OR e.QUESTION LIKE '%documentar%' OR e.QUESTION_FR LIKE '%documentaire%')
ORDER BY x.ID_T2S_EVALUATION, x.LANG;
