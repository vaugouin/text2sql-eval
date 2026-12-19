-- New evaluations for the screenplay settings that a judge tied to a Wikidata item (LLM-TASKS-017),
-- written 2026-12-19 once the first of these items became T2S places.
--
-- WHAT THIS FILE DOES
-- Adds 4 questions with their French twins, all IS_EVAL = 1, in the category of the narrative places:
--   01, 02  The Shining: where its story takes place (the Overlook Hotel, place 13243), and which films
--           are set at the Overlook Hotel.
--   03, 04  The Lion, the Witch and the Wardrobe (2005): where its story takes place (Narnia, place
--           13251), and which films are set in Narnia.
-- Wikidata gives The Shining only Colorado as narrative place, and the 2005 film only London. The
-- screenplays name the Overlook Hotel and Narnia as their main setting; a Wikidata search judged by
-- Claude Opus 5.5 found the item of each (2026-12-15), and process 72 made them places of the films
-- with source 'screenplay' on 2026-12-18 (check-llm-tasks-017-shining-narnia-20261219.txt).
--
-- THE BASELINE. Asked to the API 1.1.21 (brown) on 2026-12-19, cache read and write off, English and
-- French: all four PASS. 01 returns Colorado and the Overlook Hotel, 02 and 04 return the one film.
-- These are guards: they fail if a facts reload of the screenplays (which rewrites
-- T_WC_IMSDB_SCRIPT_PLACE and drops the judged items) or a change of process 72 loses the links.
--
-- ASSERTIONS: the entity extracted, then the place or the film the answer must hold. 02 and 04 do not
-- bound the count: Doctor Sleep (Overlook Hotel) or the other Narnia films may join later.
-- FLAGS: IS_SAMPLE = 1 for the two list questions (rule of 2026-10-31); IS_SHOWCASE = 0.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only, no DDL: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-llm-tasks-017-20261219.sql
-- Expected: 4 questions on the first run, 0 on a rerun (NOT EXISTS guards). Ids are AUTO_INCREMENT.

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 01. PASSES today: Colorado (Wikidata) and the Overlook Hotel (screenplay)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Where is the story of The Shining set?', 'Où se déroule l''histoire de Shining ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Where the story takes place'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /^(The )?Shining$/i)',
  NULL,
  'COUNT(*) &gt;= 1 AND ID_LOCATION IN (13243)', NULL,
  'LLM-TASKS-017. Wikidata gives The Shining only Colorado as the place of its story. Its screenplay names the Overlook Hotel as the main setting; the Wikidata item (Q16585589) was chosen by a Claude judge over a Wikidata search, and process 72 made it a place of the film (source screenplay). Fails if a reload of the screenplay facts drops the judged item.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Where is the story of The Shining set?') AS guard);

-- 02. PASSES today: one film, The Shining (694)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which films are set at the Overlook Hotel?', 'Quels films se déroulent à l''Overlook Hotel ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Where the story takes place'),
  1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
  'seteq(entity_keys($), [&quot;Location_name1&quot;]) AND matches($.Location_name1, /Overlook/i)',
  NULL,
  'COUNT(*) &gt;= 1 AND ID_MOVIE IN (694)', NULL,
  'LLM-TASKS-017. The Overlook Hotel is a fictional place that became a T2S place only through the screenplay of The Shining (main setting, Wikidata item chosen by a Claude judge). The answer must hold The Shining; Doctor Sleep may join it later.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films are set at the Overlook Hotel?') AS guard);

-- 03. PASSES today: London (Wikidata) and Narnia (screenplay)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Where is the story of The Chronicles of Narnia: The Lion, the Witch and the Wardrobe set?',
  'Où se déroule l''histoire du Monde de Narnia : Le Lion, la sorcière blanche et l''armoire magique ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Where the story takes place'),
  1, 0, 0, 0, CURDATE(), NOW(), 1, 1,
  'seteq(entity_keys($), [&quot;Movie_title1&quot;]) AND matches($.Movie_title1, /Lion.*(Witch|sorci[èe]re)/i)',
  NULL,
  'COUNT(*) &gt;= 1 AND ID_LOCATION IN (13251)', NULL,
  'LLM-TASKS-017. Wikidata gives the 2005 film only London, where the story starts. Its screenplay names Narnia as the main setting; the Wikidata item of the fictional land (Q2886622) was chosen by a Claude judge, and process 72 made it a place of the film (source screenplay). Fails if a reload of the screenplay facts drops the judged item.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Where is the story of The Chronicles of Narnia: The Lion, the Witch and the Wardrobe set?') AS guard);

-- 04. PASSES today: one film, The Lion, the Witch and the Wardrobe (411)
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_ENTITY_EXTRACTION, ASSERTIONS_SQL_QUERY, ASSERTIONS_QUERY_RESULT, ASSERTIONS_RESULT_SHAPE, LONG_DESC)
SELECT 'Which films are set in Narnia?', 'Quels films se déroulent à Narnia ?',
  (SELECT ID_T2S_EVALUATION_CATEGORY FROM T_WC_T2S_EVALUATION_CATEGORY WHERE DESCRIPTION = 'Movies - Where the story takes place'),
  1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
  'seteq(entity_keys($), [&quot;Location_name1&quot;]) AND matches($.Location_name1, /^Narnia$/i)',
  NULL,
  'COUNT(*) &gt;= 1 AND ID_MOVIE IN (411)', NULL,
  'LLM-TASKS-017. Narnia became a T2S place through the screenplay of The Lion, the Witch and the Wardrobe (main setting, Wikidata item chosen by a Claude judge). Prince Caspian and The Voyage of the Dawn Treader are not tied to Narnia today (2026-12-19), so the answer holds one film; it must hold that one.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which films are set in Narnia?') AS guard);

SELECT e.ID_T2S_EVALUATION, c.DESCRIPTION AS CATEGORY, e.QUESTION, e.IS_SAMPLE, e.ASSERTIONS_QUERY_RESULT
FROM T_WC_T2S_EVALUATION e JOIN T_WC_T2S_EVALUATION_CATEGORY c ON c.ID_T2S_EVALUATION_CATEGORY = e.ID_T2S_EVALUATION_CATEGORY
WHERE e.QUESTION IN ('Where is the story of The Shining set?', 'Which films are set at the Overlook Hotel?',
  'Where is the story of The Chronicles of Narnia: The Lion, the Witch and the Wardrobe set?', 'Which films are set in Narnia?')
ORDER BY e.ID_T2S_EVALUATION;
