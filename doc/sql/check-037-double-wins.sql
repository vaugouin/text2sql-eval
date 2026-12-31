-- WIKIPEDIA-CRAWLER-037: person wins added from Wikipedia while the person already holds the same
-- award for another work, by the gap between the years. One win for several films (Janet Gaynor,
-- 1929) is stated on the page of each film and must not count several times. Read-only.
CREATE TEMPORARY TABLE TMP_WP AS
SELECT w.ID_ROW, w.ID_PERSON, w.ID_AWARD, w.AWARD_YEAR AS Y, w.ID_MOVIE_FOR AS MF, w.ID_SERIE_FOR AS SF,
       (SELECT MIN(IF(d.AWARD_YEAR IS NULL OR w.AWARD_YEAR IS NULL, -1, ABS(d.AWARD_YEAR - w.AWARD_YEAR))) FROM T_WC_T2S_PERSON_AWARD d
        WHERE d.ID_PERSON = w.ID_PERSON AND d.ID_AWARD = w.ID_AWARD AND d.SOURCE = 'wikidata') AS GAP
FROM T_WC_T2S_PERSON_AWARD w WHERE w.SOURCE = 'wikipedia';
SELECT CASE WHEN GAP IS NULL THEN 'not held on Wikidata' WHEN GAP = -1 THEN 'held, a year unknown' WHEN GAP <= 3 THEN CONCAT('held, gap ', GAP) ELSE 'held, gap above 3' END AS CASE_, IF(SF IS NULL, 'movie', 'serie') AS KIND, COUNT(*) AS N
FROM TMP_WP GROUP BY CASE_, KIND ORDER BY KIND, CASE_;
-- Among those Wikidata does not hold: the same person, award and year for several movies.
SELECT COUNT(*) AS GROUPS_, SUM(N) AS ROWS_, SUM(N - 1) AS SURPLUS FROM (SELECT COUNT(*) AS N FROM TMP_WP WHERE GAP IS NULL AND MF IS NOT NULL AND Y IS NOT NULL GROUP BY ID_PERSON, ID_AWARD, Y HAVING N > 1) x;
SELECT p.PERSON_NAME, a.AWARD_NAME, t.Y, t.GAP, m.MOVIE_TITLE FROM TMP_WP t JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = t.ID_PERSON JOIN T_WC_T2S_AWARD a ON a.ID_AWARD = t.ID_AWARD LEFT JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = t.MF
WHERE t.GAP BETWEEN 1 AND 2 AND t.MF IS NOT NULL ORDER BY p.POPULARITY DESC LIMIT 25;
