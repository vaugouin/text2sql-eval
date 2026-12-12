-- update-evaluations-song-performers-ids-20261212.sql, route 1 (UPDATE of T_WC_T2S_EVALUATION only).
-- Rule of Philippe, 2026-12-12: a query-result assertion tests ids (TMDb movie id, Wikidata Q-id),
-- never a text value or a bare count. Ids from check-song-performer-evals-ids-20261212.txt.
--   3047: the count question becomes a list question, so its films can be named:
--         Labyrinth 13597, A Knight's Tale 9476, Inglourious Basterds 16869 (pages naming a Bowie song).
--   3048: Beatles song items that a page names with The Beatles as performer, one item per title:
--         She Loves You Q931491, I Want to Hold Your Hand Q609104, From Me to You Q1764806.
--   3049: the three films whose page plays Le Freak over the end credits (French pages):
--         Penny Pincher! 382511, Would I Lie to You? 2 31359, French Tech 665387.
--   3050: Dream Weaver Q5306477 (Gary Wright), the one song of Wayne's World with a single item.
-- The song ids are read in a column SONG_ID_WIKIDATA, which the API prompt returns for rows of
-- songs (fastapi-text2sql PR #53). These are floors measured before process 77 ran: check them
-- against the first run (test-077-songs.sql) before the campaign.
-- Expected: 4 rows changed, 0 on a rerun.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

UPDATE T_WC_T2S_EVALUATION SET
  QUESTION = 'Which films use a David Bowie song?', QUESTION_FR = 'Quels films utilisent une chanson de David Bowie ?',
  ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt;= 60 AND ID_MOVIE IN (13597, 9476, 16869)',
  ASSERTIONS_RESULT_SHAPE = NULL, TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 3047 AND QUESTION = 'How many films use a David Bowie song?';

UPDATE T_WC_T2S_EVALUATION SET
  ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt;= 10 AND SONG_ID_WIKIDATA IN (''Q931491'', ''Q609104'', ''Q1764806'')',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 3048 AND ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt;= 10';

UPDATE T_WC_T2S_EVALUATION SET
  ASSERTIONS_QUERY_RESULT = 'ID_MOVIE IN (382511, 31359, 665387)',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 3049 AND ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt;= 2';

UPDATE T_WC_T2S_EVALUATION SET
  ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt;= 5 AND SONG_ID_WIKIDATA IN (''Q5306477'')',
  TIM_UPDATED = NOW(), ID_USER_UPDATED = 1
WHERE ID_T2S_EVALUATION = 3050 AND ASSERTIONS_QUERY_RESULT = 'COUNT(*) &gt;= 5';

SELECT ID_T2S_EVALUATION, QUESTION, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION BETWEEN 3046 AND 3051 ORDER BY ID_T2S_EVALUATION;
