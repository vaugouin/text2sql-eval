-- Read back what the API actually returned in August (API 1.1.18) for two evaluations of the
-- 2026-08-21 entity-type batch, for the Cinephile Bench explainer:
--   #2452 "List miniseries" / "Liste des mini-series": 100 rows in English, zero in French.
--   #2465 "Actresses born in 1934": Jiro Sakagami (1179099) in the list.
-- Today (API 1.1.20) both answer correctly; nothing in the repo records why French was empty
-- or what the full 1934 list was. SELECT only: voie 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-2452-2465-api-1-1-18.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. Every stored execution of the two evaluations, all versions: score, SQL, entities, error.
SELECT ID_ROW, ID_T2S_EVALUATION, LANG, API_VERSION, TEXT2SQL_MODEL, DELETED, TIM_EXECUTION,
       ASSERTIONS_TOTAL_SCORE,
       JSON_LENGTH(JSON_RESULT, '$.result') AS NB_ROWS,
       JSON_UNQUOTE(JSON_EXTRACT(JSON_RESULT, '$.error')) AS API_ERROR,
       JSON_EXTRACT(JSON_RESULT, '$.entity_extraction') AS ENTITIES,
       JSON_UNQUOTE(JSON_EXTRACT(JSON_RESULT, '$.question_anonymized')) AS QUESTION_ANON,
       JSON_UNQUOTE(JSON_EXTRACT(JSON_RESULT, '$.sql_query')) AS SQL_QUERY,
       JSON_UNQUOTE(JSON_EXTRACT(JSON_RESULT, '$.answer')) AS ANSWER
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE ID_T2S_EVALUATION IN (2452, 2465)
ORDER BY ID_T2S_EVALUATION, API_VERSION, LANG, ID_ROW;

-- 2. #2465 on 1.1.18: the first fifteen rows of the list, to see who stood next to Sakagami.
SELECT e.ID_ROW, e.LANG, j.IDX, j.ID_PERSON, j.PERSON_NAME, j.GENDER, j.BIRTHDAY
FROM T_WC_T2S_EVALUATION_EXECUTION e,
     JSON_TABLE(e.JSON_RESULT, '$.result[*]' COLUMNS (
       IDX FOR ORDINALITY,
       ID_PERSON INT PATH '$.data.ID_PERSON',
       PERSON_NAME VARCHAR(200) PATH '$.data.PERSON_NAME',
       GENDER INT PATH '$.data.GENDER',
       BIRTHDAY VARCHAR(20) PATH '$.data.BIRTHDAY')) j
WHERE e.ID_T2S_EVALUATION = 2465 AND e.API_VERSION = '001.001.018' AND j.IDX <= 15
ORDER BY e.LANG, e.ID_ROW, j.IDX;
