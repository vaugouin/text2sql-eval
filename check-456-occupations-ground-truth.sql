-- Ground truth for the draft evaluations on the occupations of persons (FASTAPI-TEXT2SQL-456).
-- Read-only. It gives the floors and the anchors that new-evaluations-456-occupations-20261223.sql leaves
-- to measure, and the full list of occupation names: the API must recognise a trade by its exact name, so
-- every name has to be tried on the logged questions before it is allowed to open the second pass.
-- Occupations are Wikidata P106 statements, tables T_WC_T2S_OCCUPATION and T_WC_T2S_PERSON_OCCUPATION
-- (tmdb-movie-preprocess, process 88).
--
-- ROUTING: SELECT only, route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-456-occupations-ground-truth.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

DROP TEMPORARY TABLE IF EXISTS tmp_po;
CREATE TEMPORARY TABLE tmp_po (PRIMARY KEY (ID_WIKIDATA, ID_PERSON))
SELECT DISTINCT o.ID_WIKIDATA, po.ID_PERSON
FROM T_WC_T2S_OCCUPATION o JOIN T_WC_T2S_PERSON_OCCUPATION po ON po.ID_OCCUPATION = o.ID_OCCUPATION
WHERE o.ID_WIKIDATA IN ('Q82955', 'Q33231', 'Q177220', 'Q5716684', 'Q13474373', 'Q1930187', 'Q6625963');

-- 1. Actors who are politicians, by popularity: Schwarzenegger (1100) and Eastwood (190) must be in the first 100.
SELECT ROW_NUMBER() OVER (ORDER BY p.POPULARITY DESC) AS RANK_, COUNT(*) OVER () AS TOTAL, p.ID_PERSON, p.PERSON_NAME
FROM T_WC_T2S_PERSON p JOIN tmp_po a ON a.ID_PERSON = p.ID_PERSON AND a.ID_WIKIDATA = 'Q82955'
WHERE p.KNOWN_FOR_DEPARTMENT = 'Acting' ORDER BY RANK_ LIMIT 30;

-- 2. Directors who are photographers, by popularity: Kubrick (240) and Varda (6817).
SELECT ROW_NUMBER() OVER (ORDER BY p.POPULARITY DESC) AS RANK_, COUNT(*) OVER () AS TOTAL, p.ID_PERSON, p.PERSON_NAME
FROM T_WC_T2S_PERSON p JOIN tmp_po a ON a.ID_PERSON = p.ID_PERSON AND a.ID_WIKIDATA = 'Q33231'
WHERE p.KNOWN_FOR_DEPARTMENT = 'Directing' ORDER BY RANK_ LIMIT 60;

-- 3. Actors who are singers and dancers, by popularity.
SELECT ROW_NUMBER() OVER (ORDER BY p.POPULARITY DESC) AS RANK_, COUNT(*) OVER () AS TOTAL, p.ID_PERSON, p.PERSON_NAME
FROM T_WC_T2S_PERSON p JOIN tmp_po a ON a.ID_PERSON = p.ID_PERSON AND a.ID_WIKIDATA = 'Q177220'
WHERE p.KNOWN_FOR_DEPARTMENT = 'Acting' AND p.ID_PERSON IN (SELECT ID_PERSON FROM tmp_po WHERE ID_WIKIDATA = 'Q5716684')
ORDER BY RANK_ LIMIT 30;

-- 4. French novelists (country of birth), by popularity.
SELECT ROW_NUMBER() OVER (ORDER BY p.POPULARITY DESC) AS RANK_, COUNT(*) OVER () AS TOTAL, p.ID_PERSON, p.PERSON_NAME, p.KNOWN_FOR_DEPARTMENT
FROM T_WC_T2S_PERSON p JOIN tmp_po a ON a.ID_PERSON = p.ID_PERSON AND a.ID_WIKIDATA = 'Q6625963'
WHERE p.COUNTRY_OF_BIRTH = 'fr' ORDER BY RANK_ LIMIT 30;

-- 5. Movies starring a professional wrestler, and movies directed by a journalist: the counts, then the best known.
SELECT COUNT(DISTINCT pm.ID_MOVIE) AS WRESTLER_MOVIES
FROM tmp_po a JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.ID_PERSON = a.ID_PERSON AND pm.CREDIT_TYPE = 'cast'
WHERE a.ID_WIKIDATA = 'Q13474373';
SELECT m.ID_MOVIE, m.MOVIE_TITLE, m.IMDB_RATING_WEIGHTED, m.POPULARITY
FROM T_WC_T2S_MOVIE m
WHERE m.ID_MOVIE IN (SELECT pm.ID_MOVIE FROM tmp_po a JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.ID_PERSON = a.ID_PERSON AND pm.CREDIT_TYPE = 'cast'
                     WHERE a.ID_WIKIDATA = 'Q13474373')
ORDER BY m.IMDB_RATING_WEIGHTED DESC LIMIT 20;
SELECT m.ID_MOVIE, m.MOVIE_TITLE, m.IMDB_RATING_WEIGHTED, m.POPULARITY, COUNT(*) OVER () AS TOTAL
FROM T_WC_T2S_MOVIE m
WHERE m.ID_MOVIE IN (SELECT pm.ID_MOVIE FROM tmp_po a JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.ID_PERSON = a.ID_PERSON AND pm.CREW_JOB = 'Director'
                     WHERE a.ID_WIKIDATA = 'Q1930187')
ORDER BY m.IMDB_RATING_WEIGHTED DESC LIMIT 20;

-- 6. The occupations Varda (6817) and Kubrick (240) share.
SELECT o.OCCUPATION_NAME FROM T_WC_T2S_OCCUPATION o
JOIN T_WC_T2S_PERSON_OCCUPATION a ON a.ID_OCCUPATION = o.ID_OCCUPATION AND a.ID_PERSON = 6817
JOIN T_WC_T2S_PERSON_OCCUPATION b ON b.ID_OCCUPATION = o.ID_OCCUPATION AND b.ID_PERSON = 240;

-- 7. Circus: the occupations that name it, who holds them, and those of the four persons evaluation 2288 expects.
SELECT o.ID_WIKIDATA, o.OCCUPATION_NAME, o.OCCUPATION_NAME_FR, o.PERSON_COUNT FROM T_WC_T2S_OCCUPATION o
WHERE o.DELETED = 0 AND (o.OCCUPATION_NAME REGEXP 'circus|acrobat|clown|trapez|juggl|tamer|contortion|tightrope|ringmaster|aerialist'
   OR o.OCCUPATION_NAME_FR REGEXP 'cirque|acrobate|clown|jongl|dompteu') ORDER BY o.PERSON_COUNT DESC;
SELECT p.ID_PERSON, p.PERSON_NAME, GROUP_CONCAT(o.OCCUPATION_NAME ORDER BY po.DISPLAY_ORDER SEPARATOR ', ') AS OCCUPATIONS
FROM T_WC_T2S_PERSON p LEFT JOIN T_WC_T2S_PERSON_OCCUPATION po ON po.ID_PERSON = p.ID_PERSON
LEFT JOIN T_WC_T2S_OCCUPATION o ON o.ID_OCCUPATION = po.ID_OCCUPATION
WHERE p.ID_PERSON IN (863, 13848, 18897, 3084) GROUP BY p.ID_PERSON, p.PERSON_NAME;

-- 8. Every occupation name in use, for the offline replay (occupation-second-pass-replay.py in the backlog).
SELECT o.ID_WIKIDATA, o.OCCUPATION_NAME, o.OCCUPATION_NAME_FR, o.PERSON_COUNT AS PERSONS_ALL
FROM T_WC_T2S_OCCUPATION o WHERE o.DELETED = 0 ORDER BY o.PERSON_COUNT DESC, o.ID_WIKIDATA;
