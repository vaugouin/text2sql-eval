-- Result assertions for the three judge-campaign questions of explainer 6 that were already in the
-- bank without one (found by the run of new-evaluations-explainer6-judge-20261214.sql, whose guard
-- skipped them). Same assertions and rationale as in that file.
--
-- ROUTING: UPDATE on T_WC_T2S_EVALUATION only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/assertions-explainer6-existing-20261214.sql
-- Expected: 3 rows updated, 0 on a rerun (guard on an empty assertion).

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

UPDATE T_WC_T2S_EVALUATION SET ASSERTIONS_QUERY_RESULT = 'ID_PERSON IN (194)',
  LONG_DESC = COALESCE(NULLIF(LONG_DESC, ''), 'A death during the series of films: Richard Harris, the first Dumbledore, died in 2002.')
WHERE ID_T2S_EVALUATION = 3030 AND QUESTION = 'Who died while filming Harry Potter?'
  AND (ASSERTIONS_QUERY_RESULT IS NULL OR ASSERTIONS_QUERY_RESULT = '');

UPDATE T_WC_T2S_EVALUATION SET ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt; 0',
  LONG_DESC = COALESCE(NULLIF(LONG_DESC, ''), 'A pair ranking over all credits: hit the 60 s statement cap on pv7 (2026-12-14), must answer within it.')
WHERE ID_T2S_EVALUATION = 3032 AND QUESTION = 'Which actor and director have worked together the most?'
  AND (ASSERTIONS_QUERY_RESULT IS NULL OR ASSERTIONS_QUERY_RESULT = '');

UPDATE T_WC_T2S_EVALUATION SET ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt; 0',
  LONG_DESC = COALESCE(NULLIF(LONG_DESC, ''), 'A relational yes/no over every filmography: timed out on pv7 (2026-12-14); the answer is yes.')
WHERE ID_T2S_EVALUATION = 3033 AND QUESTION = 'Is there an actor who appeared in every movie by one director?'
  AND (ASSERTIONS_QUERY_RESULT IS NULL OR ASSERTIONS_QUERY_RESULT = '');

SELECT ID_T2S_EVALUATION, IS_EVAL, QUESTION, ASSERTIONS_QUERY_RESULT FROM T_WC_T2S_EVALUATION
WHERE ID_T2S_EVALUATION IN (3030, 3032, 3033);
