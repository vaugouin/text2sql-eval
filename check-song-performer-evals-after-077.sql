-- check-song-performer-evals-after-077.sql, read only, route 1. 2026-12-12.
-- After the first run of process 77: do the ids asserted by 3046-3050 hold in the tables the API reads?

-- 3046 Queen, 3047 David Bowie: the asserted films, through the song items (T_WC_T2S_SONG_PERFORMER).
SELECT sp.PERFORMER_NAME, ms.ID_MOVIE, COUNT(*) AS LINKS
FROM T_WC_T2S_SONG_PERFORMER sp JOIN T_WC_T2S_MOVIE_SONG ms ON ms.ID_SONG = sp.ID_SONG
WHERE (sp.PERFORMER_NAME = 'Queen' AND ms.ID_MOVIE IN (8872, 747))
   OR (sp.PERFORMER_NAME = 'David Bowie' AND ms.ID_MOVIE IN (13597, 9476, 16869))
GROUP BY sp.PERFORMER_NAME, ms.ID_MOVIE;

-- Films per performer, items and page text together (the floor of COUNT(*) in 3046 and 3047).
SELECT p.NAME, COUNT(DISTINCT x.ID_MOVIE) AS MOVIES FROM (SELECT 'Queen' AS NAME UNION SELECT 'David Bowie' UNION SELECT 'The Beatles') p
JOIN (SELECT sp.PERFORMER_NAME AS NAME, ms.ID_MOVIE FROM T_WC_T2S_SONG_PERFORMER sp JOIN T_WC_T2S_MOVIE_SONG ms ON ms.ID_SONG = sp.ID_SONG WHERE ms.ID_MOVIE IS NOT NULL
      UNION SELECT ws.PERFORMER, ws.ID_MOVIE FROM T_WC_T2S_WIKIPEDIA_SONG ws WHERE ws.ID_MOVIE IS NOT NULL) x ON x.NAME = p.NAME
GROUP BY p.NAME;

-- 3048: the three Beatles song items, their performer row and the films that use them.
SELECT s.ID_WIKIDATA, s.TITLE, s.SONG_KIND, s.DELETED, s.MOVIE_COUNT,
       (SELECT GROUP_CONCAT(sp.PERFORMER_NAME SEPARATOR ' & ') FROM T_WC_T2S_SONG_PERFORMER sp WHERE sp.ID_SONG = s.ID_SONG) AS PERFORMERS
FROM T_WC_T2S_SONG s WHERE s.ID_WIKIDATA IN ('Q931491', 'Q609104', 'Q1764806', 'Q5306477');

-- 3050: Wayne's World (8872), its song links with the song id, and its page rows with the matched id.
SELECT 'link' AS SIDE, s.ID_WIKIDATA, s.TITLE, ms.SOURCE, ms.USAGE_CODE, ms.PAGE_PERFORMER
FROM T_WC_T2S_MOVIE_SONG ms JOIN T_WC_T2S_SONG s ON s.ID_SONG = ms.ID_SONG WHERE ms.ID_MOVIE = 8872
UNION ALL
SELECT 'page', ws.SONG_ID_WIKIDATA, ws.SONG_TITLE, NULL, ws.USAGE_CODE, ws.PERFORMER FROM T_WC_T2S_WIKIPEDIA_SONG ws WHERE ws.ID_MOVIE = 8872;

-- 3049: Le Freak over the end credits, both sources.
SELECT 'link' AS SIDE, ms.ID_MOVIE FROM T_WC_T2S_MOVIE_SONG ms JOIN T_WC_T2S_SONG s ON s.ID_SONG = ms.ID_SONG
WHERE s.TITLE = 'Le Freak' AND ms.USAGE_CODE = 'end_credits'
UNION ALL
SELECT 'page', ws.ID_MOVIE FROM T_WC_T2S_WIKIPEDIA_SONG ws WHERE ws.SONG_TITLE = 'Le Freak' AND ws.USAGE_CODE = 'end_credits';
