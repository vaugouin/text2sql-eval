-- FASTAPI-TEXT2SQL-450 (design): the evaluations whose anonymized question carries a placeholder
-- of a closed vocabulary or an award, as the API 1.1.21 saw them in its latest execution, to
-- simulate the "placeholder notes" design on real questions before any code is written: which
-- values reach the SQL model as a bare placeholder, what SQL it wrote, and whether it scored.
-- Also lists the anonymized cache rows of 1.1.21 that such questions share, the key collision
-- the design has to close (one SQL stored per anonymized text, whatever the value).
-- Read-only. The execution table stores the version zero-padded ('001.001.021'), the cache as served ('1.1.21').
--
-- ROUTING: SELECT only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-450-closed-vocab-placeholders.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. Latest 1.1.21 execution per evaluation and language whose anonymized question carries a
--    closed-vocabulary, award or nomination placeholder, or that is about documentaries.
SELECT x.ID_T2S_EVALUATION AS ID_EVAL, x.LANG,
       ROUND(x.ASSERTIONS_TOTAL_SCORE, 2) AS SCORE,
       JSON_UNQUOTE(JSON_EXTRACT(x.JSON_RESULT, '$.question_anonymized')) AS QUESTION_ANON,
       JSON_EXTRACT(x.JSON_RESULT, '$.entity_extraction') AS ENTITIES,
       LEFT(REPLACE(JSON_UNQUOTE(JSON_EXTRACT(x.JSON_RESULT, '$.sql_query_anonymized')), CHAR(10), ' '), 700) AS SQL_ANON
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

-- 2. Anonymized cache rows of 1.1.21 with such a placeholder: the SQL stored for the anonymized
--    text, and the values of the first asker (SQL_PROCESSED), which every later asker reuses.
SELECT c.ID_ROW, c.UI_LANGUAGE, c.QUESTION AS QUESTION_ANON,
       LEFT(REPLACE(c.SQL_PROCESSED, CHAR(10), ' '), 400) AS SQL_PROCESSED
FROM T_WC_T2S_CACHE c
WHERE c.API_VERSION = '1.1.21' AND c.IS_ANONYMIZED = 1 AND COALESCE(c.DELETED, 0) = 0
  AND c.QUESTION REGEXP 'Technical_format|Department_name|Production_label|Reception_label|Movie_genre|Serie_genre|Serie_type|Status_name|Award_name|Casting_status|Version_type|Influence_relation'
ORDER BY c.QUESTION, c.ID_ROW;
