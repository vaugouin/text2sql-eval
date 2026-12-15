-- FASTAPI-TEXT2SQL-450: why four expected directors of evaluations 45 and 446 ("directors with the
-- most movies in the Criterion Collection") fall out of the top 100 in the replay of the
-- placeholder notes: their Criterion film count under each reading (whole Directing department
-- or Director job; short films kept or left out). Read-only.
--
-- ROUTING: SELECT only: route 1.
--   ssh vps-agent run text2sql-eval/check-450-criterion-directors.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

SELECT p.ID_PERSON, p.PERSON_NAME,
       COUNT(DISTINCT CASE WHEN pm.CREW_DEPARTMENT = 'Directing' THEN m.ID_MOVIE END) AS DEPT_ALL,
       COUNT(DISTINCT CASE WHEN pm.CREW_JOB = 'Director' THEN m.ID_MOVIE END) AS JOB_ALL,
       COUNT(DISTINCT CASE WHEN pm.CREW_DEPARTMENT = 'Directing' AND COALESCE(m.IS_SHORT_FILM, 0) = 0 THEN m.ID_MOVIE END) AS DEPT_NO_SHORT,
       COUNT(DISTINCT CASE WHEN pm.CREW_JOB = 'Director' AND COALESCE(m.IS_SHORT_FILM, 0) = 0 THEN m.ID_MOVIE END) AS JOB_NO_SHORT
FROM T_WC_T2S_COLLECTION c
JOIN T_WC_T2S_MOVIE_COLLECTION mc ON mc.ID_T2S_COLLECTION = c.ID_T2S_COLLECTION
JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = mc.ID_MOVIE
JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.ID_MOVIE = m.ID_MOVIE AND pm.CREDIT_TYPE = 'crew'
JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = pm.ID_PERSON
WHERE c.COLLECTION_NAME = 'The Criterion Collection' AND p.ID_PERSON IN (3583, 5983, 9888, 83199, 1034489)
GROUP BY p.ID_PERSON, p.PERSON_NAME;
