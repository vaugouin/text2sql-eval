-- update-evaluation-39-oscar-films.sql, route 1 (UPDATE of T_WC_T2S_EVALUATION only).
-- Question 39, "Movies who got an Academy award": the expected answer listed 50 films, and 41 of them
-- fall outside the 100 rows an answer returns (more than 1,000 films hold an Oscar), so no right SQL
-- could pass. Now: at least 50 rows, nine of the best rated winners, each present in every stored
-- answer of API 1.1.21 (three model arms), and neither The Shawshank Redemption (278) nor Fight Club
-- (550), which rank as high and won nothing. Agreed by Philippe, 2026-12-31. Facts in
-- doc/sql/check-037-ceremonies-and-39.sql.
-- Expected: 1 row changed, 0 on a rerun.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

UPDATE T_WC_T2S_EVALUATION SET ASSERTIONS_QUERY_RESULT = 'COUNT(*) >= 50 AND ID_MOVIE IN (238, 122, 424, 240, 13, 274, 98, 496243, 453) AND ID_MOVIE NOT IN (278, 550)',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 39 AND ASSERTIONS_QUERY_RESULT LIKE 'ID_MOVIE IN (1064213, 872585,%';
SELECT 39 AS E, ROW_COUNT() AS CHANGED;
SELECT ID_T2S_EVALUATION AS E, ASSERTIONS_QUERY_RESULT, TIM_UPDATED FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION = 39;
