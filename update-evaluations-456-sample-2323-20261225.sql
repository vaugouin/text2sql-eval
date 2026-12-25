-- FASTAPI-TEXT2SQL-456: the API answers questions on persons' occupations since 2026-12-25 (violet 8188).
--
-- WHAT CHANGES, 6 rows of T_WC_T2S_EVALUATION
-- 1. IS_SAMPLE = 1 on five questions a visitor may try: 3126 occupations of Clint Eastwood, 3128 actors who were
--    politicians, 3129 directors who are painters, 3131 movies starring a professional wrestler, 3133 French novelists.
-- 2. 2323 "List all professions" / "Listez toutes les professions" must list occupations. It asked only for one row,
--    so it passed with a list of technical formats. Now: the query selects ID_OCCUPATION from T_WC_T2S_OCCUPATION, and
--    returns 50 rows at least (3,986 occupations are held by at least one person on 2026-12-25).
--    Tried on real answers of 2026-12-25: the new ones pass in both languages, the technical formats fail.
--
-- UNDO: IS_SAMPLE = 0 on the five ids; on 2323, ASSERTIONS_SQL_QUERY and LONG_DESC as printed by the first SELECT,
-- ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt; 0'.
-- ROUTING: UPDATEs on the evaluation table only, route 1. Expected: 5 rows then 1 row on the first run, 0 on a rerun.
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

SELECT ID_T2S_EVALUATION, QUESTION, IS_EVAL, IS_SAMPLE, DELETED, ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, LONG_DESC
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION IN (2323, 3126, 3128, 3129, 3131, 3133);

UPDATE T_WC_T2S_EVALUATION SET IS_SAMPLE = 1, TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION IN (3126, 3128, 3129, 3131, 3133) AND COALESCE(IS_SAMPLE, 0) = 0
  AND QUESTION IN ('What are the occupations of Clint Eastwood?', 'Actors who were also politicians',
                   'Directors who are also painters', 'Movies starring a professional wrestler', 'List French novelists');
SELECT ROW_COUNT() AS SAMPLES_SET;

UPDATE T_WC_T2S_EVALUATION SET
  ASSERTIONS_SQL_QUERY = REPLACE('(?is)~bSELECT~b(?:(?!~bFROM~b).)*~bID_OCCUPATION~b.*~bFROM~s+T_WC_T2S_OCCUPATION~b', '~', CHAR(92)),
  ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt;= 50',
  LONG_DESC = 'The rows must be occupations. Before the occupation tables were readable, this question passed with a list of technical formats, or of persons sorted by department.',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 2323 AND QUESTION = 'List all professions'
  AND COALESCE(ASSERTIONS_SQL_QUERY, '') = ''
  AND ASSERTIONS_QUERY_RESULT IN ('COUNT(*) &gt; 0', 'COUNT(*) > 0');
SELECT ROW_COUNT() AS ROWS_2323;

SELECT ID_T2S_EVALUATION, QUESTION, QUESTION_FR, IS_EVAL, IS_SAMPLE, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, LONG_DESC
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION IN (2323, 3126, 3128, 3129, 3131, 3133);

-- Live 1.1.21 executions of 2323: scored with the old assertion, and phase 11 skips the configurations that have one
SELECT LANG, TEXT2SQL_MODEL, COMPLEX_MODEL, CACHE_PASS, TIM_EXECUTION, ASSERTIONS_TOTAL_SCORE
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE ID_T2S_EVALUATION = 2323 AND DELETED = 0 AND API_VERSION = '001.001.021' ORDER BY TIM_EXECUTION;
