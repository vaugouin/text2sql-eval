-- TEXT2SQL-EVAL-018: progress of the Claude 5.6 campaign (text2sql on claude-sonnet-5-6). Read-only.
-- Rows per language and kind, pass rate, text2sql time median proxy (average), last execution time,
-- then the evaluator's server variables (current process, resume id).
SELECT LANG, IF(VISION_MODEL IS NULL, 'text', 'image') AS KIND, COUNT(*) AS N_ROWS,
       ROUND(AVG(ASSERTIONS_TOTAL_SCORE = 1) * 100, 1) AS PCT_PASS,
       ROUND(AVG(TEXT2SQL_PROCESSING_TIME), 2) AS AVG_T2S_S,
       SUM(COMPLEX_MODEL_USED = 1) AS N_ESCALATED,
       MIN(TIM_EXECUTION) AS FIRST_ROW, MAX(TIM_EXECUTION) AS LAST_ROW
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE COALESCE(DELETED, 0) = 0 AND API_VERSION = '001.001.021'
  AND ENTITY_EXTRACTION_MODEL = 'claude-sonnet-5-6' AND TEXT2SQL_MODEL = 'claude-sonnet-5-6'
GROUP BY LANG, KIND ORDER BY LANG, KIND;

SELECT VAR_NAME, LEFT(VAR_VALUE, 200) AS VAR_VALUE, TIM_UPDATED
FROM T_WC_SERVER_VARIABLE
WHERE DELETED = 0 AND VAR_NAME LIKE 'strtext2sqleval%'
ORDER BY VAR_NAME;
