-- FASTAPI-TEXT2SQL-457: the API answers "movies like X" from T_WC_T2S_MOVIE_LIKE since
-- 2026-12-24 (brown 8189, 14 of 14 evaluations pass with the cache off), so the two
-- plain like questions become samples. Expected: 2 rows updated.
UPDATE T_WC_T2S_EVALUATION SET IS_SAMPLE = 1, TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION IN (3141, 3142) AND IS_SAMPLE = 0
  AND QUESTION IN ('Movies like Inception', 'Movies similar to The Matrix');

SELECT ID_T2S_EVALUATION, QUESTION, IS_SAMPLE, IS_SHOWCASE, TIM_UPDATED
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION IN (3141, 3142);
