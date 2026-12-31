-- update-evaluations-037-awards.sql, route 1 (UPDATE of T_WC_T2S_EVALUATION only).
-- WIKIPEDIA-CRAWLER-037: four award questions whose expected answer was wrong or outdated, seen when
-- the award questions were asked again after the Wikipedia award rows. Agreed by Philippe,
-- 2026-12-31. Facts in doc/sql/check-037-four-expectations.sql.
--   75    films with the Cesar for Best Film: the list held films that never won it (The Fifth
--         Element 18, Danton 4202, The Ghost Writer 11439, Captain Conan 46334...). Now 29 winners.
--         6463, a 1991 American film Wikidata's award lands on by its title, is left out.
--   883   Palme d'Or: Front of the Class (63193), a 2008 television film, leaves the list. The 44
--         others all hold the award.
--   2311  films of the 1st Academy Awards: expected Pearl Harbor (676). Now eight films that hold a
--         win of that ceremony (Q109886): Wings, Sunrise, 7th Heaven, Underworld, Two Arabian
--         Knights, The Way of All Flesh, The Last Command, Street Angel.
--   2486  awards of Cord Jefferson: expected exactly one row, when Wikidata alone gave one. Now at
--         least five, his Oscar for Adapted Screenplay (985) among them; the exclusions stay.
-- Expected: 4 rows changed, 0 on a rerun.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

UPDATE T_WC_T2S_EVALUATION SET ASSERTIONS_QUERY_RESULT = 'ID_MOVIE IN (3480, 58925, 11121, 1716, 2282, 1786, 11709, 41804, 61560, 26933, 33491, 11042, 1549, 21575, 46332, 74643, 190880, 265228, 336807, 451945, 586863, 651881, 660000, 925102, 915935, 423, 406, 194, 86837)',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 75 AND ASSERTIONS_QUERY_RESULT LIKE 'ID_MOVIE IN (21575, 18,%';
SELECT 75 AS E, ROW_COUNT() AS CHANGED;

UPDATE T_WC_T2S_EVALUATION SET ASSERTIONS_QUERY_RESULT = REPLACE(ASSERTIONS_QUERY_RESULT, ' 63193,', ''),
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 883 AND ASSERTIONS_QUERY_RESULT LIKE '% 63193,%';
SELECT 883 AS E, ROW_COUNT() AS CHANGED;

UPDATE T_WC_T2S_EVALUATION SET ASSERTIONS_QUERY_RESULT = 'ID_MOVIE IN (28966, 631, 82474, 42565, 102384, 85499, 52679, 28391)',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 2311 AND ASSERTIONS_QUERY_RESULT LIKE 'ID_MOVIE IN (676)%';
SELECT 2311 AS E, ROW_COUNT() AS CHANGED;

UPDATE T_WC_T2S_EVALUATION SET ASSERTIONS_QUERY_RESULT = REPLACE(ASSERTIONS_QUERY_RESULT, 'COUNT(*) == 1', 'COUNT(*) >= 5 AND ID_AWARD IN (985)'),
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 2486 AND ASSERTIONS_QUERY_RESULT LIKE 'COUNT(*) == 1%';
SELECT 2486 AS E, ROW_COUNT() AS CHANGED;

SELECT ID_T2S_EVALUATION AS E, ASSERTIONS_QUERY_RESULT, TIM_UPDATED FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION IN (75, 883, 2311, 2486) ORDER BY E;
