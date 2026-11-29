-- Eval 2948 "Which films were banned in the United Kingdom?" / "Quels films ont été interdits au
-- Royaume-Uni ?": the SQL now filters the country code of the ban, a row of
-- T_WC_T2S_MOVIE_RECEPTION_LABEL_COUNTRY (WIKIPEDIA-CRAWLER-031, FASTAPI-TEXT2SQL-425), instead of a
-- LIKE on the free-text DETAIL. The assertion asks for COUNTRY_CODE = 'GB' and rejects any LIKE.
-- 102 films carry a UK ban on 2026-11-29 (76 with the old DETAIL LIKE): COUNT(*) > 20 still holds.
-- Writes 1 row of T_WC_T2S_EVALUATION.
UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_SQL_QUERY = '(?is)(?=.*\bID_RECEPTION_LABEL\s*=\s*14\b)(?=.*\bCOUNTRY_CODE\s*=\s*''GB'')(?!.*\bLIKE\b)',
    TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 2948 AND QUESTION = 'Which films were banned in the United Kingdom?';

SELECT ID_T2S_EVALUATION, QUESTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION = 2948;
