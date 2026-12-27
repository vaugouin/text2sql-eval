-- Evaluation 2297, "List movies in the Danny Peary's Cult Movies list": its French text lost the
-- word "list" and the name of the list, so the API searched the films Danny Peary worked on (0 rows).
-- Writes T_WC_T2S_EVALUATION only (1 row). A re-run changes nothing.
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;
UPDATE T_WC_T2S_EVALUATION
SET QUESTION_FR = 'Liste les films de la liste Danny Peary''s Cult Movies', TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 2297
  AND BINARY QUESTION_FR = BINARY 'Les films cultes de Danny Peary';
SELECT 'Row 2297 updated (1 expected)' AS SECTION, ROW_COUNT() AS N;
SELECT ID_T2S_EVALUATION AS ID, IS_SAMPLE AS S, IS_SHOWCASE AS W, QUESTION, QUESTION_FR
FROM T_WC_T2S_EVALUATION WHERE ID_T2S_EVALUATION = 2297;
