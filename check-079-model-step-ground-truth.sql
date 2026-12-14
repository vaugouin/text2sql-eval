-- TMDB-MOVIE-PREPROCESS-079, model step: ground truth of the evaluations written before it.
-- Lists, for Napoleon (44235), Jules Maigret and Q (30992), the works whose cast credit is
-- spelled exactly as one of their resolvable names but which the character table does not
-- link: the works the model step (b) will judge. The evaluations take from them one film
-- that is the character (must enter) and one that is not (must stay out). Also the films
-- of Irene Adler (22042) and of Professor Moriarty (30655), for the guard on the alias
-- "Irene Adler" that Moriarty carries through Jamie Moriarty of the series Elementary.
--
-- ROUTING: SELECT only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-079-model-step-ground-truth.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. The ids of the three characters.
SELECT ID_CHARACTER, CHARACTER_UID, CHARACTER_NAME, MOVIE_COUNT, SERIE_COUNT
FROM T_WC_T2S_CHARACTER
WHERE ID_CHARACTER IN (44235, 30992, 22042, 30655) OR CHARACTER_NAME = 'Jules Maigret';

-- 2. Unlinked films credited with a resolvable name of the character.
SELECT a.ID_CHARACTER, a.ALIAS_NAME, m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR, pc.CAST_CHARACTER,
       p.PERSON_NAME AS ACTOR, LEFT(m.OVERVIEW, 160) AS OVERVIEW
FROM T_WC_T2S_CHARACTER_ALIAS a
INNER JOIN T_WC_T2S_PERSON_MOVIE pc ON pc.CREDIT_TYPE = 'cast' AND pc.DELETED = 0 AND pc.CAST_CHARACTER_KEY = a.ALIAS_NAME_KEY
INNER JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = pc.ID_MOVIE
LEFT JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = pc.ID_PERSON
LEFT JOIN T_WC_T2S_MOVIE_CHARACTER l ON l.ID_MOVIE = pc.ID_MOVIE AND l.ID_CHARACTER = a.ID_CHARACTER AND COALESCE(l.DELETED, 0) = 0
WHERE a.IS_RESOLVABLE = 1 AND COALESCE(a.DELETED, 0) = 0 AND l.ID_MOVIE IS NULL
  AND (a.ID_CHARACTER IN (44235, 30992)
       OR a.ID_CHARACTER IN (SELECT ID_CHARACTER FROM T_WC_T2S_CHARACTER WHERE CHARACTER_NAME = 'Jules Maigret'))
ORDER BY a.ID_CHARACTER, COALESCE(m.IMDB_VOTES, 0) DESC
LIMIT 120;

-- 3. Films of Irene Adler and of Professor Moriarty, side by side.
SELECT l.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR,
       MAX(l.ID_CHARACTER = 22042) AS ADLER, MAX(l.ID_CHARACTER = 30655) AS MORIARTY
FROM T_WC_T2S_MOVIE_CHARACTER l INNER JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = l.ID_MOVIE
WHERE l.ID_CHARACTER IN (22042, 30655) AND COALESCE(l.DELETED, 0) = 0
GROUP BY l.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR
ORDER BY m.RELEASE_YEAR;
