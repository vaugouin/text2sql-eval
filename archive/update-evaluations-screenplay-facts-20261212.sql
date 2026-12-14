-- LLM-TASKS-015: the evaluation "Which films are about a political assassination?" (3043) rested on a
-- link the full reading of the screenplays does not give.
--
-- It was written on 2026-12-11 from the pilot, where Claude Haiku 5.5 named one theme of the
-- screenplay of JFK (movie 820) "political assassination". In the full run of 2026-12-12 (the same
-- prompt, 1,195 screenplays), the model named that subject "assassination" and "assassination of
-- president", two topics JFK already carries from its TMDb keywords: no script got "political
-- assassination", so the question could never pass on what will be loaded.
--
-- The full run gives JFK three themes of confidence high that it does not carry today: government
-- cover-up, government conspiracy and criminal trial. The question moves to the first one. Asked to
-- the live API (1.1.21) on 2026-12-12, it returns the 28 films of the topic and JFK is not one of
-- them: it fails today, and passes once the themes read in the screenplays reach the topics the API
-- reads.
--
-- Writes T_WC_T2S_EVALUATION: 1 row updated (question, French twin, description). Route 1 (agent).

SET NAMES utf8mb4;

UPDATE T_WC_T2S_EVALUATION
   SET QUESTION = 'Which films are about a government cover-up?',
       QUESTION_FR = 'Quels films parlent d''une affaire étouffée par le gouvernement ?',
       LONG_DESC = 'LLM-TASKS-015. The topics of a film come from its TMDb keywords alone: JFK carries assassination and conspiracy, not government cover-up, which 28 other films carry. Its screenplay gives the link (full reading of 2026-12-12, confidence high). Passes once the themes read in the screenplays reach the topics the API reads. Replaces the question on a political assassination, a theme the pilot gave JFK and the full reading named otherwise.',
       TIM_UPDATED = NOW()
 WHERE QUESTION = 'Which films are about a political assassination?';

SELECT ROW_COUNT() AS ROWS_UPDATED;

SELECT ID_T2S_EVALUATION, QUESTION, QUESTION_FR, ASSERTIONS_QUERY_RESULT, IS_EVAL
  FROM T_WC_T2S_EVALUATION
 WHERE QUESTION IN ('Which films are about a government cover-up?', 'Which films are about a political assassination?');
