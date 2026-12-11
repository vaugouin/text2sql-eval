-- Silent fallback of the complex model (TEXT2SQL-EVAL-018).
-- When the complex (escalation) model answers 404 or "not found", fastapi-text2sql retries
-- once on its fallback model (gpt-6-sol in 1.1.21) and only prints a line in its log. The
-- execution row still says COMPLEX_MODEL = the requested model, so a campaign arm could
-- be scored as "Fable 5.2 on complex questions" while Sol answered them. The model really
-- called is in the response: llm_usage.complex_question.model (several models joined by a
-- comma when a request called more than one). This query counts, per arm, the escalated
-- rows whose recorded model is not the requested one.
-- Read-only; runs under the agent account (ssh vps-agent run).

SELECT
    e.API_VERSION,
    e.LANG,
    e.COMPLEX_MODEL AS REQUESTED_COMPLEX_MODEL,
    COALESCE(
        JSON_UNQUOTE(JSON_EXTRACT(e.JSON_RESULT, '$.llm_usage.complex_question.model')),
        JSON_UNQUOTE(JSON_EXTRACT(e.JSON_RESULT, '$.api_output.llm_usage.complex_question.model'))
    ) AS CALLED_COMPLEX_MODEL,
    COUNT(*) AS N_ROWS
FROM T_WC_T2S_EVALUATION_EXECUTION e
WHERE e.API_VERSION IN ('1.1.21', '001.001.021')
  AND e.COMPLEX_MODEL_USED = 1
  AND e.TIM_EXECUTION >= '2026-12-11'
GROUP BY e.API_VERSION, e.LANG, e.COMPLEX_MODEL, CALLED_COMPLEX_MODEL
ORDER BY e.API_VERSION, e.LANG, e.COMPLEX_MODEL, N_ROWS DESC;
