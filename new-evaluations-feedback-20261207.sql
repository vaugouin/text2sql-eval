-- Defect-closing evaluations for user feedback #18 (2026-12-07, t2s-front on demo.vaugouin.com,
-- API 1.1.21): "Films directed by a woman in 1975?" listed Jaws and Dersu Uzala.
--
-- THE DEFECT (sql_generation; served from the cache on ovh-pv8, and generated afresh the same way on
-- pv7 brown 1.1.21 the same day; ground truth
-- fastapi-text2sql/maintenance/feedback-018-woman-director-1975-ground-truth.sql).
-- "Directed by a woman" became GENDER = 1 AND CREW_DEPARTMENT = 'Directing', with no
-- CREW_JOB = 'Director': any woman of the directing crew makes the film match. Jaws (578) matches
-- through Verna Fields (8556), second unit director; Dersu Uzala (9764) through Teruyo Nogami
-- (143707), script supervisor. Truth for 1975: 161 films with a woman as Director; the served
-- query matches 232 (71 intruders: script supervisors 34, assistant directors 18, first assistant
-- directors 13, continuity 8, second unit and trainees 4).
--
-- THE ASSERTIONS name what went wrong, not today's answer: the two intruders the user named as
-- NOT IN counter-examples (never give these rows a refresh SQL: it would overwrite the NOT IN),
-- plus a non-empty result. No IN list of women directors, so the rows do not age when a film is
-- added. All three fail on 1.1.21 (1 and 2 by the served and replayed SQL; 3 is the same fault
-- seen from the person side, to confirm at the first run).
--
-- WHAT. Three questions, EN and FR in the same row, category 4 (Movies, cast and crew) like the
-- director-attribution rows of FASTAPI-TEXT2SQL-416.
-- FLAGS: IS_EVAL = 1, IS_SAMPLE = 1, IS_SHOWCASE = 0 (a counter-example lists no entity to show).
-- RE-RUN GUARD: INSERT ... SELECT ... WHERE NOT EXISTS on the English question.
--
-- ROUTING: INSERTs on T_WC_T2S_EVALUATION only: voie 1 (pv7). Commit and push before running.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run -e text2sql-eval/new-evaluations-feedback-20261207.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. Feedback #18, the user's own question
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'Films directed by a woman in 1975?',
       'Les films réalisés par une femme en 1975 ?',
       4, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE NOT IN (578, 9764) AND COUNT(*) > 0',
       'User feedback #18 (2026-12-07, t2s-front, "Jaws and Dersu Usala directed by a woman, really ?!?!"). The SQL kept any woman of the Directing department (no CREW_JOB = ''Director''): Jaws (578) through its second unit director Verna Fields, Dersu Uzala (9764) through its script supervisor Teruyo Nogami. Truth on 2026-12-07: 161 films, the served query matched 232. FASTAPI-TEXT2SQL-427.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'Films directed by a woman in 1975?') AS guard);

-- 2. The same fault under another wording
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'Which movies from 1975 have a female director?',
       'Quels films de 1975 ont une réalisatrice ?',
       4, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_MOVIE NOT IN (578, 9764) AND COUNT(*) > 0',
       'User feedback #18, second wording ("female director", "réalisatrice"). Same counter-examples: Jaws (578) and Dersu Uzala (9764) were directed by Steven Spielberg and Akira Kurosawa; the women in their directing crew held other jobs. FASTAPI-TEXT2SQL-427.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'Which movies from 1975 have a female director?') AS guard);

-- 3. The same fault seen from the person side
INSERT INTO T_WC_T2S_EVALUATION
  (QUESTION, QUESTION_FR, ID_T2S_EVALUATION_CATEGORY, IS_EVAL, IS_SAMPLE, IS_SHOWCASE, DELETED, DAT_CREAT, TIM_UPDATED, ID_CREATOR, ID_OWNER, ASSERTIONS_QUERY_RESULT, LONG_DESC)
SELECT 'Which women directed a film released in 1975?',
       'Quelles femmes ont réalisé un film sorti en 1975 ?',
       4, 1, 1, 0, 0, CURDATE(), NOW(), 1, 1,
       'ID_PERSON NOT IN (8556, 143707) AND COUNT(*) > 0',
       'User feedback #18, person side. Verna Fields (8556, second unit director of Jaws) and Teruyo Nogami (143707, script supervisor of Dersu Uzala) directed no film released in 1975; Lina Wertmüller (26265, Seven Beauties) did. FASTAPI-TEXT2SQL-427.'
FROM DUAL WHERE NOT EXISTS (
  SELECT 1 FROM (SELECT ID_T2S_EVALUATION FROM T_WC_T2S_EVALUATION
    WHERE QUESTION = 'Which women directed a film released in 1975?') AS guard);

SELECT ID_T2S_EVALUATION, QUESTION, ASSERTIONS_QUERY_RESULT FROM T_WC_T2S_EVALUATION
WHERE LONG_DESC LIKE '%FASTAPI-TEXT2SQL-427%' ORDER BY ID_T2S_EVALUATION;
