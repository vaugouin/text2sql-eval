-- Four assertions of the riddles campaign lot (new-evaluations-riddles-campaign-20261210.sql,
-- evaluations 3015 to 3028) corrected after their first run, the baseline of 2026-12-10, 13:57,
-- on Green 1.1.21 with gpt-6.1-sol as stronger model (the campaign that wrote the lot ran on
-- gpt-6.2-sol). Read in the exports of
-- shared_data/text2sql-eval/evaluation_execution/001.001.021_{en,fr}_gpt-6-sol_gpt-6-sol_gpt-6-1-sol_re-gpt-6-luna/.
--
-- 3021  "actors who died from the illness that killed the singer of Queen", the control of
--       FASTAPI-TEXT2SQL-435. FALSE RED in English. The catalogue holds two causes for this
--       illness: 'death from AIDS-related complications' (175), where the two anchors are, and
--       'HIV/AIDS'. The API answered with the second one, 11 actors, none of them among the
--       first 100 of the other cause: a sound answer the anchors rejected. No anchor can sit in
--       both lists and the language has no OR, so the result keeps its floor only and the
--       discriminating part moves to ASSERTIONS_SQL_QUERY: the query joins the causes of death
--       and names one holding AIDS or SIDA, which a dropped criterion does not.
--       Replayed on the baseline: EN passes, FR fails (no row, FASTAPI-TEXT2SQL-439).
-- 3023  "that film where a guy relives the same day over and over" (FASTAPI-TEXT2SQL-436).
--       FALSE GREEN. Its counter-example 821153 (6/45) is the intruder of the campaign, where
--       the list of gpt-6.2-sol ended with "6:45 (2021)". The list of gpt-6.1-sol had no such
--       guess, so the row passed while "Premature (2014)" came back as three films in English:
--       253310 (Dan Beers, 2014) is the film meant, 242632 (a short of 2013) and 1694703 (2014)
--       are namesakes. Both join the counter-examples.
--       Replayed on the baseline: EN fails, FR passes (its list held neither guess).
-- 3026  "List the most recent movies" and 3027 "What are the latest movies released?"
--       (FASTAPI-TEXT2SQL-438). FALSE GREEN on 3027: the SQL added STATUS = 'Released' with no
--       bound on the date, and its 100 rows were all dated after the day of the run (2027-02-05
--       to 2028-05-10). The three counter-examples are announced films and did not see that
--       case. The first row, Children of the Sun (1176953, dated 2028-05-10), joins them on both
--       evaluations; it is row 58 of 3026 as well.
--       Replayed on the baseline: both fail in EN and FR.
--
-- RE-RUN GUARD: each UPDATE is conditioned on the assertion it replaces, so a second run changes
-- nothing (the closing counts read 0) and LONG_DESC is never extended twice.
--
-- ROUTING: UPDATEs on T_WC_T2S_EVALUATION only: voie 1 (pv7). Commit and push before running.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/update-evaluations-riddles-campaign-baseline.sql
-- Expected: 4 rows changed on first run (1 per statement), 0 on rerun.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 3021: either cause is right; the SQL must filter on one of them
UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_QUERY_RESULT = 'COUNT(*) > 5',
    ASSERTIONS_SQL_QUERY = '(?is)T_WC_T2S_PERSON_DEATH.*(AIDS|SIDA)',
    LONG_DESC = CONCAT(LONG_DESC, ' Assertion revised on 2026-12-10 after the baseline run: the catalogue holds two causes for this illness, ''death from AIDS-related complications'' (175, where Lenny Baker and Cookie Mueller are) and ''HIV/AIDS'', and the API answered with the second one, 11 actors, a sound answer the two anchors rejected. The result now asks for more than five rows only, and ASSERTIONS_SQL_QUERY asks that the query joins the causes of death and names one holding AIDS or SIDA, which a dropped criterion does not. In French the row fails for another reason: "sida" matches no cause of death, FASTAPI-TEXT2SQL-439.'),
    TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 3021
  AND QUESTION = 'actors who died from the illness that killed the singer of Queen'
  AND ASSERTIONS_QUERY_RESULT = 'COUNT(*) > 5 AND ID_PERSON IN (1194961, 10375)';
SELECT ROW_COUNT() AS rows_changed_3021;

-- 3023: the namesakes of "Premature (2014)" beside the one of "6:45 (2021)"
UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_QUERY_RESULT = 'ID_MOVIE IN (137) AND ID_MOVIE NOT IN (821153, 242632, 1694703)',
    LONG_DESC = CONCAT(LONG_DESC, ' Assertion revised on 2026-12-10 after the baseline run with gpt-6.1-sol as stronger model: its list had no "6:45 (2021)", so 821153 was absent and the row passed, while "Premature (2014)" came back as three films in English. 253310 (Dan Beers, 2014) is the film meant; 242632 (a short of 2013) and 1694703 (2014) are namesakes and join the counter-examples. The row fails only when the model lists one of those two guesses.'),
    TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 3023
  AND QUESTION = 'that film where a guy relives the same day over and over'
  AND ASSERTIONS_QUERY_RESULT = 'ID_MOVIE IN (137) AND ID_MOVIE NOT IN (821153)';
SELECT ROW_COUNT() AS rows_changed_3023;

-- 3026 and 3027: a film marked Released and dated in the future is not a recent film either
UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_QUERY_RESULT = 'COUNT(*) > 0 AND ID_MOVIE NOT IN (1711051, 393209, 216527, 1176953)',
    LONG_DESC = CONCAT(LONG_DESC, ' Assertion revised on 2026-12-10 after the baseline run: the second wording of this question (evaluation 3027) was answered with STATUS = ''Released'' and no bound on the date, and its 100 rows were all dated after the day of the run, the first one Children of the Sun (1176953, dated 2028-05-10). The three announced films did not see that case; 1176953 joins them, and it is row 58 of this question as well. Revise before 2028-05-10.'),
    TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 3026
  AND QUESTION = 'List the most recent movies'
  AND ASSERTIONS_QUERY_RESULT = 'COUNT(*) > 0 AND ID_MOVIE NOT IN (1711051, 393209, 216527)';
SELECT ROW_COUNT() AS rows_changed_3026;

UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_QUERY_RESULT = 'COUNT(*) > 0 AND ID_MOVIE NOT IN (1711051, 393209, 216527, 1176953)',
    LONG_DESC = CONCAT(LONG_DESC, ' Assertion revised on 2026-12-10 after the baseline run, the first run of this wording: the SQL added STATUS = ''Released'' with no bound on the date, and the 100 rows were all dated after the day of the run (2027-02-05 to 2028-05-10), the first one Children of the Sun (1176953). The row passed, the three announced films not seeing that case; 1176953 joins them. Revise before 2028-05-10.'),
    TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 3027
  AND QUESTION = 'What are the latest movies released?'
  AND ASSERTIONS_QUERY_RESULT = 'COUNT(*) > 0 AND ID_MOVIE NOT IN (1711051, 393209, 216527)';
SELECT ROW_COUNT() AS rows_changed_3027;

SELECT ID_T2S_EVALUATION, QUESTION, ASSERTIONS_QUERY_RESULT, ASSERTIONS_SQL_QUERY, TIM_UPDATED
FROM T_WC_T2S_EVALUATION
WHERE ID_T2S_EVALUATION IN (3021, 3023, 3026, 3027)
ORDER BY ID_T2S_EVALUATION;
