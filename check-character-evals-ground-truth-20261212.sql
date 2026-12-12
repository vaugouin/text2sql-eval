-- Ground truth for the character evaluations (TMDB-MOVIE-PREPROCESS-079), read only.
--
-- WHY
-- The API compares a character name to the TMDb credit string (CAST_CHARACTER = 'Joker'). It
-- misses a credit spelled otherwise ("Jack Napier / The Joker", "Major Boothroyd") and returns
-- a homonym (a gang member nicknamed Joker in Police Story 2). The character entity to build
-- takes its identity from Wikidata: the P453 "character role" qualifier of a cast statement
-- (P161 cast member, P725 voice actor), P674 "characters" on the work, P1441 "present in work"
-- on the character. This file lists, for the characters the new evaluations will name, the
-- T2S movies, series and persons Wikidata ties to them, with the TMDb spelling of each credit,
-- and the films a bare-name comparison returns today although Wikidata does not tie them.
-- An evaluation asserts ids, never a text value: the ids come from here.
--
-- OUTPUT
--   GT1  the Wikidata items behind each tag (one character can have several items: versions)
--   GT2  movies per tag, 45 most popular, with the credit strings and BARE_HIT (1 when the film
--        has a cast credit whose normalised string equals the bare name, the path of today)
--   GT3  series per tag, 15 most popular
--   GT4  persons per tag, 40 most popular, with their spellings and BARE_CREDITS
--   GT5  counter-examples: films with a bare-name credit that Wikidata does not tie to the tag
--   GT6  the James Bond Collection film by film: Q, Moneypenny, and the strings of both
--
-- ROUTING: SELECT and temporary tables only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-character-evals-ground-truth-20261212.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------------
-- Working tables: T2S works and persons by Q-id, then roles and ties.
-- ---------------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS TMP_GT_WORK;
CREATE TEMPORARY TABLE TMP_GT_WORK (
  ID_WIKIDATA  VARCHAR(50) NOT NULL,
  KIND         VARCHAR(10) NOT NULL,
  ID_WORK      INT NOT NULL,
  PRIMARY KEY (ID_WIKIDATA, KIND),
  KEY IDX_WORK (KIND, ID_WORK)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO TMP_GT_WORK (ID_WIKIDATA, KIND, ID_WORK)
SELECT m.ID_WIKIDATA, 'movie', m.ID_MOVIE
FROM T_WC_T2S_MOVIE m
WHERE m.ID_WIKIDATA IS NOT NULL AND m.ID_WIKIDATA <> '';

INSERT IGNORE INTO TMP_GT_WORK (ID_WIKIDATA, KIND, ID_WORK)
SELECT s.ID_WIKIDATA, 'serie', s.ID_SERIE
FROM T_WC_T2S_SERIE s
WHERE s.ID_WIKIDATA IS NOT NULL AND s.ID_WIKIDATA <> '';

DROP TEMPORARY TABLE IF EXISTS TMP_GT_PERSON;
CREATE TEMPORARY TABLE TMP_GT_PERSON (
  ID_WIKIDATA  VARCHAR(50) NOT NULL,
  ID_PERSON    INT NOT NULL,
  PRIMARY KEY (ID_WIKIDATA),
  KEY IDX_PERSON (ID_PERSON)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO TMP_GT_PERSON (ID_WIKIDATA, ID_PERSON)
SELECT p.ID_WIKIDATA, p.ID_PERSON
FROM T_WC_T2S_PERSON p
WHERE p.ID_WIKIDATA IS NOT NULL AND p.ID_WIKIDATA <> '';

-- One row per (work, actor, character) said by Wikidata on a T2S work.
DROP TEMPORARY TABLE IF EXISTS TMP_GT_ROLE;
CREATE TEMPORARY TABLE TMP_GT_ROLE (
  KIND      VARCHAR(10) NOT NULL,
  ID_WORK   INT NOT NULL,
  ID_ACTOR  VARCHAR(50) NOT NULL,
  ID_CHAR   VARCHAR(50) NOT NULL,
  VIA       VARCHAR(5)  NOT NULL,
  PRIMARY KEY (KIND, ID_WORK, ID_ACTOR, ID_CHAR, VIA),
  KEY IDX_CHAR (ID_CHAR)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO TMP_GT_ROLE (KIND, ID_WORK, ID_ACTOR, ID_CHAR, VIA)
SELECT w.KIND, w.ID_WORK, iv.ID_ITEM, qiv.ID_ITEM, st.ID_PROPERTY
FROM T_WC_WIKIDATA_STATEMENT_QUALIFIER sq
INNER JOIN T_WC_WIKIDATA_QUALIFIER_ITEM_VALUE qiv ON qiv.ID_STATEMENT_QUALIFIER = sq.ID_STATEMENT_QUALIFIER
INNER JOIN T_WC_WIKIDATA_STATEMENT st ON st.ID_STATEMENT = sq.ID_STATEMENT
INNER JOIN T_WC_WIKIDATA_ITEM_VALUE iv ON iv.ID_STATEMENT = st.ID_STATEMENT
INNER JOIN TMP_GT_WORK w ON w.ID_WIKIDATA = st.ID_WIKIDATA
WHERE sq.ID_QUALIFIER_PROPERTY = 'P453'
  AND COALESCE(sq.DELETED, 0) = 0
  AND st.ID_PROPERTY IN ('P161', 'P725')
  AND (st.`RANK` IS NULL OR st.`RANK` <> 'deprecated')
  AND COALESCE(st.DELETED, 0) = 0;

-- Every tie between a character and a T2S work (P453v is the role of a voice actor).
DROP TEMPORARY TABLE IF EXISTS TMP_GT_LINK;
CREATE TEMPORARY TABLE TMP_GT_LINK (
  KIND     VARCHAR(10) NOT NULL,
  ID_WORK  INT NOT NULL,
  ID_CHAR  VARCHAR(50) NOT NULL,
  VIA      VARCHAR(5) NOT NULL,
  PRIMARY KEY (KIND, ID_WORK, ID_CHAR, VIA),
  KEY IDX_CHAR (ID_CHAR)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO TMP_GT_LINK (KIND, ID_WORK, ID_CHAR, VIA)
SELECT r.KIND, r.ID_WORK, r.ID_CHAR, CASE WHEN r.VIA = 'P725' THEN 'P453v' ELSE 'P453' END
FROM TMP_GT_ROLE r;

INSERT IGNORE INTO TMP_GT_LINK (KIND, ID_WORK, ID_CHAR, VIA)
SELECT w.KIND, w.ID_WORK, iv.ID_ITEM, 'P674'
FROM T_WC_WIKIDATA_STATEMENT st
INNER JOIN T_WC_WIKIDATA_ITEM_VALUE iv ON iv.ID_STATEMENT = st.ID_STATEMENT
INNER JOIN TMP_GT_WORK w ON w.ID_WIKIDATA = st.ID_WIKIDATA
WHERE st.ID_PROPERTY = 'P674'
  AND (st.`RANK` IS NULL OR st.`RANK` <> 'deprecated')
  AND COALESCE(st.DELETED, 0) = 0;

-- The join order is forced: starting from the works would walk every statement that points at a film.
INSERT IGNORE INTO TMP_GT_LINK (KIND, ID_WORK, ID_CHAR, VIA)
SELECT STRAIGHT_JOIN w.KIND, w.ID_WORK, st.ID_WIKIDATA, 'P1441'
FROM T_WC_WIKIDATA_STATEMENT st
INNER JOIN T_WC_WIKIDATA_ITEM_VALUE iv ON iv.ID_STATEMENT = st.ID_STATEMENT
INNER JOIN TMP_GT_WORK w ON w.ID_WIKIDATA = iv.ID_ITEM
INNER JOIN T_WC_WIKIDATA_CHARACTER wc ON wc.ID_WIKIDATA = st.ID_WIKIDATA
WHERE st.ID_PROPERTY = 'P1441'
  AND (st.`RANK` IS NULL OR st.`RANK` <> 'deprecated')
  AND COALESCE(st.DELETED, 0) = 0;

-- One row per character tied to a T2S work, with its labels.
DROP TEMPORARY TABLE IF EXISTS TMP_GT_CHAR;
CREATE TEMPORARY TABLE TMP_GT_CHAR (
  ID_CHAR   VARCHAR(50) NOT NULL,
  WORKS     INT NOT NULL,
  VIAS      VARCHAR(40) NULL,
  LABEL_EN  VARCHAR(500) NULL,
  LABEL_FR  VARCHAR(500) NULL,
  PRIMARY KEY (ID_CHAR),
  KEY IDX_LABEL (LABEL_EN(100))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO TMP_GT_CHAR (ID_CHAR, WORKS, VIAS)
SELECT ID_CHAR, COUNT(DISTINCT KIND, ID_WORK), GROUP_CONCAT(DISTINCT VIA ORDER BY VIA SEPARATOR '+')
FROM TMP_GT_LINK
GROUP BY ID_CHAR;

UPDATE TMP_GT_CHAR c
LEFT JOIN T_WC_WIKIDATA_CHARACTER wc ON wc.ID_WIKIDATA = c.ID_CHAR
LEFT JOIN T_WC_WIKIDATA_ITEM wi      ON wi.ID_WIKIDATA = c.ID_CHAR
LEFT JOIN T_WC_WIKIDATA_PERSON wp    ON wp.ID_WIKIDATA = c.ID_CHAR
SET c.LABEL_EN = COALESCE(
      JSON_UNQUOTE(JSON_EXTRACT(wc.LABELS_JSON, '$.en')), NULLIF(wc.LABEL_EN, ''),
      JSON_UNQUOTE(JSON_EXTRACT(wi.LABELS_JSON, '$.en')), NULLIF(wi.LABEL_EN, ''),
      JSON_UNQUOTE(JSON_EXTRACT(wp.LABELS_JSON, '$.en')), NULLIF(wp.LABEL_EN, '')),
    c.LABEL_FR = COALESCE(
      JSON_UNQUOTE(JSON_EXTRACT(wc.LABELS_JSON, '$.fr')),
      JSON_UNQUOTE(JSON_EXTRACT(wi.LABELS_JSON, '$.fr')),
      JSON_UNQUOTE(JSON_EXTRACT(wp.LABELS_JSON, '$.fr')));

-- ---------------------------------------------------------------------------
-- The characters of the evaluations: a tag, and the items that carry the name.
-- A label pattern is wide on purpose: GT1 shows what it caught, the evaluation
-- keeps only the ids that are the character beyond doubt.
-- ---------------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS TMP_GT_TAG;
CREATE TEMPORARY TABLE TMP_GT_TAG (
  TAG      VARCHAR(20) NOT NULL,
  ID_CHAR  VARCHAR(50) NOT NULL,
  PRIMARY KEY (TAG, ID_CHAR),
  KEY IDX_CHAR (ID_CHAR)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO TMP_GT_TAG SELECT 'joker', ID_CHAR FROM TMP_GT_CHAR WHERE LABEL_EN = 'Joker' OR LABEL_EN = 'The Joker' OR LABEL_EN LIKE 'Joker (%' OR LABEL_EN LIKE 'The Joker (%' OR ID_CHAR IN ('Q217533', 'Q7743454', 'Q24049262', 'Q60429595', 'Q111269978');
INSERT IGNORE INTO TMP_GT_TAG SELECT 'q', ID_CHAR FROM TMP_GT_CHAR WHERE ID_CHAR = 'Q287297';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'sherlock', ID_CHAR FROM TMP_GT_CHAR WHERE ID_CHAR = 'Q4653' OR LABEL_EN LIKE 'Sherlock Holmes%';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'batman', ID_CHAR FROM TMP_GT_CHAR WHERE LABEL_EN = 'Batman' OR LABEL_EN LIKE 'Batman (%' OR LABEL_EN LIKE 'Bruce Wayne%';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'dracula', ID_CHAR FROM TMP_GT_CHAR WHERE ID_CHAR = 'Q3266236' OR LABEL_EN = 'Dracula' OR LABEL_EN LIKE 'Count Dracula%' OR LABEL_EN LIKE 'Dracula (%';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'maigret', ID_CHAR FROM TMP_GT_CHAR WHERE ID_CHAR = 'Q830561' OR LABEL_EN LIKE '%Maigret%';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'vader', ID_CHAR FROM TMP_GT_CHAR WHERE LABEL_EN LIKE 'Darth Vader%' OR LABEL_EN LIKE 'Anakin Skywalker%';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'napoleon', ID_CHAR FROM TMP_GT_CHAR WHERE ID_CHAR = 'Q517';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'moneypenny', ID_CHAR FROM TMP_GT_CHAR WHERE LABEL_EN LIKE '%Moneypenny%';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'bond', ID_CHAR FROM TMP_GT_CHAR WHERE ID_CHAR IN ('Q2009573', 'Q120109031') OR LABEL_EN = 'James Bond';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'robinhood', ID_CHAR FROM TMP_GT_CHAR WHERE LABEL_EN = 'Robin Hood' OR LABEL_EN LIKE 'Robin Hood (%';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'poirot', ID_CHAR FROM TMP_GT_CHAR WHERE LABEL_EN LIKE 'Hercule Poirot%';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'snowwhite', ID_CHAR FROM TMP_GT_CHAR WHERE LABEL_EN = 'Snow White' OR LABEL_EN LIKE 'Snow White (%';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'joan', ID_CHAR FROM TMP_GT_CHAR WHERE ID_CHAR = 'Q7226';
INSERT IGNORE INTO TMP_GT_TAG SELECT 'hannibal', ID_CHAR FROM TMP_GT_CHAR WHERE LABEL_EN = 'Hannibal Lecter';

-- The bare names a credit-string comparison uses today, under the normalisation of
-- CAST_CHARACTER_KEY (lowercase, anything but letters and digits removed).
DROP TEMPORARY TABLE IF EXISTS TMP_GT_BARE;
CREATE TEMPORARY TABLE TMP_GT_BARE (
  TAG       VARCHAR(20) NOT NULL,
  BARE_KEY  VARCHAR(100) NOT NULL,
  PRIMARY KEY (TAG, BARE_KEY)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO TMP_GT_BARE (TAG, BARE_KEY) VALUES
  ('joker', 'joker'), ('q', 'q'), ('sherlock', 'sherlockholmes'), ('batman', 'batman'),
  ('dracula', 'dracula'), ('dracula', 'countdracula'), ('maigret', 'maigret'),
  ('vader', 'darthvader'), ('napoleon', 'napoleon'), ('moneypenny', 'moneypenny'),
  ('moneypenny', 'missmoneypenny'), ('bond', 'jamesbond'), ('robinhood', 'robinhood'),
  ('poirot', 'herculepoirot'), ('snowwhite', 'snowwhite'), ('joan', 'joanofarc'),
  ('joan', 'jeannedarc'), ('hannibal', 'hanniballecter');

DROP TEMPORARY TABLE IF EXISTS TMP_GT_MOVIE;
CREATE TEMPORARY TABLE TMP_GT_MOVIE (
  TAG       VARCHAR(20) NOT NULL,
  ID_MOVIE  INT NOT NULL,
  VIAS      VARCHAR(60) NULL,
  ITEMS     VARCHAR(400) NULL,
  PRIMARY KEY (TAG, ID_MOVIE),
  KEY IDX_MOVIE (ID_MOVIE)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO TMP_GT_MOVIE (TAG, ID_MOVIE, VIAS, ITEMS)
SELECT t.TAG, l.ID_WORK, GROUP_CONCAT(DISTINCT l.VIA ORDER BY l.VIA SEPARATOR '+'),
       LEFT(GROUP_CONCAT(DISTINCT l.ID_CHAR ORDER BY l.ID_CHAR SEPARATOR ' '), 400)
FROM TMP_GT_TAG t
INNER JOIN TMP_GT_LINK l ON l.ID_CHAR = t.ID_CHAR
WHERE l.KIND = 'movie'
GROUP BY t.TAG, l.ID_WORK;

DROP TEMPORARY TABLE IF EXISTS TMP_GT_SERIE;
CREATE TEMPORARY TABLE TMP_GT_SERIE (
  TAG       VARCHAR(20) NOT NULL,
  ID_SERIE  INT NOT NULL,
  VIAS      VARCHAR(60) NULL,
  ITEMS     VARCHAR(400) NULL,
  PRIMARY KEY (TAG, ID_SERIE)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO TMP_GT_SERIE (TAG, ID_SERIE, VIAS, ITEMS)
SELECT t.TAG, l.ID_WORK, GROUP_CONCAT(DISTINCT l.VIA ORDER BY l.VIA SEPARATOR '+'),
       LEFT(GROUP_CONCAT(DISTINCT l.ID_CHAR ORDER BY l.ID_CHAR SEPARATOR ' '), 400)
FROM TMP_GT_TAG t
INNER JOIN TMP_GT_LINK l ON l.ID_CHAR = t.ID_CHAR
WHERE l.KIND = 'serie'
GROUP BY t.TAG, l.ID_WORK;

-- The TMDb cast credit of each Wikidata role of a tagged character: same work, same person.
DROP TEMPORARY TABLE IF EXISTS TMP_GT_CREDIT;
CREATE TEMPORARY TABLE TMP_GT_CREDIT (
  TAG             VARCHAR(20) NOT NULL,
  KIND            VARCHAR(10) NOT NULL,
  ID_WORK         INT NOT NULL,
  ID_PERSON       INT NOT NULL,
  CAST_CHARACTER  VARCHAR(600) NULL,
  CAST_KEY        VARCHAR(600) NULL,
  KEY IDX_WORK (TAG, KIND, ID_WORK),
  KEY IDX_PERSON (TAG, ID_PERSON)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO TMP_GT_CREDIT (TAG, KIND, ID_WORK, ID_PERSON, CAST_CHARACTER, CAST_KEY)
SELECT DISTINCT t.TAG, r.KIND, r.ID_WORK, p.ID_PERSON, pm.CAST_CHARACTER, pm.CAST_CHARACTER_KEY
FROM TMP_GT_TAG t
INNER JOIN TMP_GT_ROLE r ON r.ID_CHAR = t.ID_CHAR
INNER JOIN TMP_GT_PERSON p ON p.ID_WIKIDATA = r.ID_ACTOR
INNER JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.ID_MOVIE = r.ID_WORK AND pm.ID_PERSON = p.ID_PERSON
WHERE r.KIND = 'movie' AND pm.CREDIT_TYPE = 'cast' AND COALESCE(pm.DELETED, 0) = 0;

INSERT INTO TMP_GT_CREDIT (TAG, KIND, ID_WORK, ID_PERSON, CAST_CHARACTER, CAST_KEY)
SELECT DISTINCT t.TAG, r.KIND, r.ID_WORK, p.ID_PERSON, ps.CAST_CHARACTER, ps.CAST_CHARACTER_KEY
FROM TMP_GT_TAG t
INNER JOIN TMP_GT_ROLE r ON r.ID_CHAR = t.ID_CHAR
INNER JOIN TMP_GT_PERSON p ON p.ID_WIKIDATA = r.ID_ACTOR
INNER JOIN T_WC_T2S_PERSON_SERIE ps ON ps.ID_SERIE = r.ID_WORK AND ps.ID_PERSON = p.ID_PERSON
WHERE r.KIND = 'serie' AND ps.CREDIT_TYPE = 'cast' AND COALESCE(ps.DELETED, 0) = 0;

-- ---------------------------------------------------------------------------
-- GT1. The items behind each tag.
-- ---------------------------------------------------------------------------
SELECT 'GT1' AS PART, t.TAG, c.ID_CHAR, c.LABEL_EN, c.LABEL_FR, c.WORKS, c.VIAS
FROM TMP_GT_TAG t
INNER JOIN TMP_GT_CHAR c ON c.ID_CHAR = t.ID_CHAR
ORDER BY t.TAG, c.WORKS DESC, c.ID_CHAR;

-- ---------------------------------------------------------------------------
-- GT2. Movies per tag, 45 most popular.
-- ---------------------------------------------------------------------------
SELECT 'GT2' AS PART, x.TAG, x.ID_MOVIE, x.MOVIE_TITLE, x.RELEASE_YEAR, x.POP, x.VIAS, x.ITEMS, x.BARE_HIT, x.STRINGS
FROM (
  SELECT gm.TAG, m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR, ROUND(m.POPULARITY, 1) AS POP, gm.VIAS, gm.ITEMS,
         (SELECT COUNT(*) FROM TMP_GT_BARE b
            INNER JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.CREDIT_TYPE = 'cast' AND pm.DELETED = 0
                   AND pm.CAST_CHARACTER_KEY = b.BARE_KEY AND pm.ID_MOVIE = gm.ID_MOVIE
           WHERE b.TAG = gm.TAG) AS BARE_HIT,
         (SELECT LEFT(GROUP_CONCAT(DISTINCT CONCAT(p.PERSON_NAME, ' [', c.ID_PERSON, '] = ', COALESCE(c.CAST_CHARACTER, '')) SEPARATOR ' ; '), 300)
            FROM TMP_GT_CREDIT c
            INNER JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = c.ID_PERSON
           WHERE c.TAG = gm.TAG AND c.KIND = 'movie' AND c.ID_WORK = gm.ID_MOVIE) AS STRINGS,
         ROW_NUMBER() OVER (PARTITION BY gm.TAG ORDER BY m.POPULARITY DESC, m.ID_MOVIE) AS RN
  FROM TMP_GT_MOVIE gm
  INNER JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = gm.ID_MOVIE
) x
WHERE x.RN <= 45
ORDER BY x.TAG, x.RN;

SELECT 'GT2n' AS PART, TAG, COUNT(*) AS MOVIES FROM TMP_GT_MOVIE GROUP BY TAG ORDER BY TAG;

-- ---------------------------------------------------------------------------
-- GT3. Series per tag, 15 most popular.
-- ---------------------------------------------------------------------------
SELECT 'GT3' AS PART, x.TAG, x.ID_SERIE, x.SERIE_TITLE, x.POP, x.VIAS, x.ITEMS, x.STRINGS
FROM (
  SELECT gs.TAG, s.ID_SERIE, s.SERIE_TITLE, ROUND(s.POPULARITY, 1) AS POP, gs.VIAS, gs.ITEMS,
         (SELECT LEFT(GROUP_CONCAT(DISTINCT CONCAT(p.PERSON_NAME, ' [', c.ID_PERSON, '] = ', COALESCE(c.CAST_CHARACTER, '')) SEPARATOR ' ; '), 300)
            FROM TMP_GT_CREDIT c
            INNER JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = c.ID_PERSON
           WHERE c.TAG = gs.TAG AND c.KIND = 'serie' AND c.ID_WORK = gs.ID_SERIE) AS STRINGS,
         ROW_NUMBER() OVER (PARTITION BY gs.TAG ORDER BY s.POPULARITY DESC, s.ID_SERIE) AS RN
  FROM TMP_GT_SERIE gs
  INNER JOIN T_WC_T2S_SERIE s ON s.ID_SERIE = gs.ID_SERIE
) x
WHERE x.RN <= 15
ORDER BY x.TAG, x.RN;

-- ---------------------------------------------------------------------------
-- GT4. Persons per tag, 40 most popular. BARE_CREDITS counts the credits whose
-- normalised string is the bare name: 0 means the path of today cannot find the person.
-- ---------------------------------------------------------------------------
SELECT 'GT4' AS PART, x.TAG, x.ID_PERSON, x.PERSON_NAME, x.POP, x.HAS_IMG, x.MOVIES, x.SERIES, x.BARE_CREDITS, x.STRINGS
FROM (
  SELECT c.TAG, p.ID_PERSON, p.PERSON_NAME, ROUND(p.POPULARITY, 1) AS POP,
         CASE WHEN p.PROFILE_PATH IS NOT NULL AND p.PROFILE_PATH <> '' THEN 1 ELSE 0 END AS HAS_IMG,
         COUNT(DISTINCT CASE WHEN c.KIND = 'movie' THEN c.ID_WORK END) AS MOVIES,
         COUNT(DISTINCT CASE WHEN c.KIND = 'serie' THEN c.ID_WORK END) AS SERIES,
         SUM(CASE WHEN b.BARE_KEY IS NOT NULL THEN 1 ELSE 0 END) AS BARE_CREDITS,
         LEFT(GROUP_CONCAT(DISTINCT c.CAST_CHARACTER ORDER BY c.CAST_CHARACTER SEPARATOR ' | '), 250) AS STRINGS,
         ROW_NUMBER() OVER (PARTITION BY c.TAG ORDER BY p.POPULARITY DESC, p.ID_PERSON) AS RN
  FROM TMP_GT_CREDIT c
  INNER JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = c.ID_PERSON
  LEFT JOIN TMP_GT_BARE b ON b.TAG = c.TAG AND b.BARE_KEY = c.CAST_KEY
  GROUP BY c.TAG, p.ID_PERSON, p.PERSON_NAME, p.POPULARITY, p.PROFILE_PATH
) x
WHERE x.RN <= 40
ORDER BY x.TAG, x.RN;

SELECT 'GT4n' AS PART, TAG, COUNT(DISTINCT ID_PERSON) AS PERSONS FROM TMP_GT_CREDIT GROUP BY TAG ORDER BY TAG;

-- ---------------------------------------------------------------------------
-- GT5. Counter-examples: a cast credit with the bare name in a film Wikidata does
-- not tie to the character, 25 most popular per tag. Not every row is a homonym
-- (Wikidata is incomplete): the evaluation names only the obvious ones.
-- ---------------------------------------------------------------------------
SELECT 'GT5' AS PART, x.TAG, x.ID_MOVIE, x.MOVIE_TITLE, x.RELEASE_YEAR, x.POP, x.CAST_CHARACTER, x.PERSON_NAME, x.ID_PERSON
FROM (
  SELECT b.TAG, m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR, ROUND(m.POPULARITY, 1) AS POP, pm.CAST_CHARACTER, p.PERSON_NAME, p.ID_PERSON,
         ROW_NUMBER() OVER (PARTITION BY b.TAG ORDER BY m.POPULARITY DESC, m.ID_MOVIE, p.ID_PERSON) AS RN
  FROM TMP_GT_BARE b
  INNER JOIN T_WC_T2S_PERSON_MOVIE pm ON pm.CREDIT_TYPE = 'cast' AND pm.DELETED = 0 AND pm.CAST_CHARACTER_KEY = b.BARE_KEY
  INNER JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = pm.ID_MOVIE
  INNER JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = pm.ID_PERSON
  LEFT JOIN TMP_GT_MOVIE gm ON gm.TAG = b.TAG AND gm.ID_MOVIE = pm.ID_MOVIE
  WHERE gm.ID_MOVIE IS NULL
) x
WHERE x.RN <= 25
ORDER BY x.TAG, x.RN;

-- ---------------------------------------------------------------------------
-- GT6. The James Bond Collection film by film: is Q or Moneypenny tied to the
-- film by Wikidata, and how TMDb spells the credit.
-- ---------------------------------------------------------------------------
SELECT 'GT6' AS PART, col.ID_T2S_COLLECTION, m.ID_MOVIE, m.MOVIE_TITLE, m.RELEASE_YEAR,
       (SELECT GROUP_CONCAT(gm.TAG ORDER BY gm.TAG SEPARATOR ' ') FROM TMP_GT_MOVIE gm
         WHERE gm.ID_MOVIE = m.ID_MOVIE AND gm.TAG IN ('q', 'moneypenny')) AS TAGS,
       (SELECT GROUP_CONCAT(CONCAT(p.PERSON_NAME, ' [', p.ID_PERSON, '] = ', pm.CAST_CHARACTER) SEPARATOR ' ; ')
          FROM T_WC_T2S_PERSON_MOVIE pm
          INNER JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = pm.ID_PERSON
         WHERE pm.ID_MOVIE = m.ID_MOVIE AND pm.CREDIT_TYPE = 'cast' AND COALESCE(pm.DELETED, 0) = 0
           AND (pm.CAST_CHARACTER_KEY IN ('q', 'r') OR pm.CAST_CHARACTER LIKE '%Boothroyd%'
                OR pm.CAST_CHARACTER LIKE '%Moneypenny%' OR pm.CAST_CHARACTER LIKE 'Q %' OR pm.CAST_CHARACTER LIKE '% Q')) AS STRINGS
FROM T_WC_T2S_COLLECTION col
INNER JOIN T_WC_T2S_MOVIE_COLLECTION mc ON mc.ID_T2S_COLLECTION = col.ID_T2S_COLLECTION AND COALESCE(mc.DELETED, 0) = 0
INNER JOIN T_WC_T2S_MOVIE m ON m.ID_MOVIE = mc.ID_MOVIE
WHERE col.COLLECTION_NAME = 'James Bond Collection' AND COALESCE(col.DELETED, 0) = 0
ORDER BY m.RELEASE_YEAR, m.ID_MOVIE;
