-- Evaluation 2326, left alone by fix-french-questions-20261226.sql: its French text holds an
-- apostrophe stored as an HTML entity, which the JSON export shows decoded.
-- Writes T_WC_T2S_EVALUATION only (1 row). A re-run changes nothing.
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;
UPDATE T_WC_T2S_EVALUATION
SET QUESTION_FR = 'Montre-moi 5 bandes-annonces de films prises au hasard', TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 2326
  AND BINARY QUESTION_FR = BINARY 'Montre-moi 5 bandes d&#039;annonces de film prises au hasard';
SELECT 'Row 2326 updated' AS SECTION, ROW_COUNT() AS N;
SELECT 'Live questions holding an HTML entity' AS SECTION;
SELECT ID_T2S_EVALUATION AS ID, IS_SAMPLE AS S, IS_SHOWCASE AS W, QUESTION, QUESTION_FR
FROM T_WC_T2S_EVALUATION
WHERE COALESCE(DELETED, 0) = 0 AND (QUESTION LIKE '%&#%' OR QUESTION_FR LIKE '%&#%' OR QUESTION LIKE '%&quot%' OR QUESTION_FR LIKE '%&quot%' OR QUESTION LIKE '%&amp%' OR QUESTION_FR LIKE '%&amp%')
ORDER BY ID_T2S_EVALUATION;
