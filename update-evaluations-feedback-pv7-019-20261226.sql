-- User feedback pv7 #19 (2026-12-25, t2s-front): "this result should be displayed a cards with pictures".
-- Evaluation 3135, "Which occupations do Agnès Varda and Stanley Kubrick have in common?" (FR twin).
-- Replayed 2026-12-26 on 1.1.21, cache off: English gives card-grid, French gives ranked-bars because
-- its SQL orders by the stored PERSON_COUNT. The shape assertion (out of score) fails today in French.
-- Writes at most 1 row of T_WC_T2S_EVALUATION, only while its shape assertion is empty.
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

UPDATE T_WC_T2S_EVALUATION
SET ASSERTIONS_RESULT_SHAPE = 'representation == card-grid', TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 3135
  AND QUESTION = 'Which occupations do Agnès Varda and Stanley Kubrick have in common?'
  AND (ASSERTIONS_RESULT_SHAPE IS NULL OR ASSERTIONS_RESULT_SHAPE = '');

SELECT ROW_COUNT() AS ROWS_WRITTEN;

SELECT ID_T2S_EVALUATION, QUESTION, QUESTION_FR, ASSERTIONS_RESULT_SHAPE
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION = 3135;
