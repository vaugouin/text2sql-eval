-- update-evaluations-450-criterion-directors.sql, route 1 (UPDATE of T_WC_T2S_EVALUATION only).
-- FASTAPI-TEXT2SQL-450: evaluations 45 and 446 ("directors with the most movies in the Criterion
-- Collection"). The old expected lists were built on the whole Directing department, so they held
-- people who never directed a Criterion film: Suzanne Schiffman 3583 (script supervisor, 14 films
-- in the department, 0 as Director), Katinka Farago 5983 (8 / 0), Pauli Pentti 83199 (7 / 0), and
-- directors whose count came from assistant credits (Claire Denis 9888, 8 / 4; Tokuzo Tanaka
-- 1034489, 7 / 3). Since the placeholder notes, the API counts CREW_JOB = 'Director' and leaves
-- short films out, which is the right reading, and both evaluations failed on these ids.
-- New list, from check-450-criterion-director-ranking-20261215.txt: the 46 people credited as
-- Director on at least 7 Criterion films, short films kept or left out. Rank 46 at worst under both
-- readings (ties at 6 films end at rank 64), so every id is inside the 100-row page either way.
-- Expected: 2 rows changed, 0 on a rerun.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

UPDATE T_WC_T2S_EVALUATION SET
  ASSERTIONS_QUERY_RESULT = 'ID_PERSON IN (6648, 5026, 95501, 6817, 15389, 3776, 4415, 119294, 5970, 2725, 240, 11528, 2303, 68424, 12160, 2428, 80702, 1032, 46230, 4410, 5655, 793, 13848, 1650, 18598, 3831, 2891, 97202, 28615, 16767, 2636, 224, 12238, 5602, 37846, 26959, 40, 10828, 11147, 587603, 76978, 15189, 564, 10346, 82461, 12453)',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION IN (45, 446) AND ASSERTIONS_QUERY_RESULT LIKE 'ID_PERSON IN (%3583,%';

SELECT ID_T2S_EVALUATION, QUESTION, ASSERTIONS_QUERY_RESULT, TIM_UPDATED
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION IN (45, 446) ORDER BY ID_T2S_EVALUATION;
