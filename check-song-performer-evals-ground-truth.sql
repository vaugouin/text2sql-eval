-- check-song-performer-evals-ground-truth.sql, read only, route 1. 2026-12-12.
-- Ground truth for the evaluations of the song performers and usages that the API will learn
-- from process 77 of tmdb-movie-preprocess (TMDB-MOVIE-PREPROCESS-077): T_WC_T2S_SONG.PERFORMER_NAME,
-- T_WC_T2S_SONG_PERFORMER, USAGE_CODE and PAGE_PERFORMER on the link tables. Run before the
-- migration and the first run of the process: the performers are read from Wikidata P175 on the
-- songs of the first load, and from the performer the Wikipedia pages write, so the counts here
-- are floors of what the process will give.

-- 1. Are the candidate performers T2S persons or groups (how the entity extraction can name them)?
SELECT 'group' AS KIND, ID_GROUP AS ID, ID_WIKIDATA, GROUP_NAME AS NAME FROM T_WC_T2S_GROUP
WHERE GROUP_NAME IN ('Queen', 'The Beatles', 'Beatles', 'The Rolling Stones', 'ABBA', 'Pink Floyd') AND COALESCE(DELETED, 0) = 0
UNION ALL
SELECT 'person', ID_PERSON, ID_WIKIDATA, PERSON_NAME FROM T_WC_T2S_PERSON
WHERE PERSON_NAME IN ('David Bowie', 'Phil Collins', 'Elvis Presley', 'Frank Sinatra', 'Freddie Mercury', 'Édith Piaf', 'Serge Gainsbourg')
  AND COALESCE(DELETED, 0) = 0;

-- 2. Songs of the first load per performer (Wikidata P175), and the films that use them.
CREATE TEMPORARY TABLE tmp_perf (SONG_ID_WIKIDATA varchar(50) NOT NULL, PERFORMER varchar(500) NOT NULL, PRIMARY KEY (SONG_ID_WIKIDATA, PERFORMER))
  DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
INSERT IGNORE INTO tmp_perf
SELECT so.ID_WIKIDATA, COALESCE(p.LABEL_EN, i.LABEL_EN)
FROM T_WC_T2S_SONG so
JOIN T_WC_WIKIDATA_STATEMENT st ON st.ID_WIKIDATA = so.ID_WIKIDATA AND st.ID_PROPERTY = 'P175'
JOIN T_WC_WIKIDATA_ITEM_VALUE v ON v.ID_STATEMENT = st.ID_STATEMENT
LEFT JOIN T_WC_WIKIDATA_PERSON p ON p.ID_WIKIDATA = v.ID_ITEM
LEFT JOIN T_WC_WIKIDATA_ITEM i ON i.ID_WIKIDATA = v.ID_ITEM
WHERE COALESCE(p.LABEL_EN, i.LABEL_EN) IS NOT NULL;

SELECT tp.PERFORMER, COUNT(DISTINCT tp.SONG_ID_WIKIDATA) AS SONGS, COUNT(DISTINCT ms.ID_MOVIE) AS MOVIES
FROM tmp_perf tp
JOIN T_WC_T2S_SONG so ON so.ID_WIKIDATA = tp.SONG_ID_WIKIDATA
LEFT JOIN T_WC_T2S_MOVIE_SONG ms ON ms.ID_SONG = so.ID_SONG AND ms.ID_MOVIE IS NOT NULL
WHERE tp.PERFORMER IN ('Queen', 'The Beatles', 'David Bowie', 'Phil Collins', 'Elvis Presley', 'Frank Sinatra', 'ABBA', 'The Rolling Stones', 'Pink Floyd')
GROUP BY tp.PERFORMER ORDER BY MOVIES DESC;

-- 3. Same performers in the text of the pages (T_WC_T2S_WIKIPEDIA_SONG.PERFORMER), films only.
SELECT x.PERFORMER, COUNT(DISTINCT ws.ID_MOVIE) AS MOVIES, COUNT(*) AS ROWS_
FROM (SELECT 'Queen' AS PERFORMER UNION SELECT 'The Beatles' UNION SELECT 'David Bowie' UNION SELECT 'Phil Collins'
      UNION SELECT 'Elvis Presley' UNION SELECT 'ABBA' UNION SELECT 'The Rolling Stones') x
JOIN T_WC_T2S_WIKIPEDIA_SONG ws ON ws.PERFORMER = x.PERFORMER COLLATE utf8mb4_unicode_ci AND ws.ID_MOVIE IS NOT NULL
GROUP BY x.PERFORMER ORDER BY MOVIES DESC;

-- 4. The best-known films that use a Queen song, both sources, for an assertion on named films.
SELECT m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR, GROUP_CONCAT(DISTINCT x.SONG SEPARATOR ' | ') AS SONGS, MAX(m.IMDB_RATING_WEIGHTED) AS RATING
FROM (
  SELECT ms.ID_MOVIE, so.TITLE AS SONG FROM tmp_perf tp JOIN T_WC_T2S_SONG so ON so.ID_WIKIDATA = tp.SONG_ID_WIKIDATA
  JOIN T_WC_T2S_MOVIE_SONG ms ON ms.ID_SONG = so.ID_SONG WHERE tp.PERFORMER = 'Queen' AND ms.ID_MOVIE IS NOT NULL
  UNION ALL
  SELECT ws.ID_MOVIE, ws.SONG_TITLE FROM T_WC_T2S_WIKIPEDIA_SONG ws WHERE ws.PERFORMER = 'Queen' AND ws.ID_MOVIE IS NOT NULL
) x JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = x.ID_MOVIE
GROUP BY m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR ORDER BY RATING DESC LIMIT 25;

-- 5. Usage codes: how often each appears, and the films whose end credits play a named song.
SELECT USAGE_CODE, COUNT(*) AS ROWS_, COUNT(DISTINCT ID_MOVIE) AS MOVIES FROM T_WC_T2S_WIKIPEDIA_SONG GROUP BY USAGE_CODE ORDER BY ROWS_ DESC;
SELECT ws.SONG_TITLE, ws.PERFORMER, COUNT(DISTINCT ws.ID_MOVIE) AS MOVIES
FROM T_WC_T2S_WIKIPEDIA_SONG ws WHERE ws.USAGE_CODE = 'end_credits' AND ws.ID_MOVIE IS NOT NULL
GROUP BY ws.SONG_TITLE, ws.PERFORMER ORDER BY MOVIES DESC LIMIT 15;
SELECT ws.SONG_TITLE, ws.PERFORMER, COUNT(DISTINCT ws.ID_MOVIE) AS MOVIES
FROM T_WC_T2S_WIKIPEDIA_SONG ws WHERE ws.USAGE_CODE = 'theme' AND ws.ID_MOVIE IS NOT NULL
GROUP BY ws.SONG_TITLE, ws.PERFORMER ORDER BY MOVIES DESC LIMIT 15;

-- 6. The songs of two well-known films with their performer and usage (the "songs of a film" answer).
SELECT m.MOVIE_TITLE, ws.SONG_TITLE, ws.PERFORMER, ws.USAGE_CODE
FROM T_WC_T2S_WIKIPEDIA_SONG ws JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = ws.ID_MOVIE
WHERE m.MOVIE_TITLE IN ('Pulp Fiction', 'Wayne''s World') ORDER BY m.MOVIE_TITLE, ws.ID_ROW LIMIT 60;
