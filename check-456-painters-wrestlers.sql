-- Last floors of the draft evaluations on the occupations of persons (FASTAPI-TEXT2SQL-456): the directors who
-- are painters (question 04), and the films with a professional wrestler in a leading role (question 06), where
-- any cast credit gives 6,437 films with The Godfather first, so "starring" needs a limit on the billing order.
--
-- ROUTING: SELECT only, route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-456-painters-wrestlers.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

DROP TEMPORARY TABLE IF EXISTS tmp_po;
CREATE TEMPORARY TABLE tmp_po (PRIMARY KEY (ID_WIKIDATA, ID_PERSON))
SELECT DISTINCT o.ID_WIKIDATA, po.ID_PERSON
FROM T_WC_T2S_OCCUPATION o JOIN T_WC_T2S_PERSON_OCCUPATION po ON po.ID_OCCUPATION = o.ID_OCCUPATION
WHERE o.ID_WIKIDATA IN ('Q1028181', 'Q13474373');

-- 1. Directors who are painters, by popularity.
SELECT ROW_NUMBER() OVER (ORDER BY p.POPULARITY DESC) AS RANK_, COUNT(*) OVER () AS TOTAL, p.ID_PERSON, p.PERSON_NAME
FROM T_WC_T2S_PERSON p JOIN tmp_po a ON a.ID_PERSON = p.ID_PERSON AND a.ID_WIKIDATA = 'Q1028181'
WHERE p.KNOWN_FOR_DEPARTMENT = 'Directing' ORDER BY RANK_ LIMIT 40;

-- 2. Where the billing order starts, on one film: The Godfather (238).
SELECT pm.DISPLAY_ORDER, p.PERSON_NAME, pm.CAST_CHARACTER
FROM T_WC_T2S_PERSON_MOVIE pm JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = pm.ID_PERSON
WHERE pm.ID_MOVIE = 238 AND pm.CREDIT_TYPE = 'cast' ORDER BY pm.DISPLAY_ORDER LIMIT 6;

-- 3. Films with a professional wrestler, by the best billing one of them has.
DROP TEMPORARY TABLE IF EXISTS tmp_wm;
CREATE TEMPORARY TABLE tmp_wm (PRIMARY KEY (ID_MOVIE))
SELECT pm.ID_MOVIE, MIN(pm.DISPLAY_ORDER) AS BEST_ORDER
FROM tmp_po a JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.ID_PERSON = a.ID_PERSON AND pm.CREDIT_TYPE = 'cast'
WHERE a.ID_WIKIDATA = 'Q13474373' GROUP BY pm.ID_MOVIE;
SELECT COUNT(*) AS ALL_FILMS, SUM(BEST_ORDER IS NULL) AS NO_ORDER, SUM(BEST_ORDER <= 1) AS UP_TO_1, SUM(BEST_ORDER <= 2) AS UP_TO_2,
  SUM(BEST_ORDER <= 3) AS UP_TO_3, SUM(BEST_ORDER <= 5) AS UP_TO_5, SUM(BEST_ORDER <= 10) AS UP_TO_10 FROM tmp_wm;

-- 4. The best rated of them with a wrestler billed up to 3, and who it is.
SELECT m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR, m.IMDB_RATING_WEIGHTED, w.BEST_ORDER,
  (SELECT GROUP_CONCAT(DISTINCT p.PERSON_NAME SEPARATOR ', ') FROM T_WC_T2S_PERSON_MOVIE pm
    JOIN tmp_po a ON a.ID_PERSON = pm.ID_PERSON AND a.ID_WIKIDATA = 'Q13474373' JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = pm.ID_PERSON
    WHERE pm.ID_MOVIE = m.ID_MOVIE AND pm.CREDIT_TYPE = 'cast' AND pm.DISPLAY_ORDER <= 3) AS WRESTLERS
FROM tmp_wm w JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = w.ID_MOVIE
WHERE w.BEST_ORDER <= 3 ORDER BY m.IMDB_RATING_WEIGHTED DESC LIMIT 40;
