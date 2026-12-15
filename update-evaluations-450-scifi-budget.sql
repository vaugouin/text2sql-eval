-- update-evaluations-450-scifi-budget.sql, route 1 (UPDATE of T_WC_T2S_EVALUATION only).
-- FASTAPI-TEXT2SQL-450: evaluation 190 ("Which Sci-Fi movies have a budget over $100M?").
-- 220 films match, so the 100-row page depends on the sort, and both sorts answer the question:
-- by IMDB_RATING_WEIGHTED (default) or by BUDGET (the filtered quantity; the French question took it
-- in 3 runs of 3 on violet, 1 of 3 on brown). The old assertion, the top 50 by rating, lost 23 of
-- its ids under the budget sort (Inception, Interstellar...), a false failure.
-- New list, from check-450-scifi-budget-both-orders-20261215.txt: the 37 films inside the first
-- 90 rows under both sorts, ties counted at their worst position. The 10-row margin keeps the
-- daily rating updates from pushing an id out of the page.
-- Expected: 1 row changed, 0 on a rerun.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

UPDATE T_WC_T2S_EVALUATION SET
  ASSERTIONS_QUERY_RESULT = 'ID_MOVIE IN (299534, 299536, 10681, 693134, 687163, 634649, 24428, 19995, 284053, 137113, 127585, 447365, 271110, 330459, 969681, 140607, 54138, 283995, 558, 76600, 533535, 1248832, 99861, 284054, 577922, 83533, 68721, 49521, 986056, 72190, 1930, 1061474, 188927, 1647483, 348350, 68726, 10138)',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 190 AND ASSERTIONS_QUERY_RESULT LIKE 'ID_MOVIE IN (27205, 157336,%';

SELECT ID_T2S_EVALUATION, QUESTION, ASSERTIONS_QUERY_RESULT, TIM_UPDATED
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION = 190;
