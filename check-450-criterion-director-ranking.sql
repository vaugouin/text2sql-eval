-- FASTAPI-TEXT2SQL-450: ground truth for evaluations 45 and 446 ("directors with the most movies in
-- the Criterion Collection"). The old assertions were built on the whole Directing department, so
-- they expected script supervisors and assistant directors (Suzanne Schiffman, Katinka Farago,
-- Pauli Pentti) who never directed a Criterion film. This ranks the people credited with the
-- Director job, short films kept (ALL) and left out (NO_SHORT), with the rank of each count, so
-- the new assertion keeps only directors safely inside the first 100 rows under both readings.
-- Read-only.
--
-- ROUTING: SELECT only: route 1.
--   ssh vps-agent run text2sql-eval/check-450-criterion-director-ranking.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

WITH d AS (
  SELECT pm.ID_PERSON,
         COUNT(DISTINCT m.ID_MOVIE) AS N_ALL,
         COUNT(DISTINCT CASE WHEN COALESCE(m.IS_SHORT_FILM, 0) = 0 THEN m.ID_MOVIE END) AS N_NO_SHORT
  FROM T_WC_T2S_COLLECTION c
  JOIN T_WC_T2S_MOVIE_COLLECTION mc ON mc.ID_T2S_COLLECTION = c.ID_T2S_COLLECTION
  JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = mc.ID_MOVIE
  JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.ID_MOVIE = m.ID_MOVIE AND pm.CREDIT_TYPE = 'crew' AND pm.CREW_JOB = 'Director'
  WHERE c.COLLECTION_NAME = 'The Criterion Collection'
  GROUP BY pm.ID_PERSON
), r AS (
  SELECT d.*,
         RANK() OVER (ORDER BY N_ALL DESC) AS RK_ALL,
         COUNT(*) OVER (PARTITION BY N_ALL) AS TIE_ALL,
         RANK() OVER (ORDER BY N_NO_SHORT DESC) AS RK_NO_SHORT,
         COUNT(*) OVER (PARTITION BY N_NO_SHORT) AS TIE_NO_SHORT
  FROM d
)
SELECT r.ID_PERSON, p.PERSON_NAME, r.N_ALL, r.RK_ALL, r.TIE_ALL, r.N_NO_SHORT, r.RK_NO_SHORT, r.TIE_NO_SHORT
FROM r JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = r.ID_PERSON
WHERE r.RK_ALL <= 110 OR r.RK_NO_SHORT <= 110
ORDER BY r.N_NO_SHORT DESC, r.N_ALL DESC, p.PERSON_NAME;
