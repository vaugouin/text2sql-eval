-- FASTAPI-TEXT2SQL-450: ground truth for evaluation 190 ("Which Sci-Fi movies have a budget over
-- $100M?"). More than 100 films match, so the 100-row page depends on the sort, and both sorts
-- answer the question: by IMDB_RATING_WEIGHTED (the default) or by BUDGET (the filtered quantity).
-- The old assertion was the top 50 by rating; cut by budget, the page stops at 170 M and 23 of
-- those 50 fall out. This lists the films inside the first 100 rows under both sorts, counting
-- ties at their worst position (rank + ties - 1 <= 100). Read-only.
--
-- ROUTING: SELECT only: route 1.
--   ssh vps-agent run text2sql-eval/check-450-scifi-budget-both-orders.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

WITH f AS (
  SELECT DISTINCT m.ID_MOVIE, m.MOVIE_TITLE, m.BUDGET, m.IMDB_RATING_WEIGHTED
  FROM T_WC_T2S_MOVIE m JOIN T_WC_T2S_MOVIE_GENRE g ON g.ID_MOVIE = m.ID_MOVIE
  WHERE g.ID_GENRE = 878 AND m.BUDGET > 100000000
), r AS (
  SELECT f.*,
         RANK() OVER (ORDER BY BUDGET DESC) + COUNT(*) OVER (PARTITION BY BUDGET) - 1 AS WORST_BUDGET_POS,
         RANK() OVER (ORDER BY IMDB_RATING_WEIGHTED DESC) + COUNT(*) OVER (PARTITION BY IMDB_RATING_WEIGHTED) - 1 AS WORST_RATING_POS,
         COUNT(*) OVER () AS N_MATCHING
  FROM f
)
SELECT ID_MOVIE, MOVIE_TITLE, BUDGET, IMDB_RATING_WEIGHTED, WORST_BUDGET_POS, WORST_RATING_POS, N_MATCHING
FROM r WHERE WORST_BUDGET_POS <= 100 AND WORST_RATING_POS <= 100
ORDER BY IMDB_RATING_WEIGHTED DESC;
