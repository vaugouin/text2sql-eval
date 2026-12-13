-- Read-only checks before the evaluations of FASTAPI-TEXT2SQL-446 and -447, written 2026-12-13.
--
-- WHY
-- -446: "List the Bond films" resolved to "Boon Collection" (2 films) instead of "James Bond
-- Collection" (id 84). The new evaluation asserts three films of collection 84 and a guard on
-- the Boon collection (id 3457); this file checks that those ids are what the evaluation says.
-- -447: "Cleopatre" typed without its accents fell to the generic substitution (11 films of 73).
-- The new evaluation asserts films of the character "Cleopatra" whose credit is spelled
-- "Cleopatra"; this file picks them. It also counts what the ticket left open: how many
-- resolvable aliases carry an accent, and whether two characters bear names that differ by
-- accents alone (the collation of the base ignores accents, so a GROUP BY on the name joins
-- them; a BINARY comparison tells them apart).
--
-- ROUTING: SELECT only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-446-447-evaluation-ids.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. The collections: James Bond (84) and Boon (3457), their names and counts.
SELECT ID_T2S_COLLECTION, COLLECTION_NAME, COLLECTION_NAME_FR, MOVIE_COUNT, SERIE_COUNT, ROUND(POPULARITY, 1) AS POP
FROM T_WC_T2S_COLLECTION
WHERE ID_T2S_COLLECTION IN (84, 3457);

-- 2. The films of the two collections asserted: Dr. No 646, From Russia with Love 657,
-- Goldfinger 658 in 84; Boon in 3457.
SELECT mc.ID_T2S_COLLECTION, m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR
FROM T_WC_T2S_MOVIE_COLLECTION mc
JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = mc.ID_MOVIE
WHERE mc.ID_T2S_COLLECTION IN (84, 3457) AND COALESCE(mc.DELETED, 0) = 0
ORDER BY mc.ID_T2S_COLLECTION, m.RELEASE_YEAR
LIMIT 40;

-- 3. The character Cleopatra and Napoleon: id, English and French names, works.
SELECT ID_CHARACTER, CHARACTER_UID, CHARACTER_NAME, CHARACTER_NAME_FR, MOVIE_COUNT, SERIE_COUNT, IS_RESOLVABLE
FROM T_WC_T2S_CHARACTER
WHERE CHARACTER_NAME IN ('Cleopatra', 'Napoleon', 'Napoleon Bonaparte')
ORDER BY MOVIE_COUNT DESC;

-- 4. Films of the character Cleopatra whose credit is spelled "Cleopatra" (not "Cléopâtre"):
-- the ones the generic substitution of "Cleopatre" lost. Most popular first.
SELECT mc.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR, ROUND(m.POPULARITY, 1) AS POP, mc.CAST_CHARACTER, mc.LINK_SOURCE
FROM T_WC_T2S_MOVIE_CHARACTER mc
JOIN T_WC_T2S_CHARACTER c ON c.ID_CHARACTER = mc.ID_CHARACTER
JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = mc.ID_MOVIE
WHERE c.CHARACTER_NAME = 'Cleopatra'
  AND COALESCE(mc.DELETED, 0) = 0
  AND BINARY COALESCE(mc.CAST_CHARACTER, '') NOT LIKE BINARY '%Cléop%'
ORDER BY m.POPULARITY DESC
LIMIT 15;

-- 5. The aliases of Cleopatra, with their resolvability.
SELECT a.ALIAS_NAME, a.ALIAS_LANGUAGE, a.ALIAS_SOURCE, a.IS_RESOLVABLE, a.CHARACTER_WORK_COUNT
FROM T_WC_T2S_CHARACTER_ALIAS a
JOIN T_WC_T2S_CHARACTER c ON c.ID_CHARACTER = a.ID_CHARACTER
WHERE c.CHARACTER_NAME = 'Cleopatra'
ORDER BY a.IS_RESOLVABLE DESC, a.ALIAS_NAME
LIMIT 30;

-- 6. Resolvable aliases that carry a character outside ASCII (accents mostly).
SELECT COUNT(*) AS RESOLVABLE_ALIASES,
       SUM(ALIAS_NAME <> CONVERT(ALIAS_NAME USING ascii)) AS WITH_NON_ASCII
FROM T_WC_T2S_CHARACTER_ALIAS
WHERE IS_RESOLVABLE = 1 AND COALESCE(DELETED, 0) = 0;

-- 7. Names equal once accents and case are ignored, spelled differently, borne by two
-- different resolvable characters: the cases where the accent-folded exactness of -447 would
-- have to choose (by works, as for homonyms).
SELECT a1.ALIAS_NAME AS NAME_1, a1.ID_CHARACTER AS CHAR_1, a1.CHARACTER_WORK_COUNT AS WORKS_1,
       a2.ALIAS_NAME AS NAME_2, a2.ID_CHARACTER AS CHAR_2, a2.CHARACTER_WORK_COUNT AS WORKS_2
FROM T_WC_T2S_CHARACTER_ALIAS a1
JOIN T_WC_T2S_CHARACTER_ALIAS a2
  ON a2.ALIAS_NAME = a1.ALIAS_NAME
 AND BINARY a2.ALIAS_NAME <> BINARY a1.ALIAS_NAME
 AND a2.ID_CHARACTER > a1.ID_CHARACTER
WHERE a1.IS_RESOLVABLE = 1 AND a2.IS_RESOLVABLE = 1
  AND COALESCE(a1.DELETED, 0) = 0 AND COALESCE(a2.DELETED, 0) = 0
  AND LOWER(a1.ALIAS_NAME) COLLATE utf8mb4_bin <> LOWER(a2.ALIAS_NAME) COLLATE utf8mb4_bin
ORDER BY a1.CHARACTER_WORK_COUNT + a2.CHARACTER_WORK_COUNT DESC
LIMIT 40;

SELECT COUNT(*) AS ACCENT_ONLY_PAIRS
FROM T_WC_T2S_CHARACTER_ALIAS a1
JOIN T_WC_T2S_CHARACTER_ALIAS a2
  ON a2.ALIAS_NAME = a1.ALIAS_NAME
 AND a2.ID_CHARACTER > a1.ID_CHARACTER
WHERE a1.IS_RESOLVABLE = 1 AND a2.IS_RESOLVABLE = 1
  AND COALESCE(a1.DELETED, 0) = 0 AND COALESCE(a2.DELETED, 0) = 0
  AND LOWER(a1.ALIAS_NAME) COLLATE utf8mb4_bin <> LOWER(a2.ALIAS_NAME) COLLATE utf8mb4_bin;
