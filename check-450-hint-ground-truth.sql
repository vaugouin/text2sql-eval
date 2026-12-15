-- FASTAPI-TEXT2SQL-450 (design): the data behind the "placeholder notes" a hint would carry,
-- measured against the ground truth of the evaluations that use them, to tell a fix from a
-- regression before any code is written. Read-only.
--
-- ROUTING: SELECT only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-450-hint-ground-truth.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. The colour and black-and-white technical formats, and how many films carry each.
SELECT t.ID_TECHNICAL, t.DESCRIPTION, t.DESCRIPTION_FR, t.TECHNICAL_TYPE, COUNT(mt.ID_MOVIE) AS FILMS
FROM T_WC_T2S_TECHNICAL t LEFT JOIN T_WC_T2S_MOVIE_TECHNICAL mt ON mt.ID_TECHNICAL = t.ID_TECHNICAL
WHERE t.DESCRIPTION REGEXP 'colou?r|black|technicolor|silent' OR t.ID_TECHNICAL IN (4, 58)
GROUP BY t.ID_TECHNICAL, t.DESCRIPTION, t.DESCRIPTION_FR, t.TECHNICAL_TYPE;

-- 2. Humphrey Bogart's films (cast, no self credit): technical rows against the colour flags.
--    Ground truth of evaluations 14 and 121: 10178, 488, 5996, 34689, 63618.
SELECT m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR, m.IS_COLOR, m.IS_BLACK_AND_WHITE,
       GROUP_CONCAT(DISTINCT mt.ID_TECHNICAL ORDER BY mt.ID_TECHNICAL) AS TECHNICAL_IDS
FROM T_WC_T2S_PERSON p
JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.ID_PERSON = p.ID_PERSON AND pm.CREDIT_TYPE = 'cast'
  AND pm.CAST_CHARACTER NOT IN ('Self', 'Himself', 'Herself', '(archive footage)', 'Self (archive footage)', 'Self (archive footage) (uncredited)', 'Self (uncredited)')
JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = pm.ID_MOVIE
LEFT JOIN T_WC_T2S_MOVIE_TECHNICAL mt ON mt.ID_MOVIE = m.ID_MOVIE
WHERE p.PERSON_NAME = 'Humphrey Bogart' AND (m.IS_COLOR = 1 OR m.ID_MOVIE IN (10178, 488, 5996, 34689, 63618))
GROUP BY m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR, m.IS_COLOR, m.IS_BLACK_AND_WHITE
ORDER BY m.RELEASE_YEAR;

-- 3. "Films both in colour and black and white" (evaluations 513 and 2159): the flags against
--    the ground truth list, whose first ten ids are read here.
SELECT m.ID_MOVIE, m.MOVIE_TITLE, m.IS_COLOR, m.IS_BLACK_AND_WHITE
FROM T_WC_T2S_MOVIE m WHERE m.ID_MOVIE IN (424, 13, 73, 496243, 77, 35572, 40998, 194, 24, 20803);
SELECT SUM(m.IS_COLOR = 1 AND m.IS_BLACK_AND_WHITE = 1) AS BOTH_FLAGS,
       SUM(m.IS_COLOR = 0 AND m.IS_BLACK_AND_WHITE = 1) AS BW_ONLY,
       SUM(m.IS_COLOR = 1 AND COALESCE(m.IS_BLACK_AND_WHITE, 0) = 0) AS COLOUR_ONLY
FROM T_WC_T2S_MOVIE m;

-- 4. Share of Alfred Hitchcock's directed films in black and white (evaluation 2885), by definition.
SELECT COUNT(DISTINCT m.ID_MOVIE) AS FILMS,
       COUNT(DISTINCT CASE WHEN m.IS_BLACK_AND_WHITE = 1 AND m.IS_COLOR = 0 THEN m.ID_MOVIE END) AS BW_ONLY,
       COUNT(DISTINCT CASE WHEN m.IS_BLACK_AND_WHITE = 1 THEN m.ID_MOVIE END) AS BW_FLAG,
       COUNT(DISTINCT CASE WHEN EXISTS (SELECT 1 FROM T_WC_T2S_MOVIE_TECHNICAL mt WHERE mt.ID_MOVIE = m.ID_MOVIE AND mt.ID_TECHNICAL = 58) THEN m.ID_MOVIE END) AS BW_TECHNICAL
FROM T_WC_T2S_PERSON p
JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.ID_PERSON = p.ID_PERSON AND pm.CREDIT_TYPE = 'crew' AND pm.CREW_JOB = 'Director'
JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = pm.ID_MOVIE
WHERE p.PERSON_NAME = 'Alfred Hitchcock';

-- 5. The awards the evaluations name: type, family, and who holds them (films, persons, series).
SELECT a.ID_AWARD, a.AWARD_NAME, a.AWARD_TYPE, a.ID_AWARD_PARENT,
       (SELECT COUNT(*) FROM T_WC_T2S_AWARD c WHERE c.ID_AWARD_PARENT = a.ID_AWARD) AS CHILDREN,
       (SELECT COUNT(*) FROM T_WC_T2S_MOVIE_AWARD x WHERE x.ID_AWARD = a.ID_AWARD) AS MOVIE_ROWS,
       (SELECT COUNT(*) FROM T_WC_T2S_PERSON_AWARD x WHERE x.ID_AWARD = a.ID_AWARD) AS PERSON_ROWS,
       (SELECT COUNT(*) FROM T_WC_T2S_SERIE_AWARD x WHERE x.ID_AWARD = a.ID_AWARD) AS SERIE_ROWS
FROM T_WC_T2S_AWARD a
WHERE a.AWARD_NAME IN ('Palme d''Or', 'Academy Awards', 'Academy Award for Best Picture', 'Academy Award for Best Actress',
  'César Award for Best Film', 'Honorary César', 'BAFTA Awards', 'British Academy Film Awards', 'Golden Globe Awards',
  'Golden Globe Award', 'Emmy Award', 'Primetime Emmy Award', 'Prix Jean Vigo', 'Louis Delluc Prize',
  'star on Hollywood Walk of Fame', 'Golden Raspberry Award for Worst Picture', 'Golden Lion', 'Cannes Film Festival',
  '84th Academy Awards', '1st Academy Awards')
ORDER BY a.AWARD_NAME;
SELECT a.AWARD_TYPE, COUNT(*) AS AWARDS FROM T_WC_T2S_AWARD a GROUP BY a.AWARD_TYPE;
