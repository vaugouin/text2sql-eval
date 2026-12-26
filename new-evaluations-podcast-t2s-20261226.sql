-- The three questions a viewer of the French two-voice podcast episode is invited to replay on the public demo, where
-- a question of the samples whose answer is in the exact cache needs no API key.
--
-- GROUND TRUTH: check-podcast-t2s-questions-20261226.txt.
--   01 Louis de Funes, 1960s: 33 films as an actor outside appearances as himself. Five of his best known asked for.
--   02 directed by Godard, with Belmondo in the cast: 4 films (Breathless, A Woman Is a Woman, Pierrot le Fou, and the
--      1958 short Charlotte and Her Boyfriend).
--   03 the same four, asked with "tournes avec" / "make with". API 1.1.21 reads Godard as an actor and returns 3 films,
--      without Pierrot le Fou: this evaluation FAILS ON PURPOSE until the API reads the preposition. The episode shows
--      that misreading, so its cached French answer (cache row 46324) must stay as it is while the episode says so.
--   Morceaux de Cannes (847138), a 2021 archive film crediting both as cast, must be left out of 02 and 03.
--
-- FLAGS: IS_EVAL = 1 and IS_SAMPLE = 1 on the three. IS_SHOWCASE = 1 on 01 and 02 only (ids with a poster, right
-- answer): the voice agent's wall must not offer a question it answers wrong.
--
-- ROUTING: INSERTs on the evaluation table only, route 1. Expected: 3 rows on the first run, 0 on a rerun.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-podcast-t2s-20261226.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 01
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'Which movies with Louis de Funès were released in the 1960s?', 'Quels sont les films avec Louis de Funès sortis dans les années 60 ?',
  4, 1, 1, 1, 0, CURDATE(), NOW(), 1, 1,
  'ID_MOVIE IN (8290, 2798, 25866, 4727, 2462) AND ID_MOVIE NOT IN (847138)',
  'Podcast T2S, opening question. 33 films on 2026-12-26: La Grande Vadrouille, Oscar, Le Corniaud, Le Gendarme de Saint-Tropez and Hibernatus among them.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which movies with Louis de Funès were released in the 1960s?') AS guard);

-- 02
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'Which movies directed by Jean-Luc Godard have Jean-Paul Belmondo as an actor?', 'Quels films réalisés par Jean-Luc Godard ont Jean-Paul Belmondo comme acteur ?',
  4, 1, 1, 1, 0, CURDATE(), NOW(), 1, 1,
  'ID_MOVIE IN (269, 31522, 2786, 44461) AND ID_MOVIE NOT IN (847138)',
  'Podcast T2S, roles named: a director and an actor. Four films, one of them a short.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which movies directed by Jean-Luc Godard have Jean-Paul Belmondo as an actor?') AS guard);

-- 03
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER,
   ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'Which movies did Jean-Paul Belmondo make with Jean-Luc Godard?', 'Quels films Jean-Paul Belmondo a-t-il tournés avec Jean-Luc Godard ?',
  4, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
  'ID_MOVIE IN (269, 31522, 2786, 44461) AND ID_MOVIE NOT IN (847138)',
  'Podcast T2S, roles implied: an actor makes a film WITH a director. API 1.1.21 looks for Godard in the cast and loses Pierrot le Fou and A Woman Is a Woman. Fails until that is fixed.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION WHERE QUESTION = 'Which movies did Jean-Paul Belmondo make with Jean-Luc Godard?') AS guard);

-- Control: the 3 rows, and their French answer in the exact cache
SELECT e.ID_T2S_EVALUATION, e.ID_T2S_EVALUATION_CATEGORY AS CAT, e.IS_EVAL, e.IS_SAMPLE, e.IS_SHOWCASE, e.QUESTION, e.QUESTION_FR,
       e.ASSERTIONS_QUERY_RESULT,
       (SELECT MAX(c.ID_ROW) FROM T_WC_T2S_CACHE c WHERE c.QUESTION = e.QUESTION_FR AND c.UI_LANGUAGE = 'fr' AND c.IS_ANONYMIZED = 0
           AND COALESCE(c.DELETED, 0) = 0 AND c.API_VERSION = '001.001.021') AS CACHE_ROW_FR
FROM T_WC_T2S_EVALUATION e
WHERE e.LONG_DESC LIKE 'Podcast T2S,%'
ORDER BY e.ID_T2S_EVALUATION;
