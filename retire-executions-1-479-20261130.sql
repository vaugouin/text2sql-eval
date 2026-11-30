-- Retire the English 1.1.21 executions of evaluations 1 ("What are the highest-grossing movies of
-- all time?") and 479 ("What are the highest grossing successes in 2025?"), so the evaluator
-- re-runs them on the SAME version after the entity-extraction fix of 2026-11-30. 2026-11-30.
--
-- WHY. The full English campaign of 2026-11-30 on 1.1.21 (green) ran both before the fix: the
-- reception-label word list of FASTAPI-TEXT2SQL-425 held "highest-grossing", so the extractor
-- made it a Reception_label and the SQL filtered on the box_office label instead of ordering by
-- REVENUE (both passed on 1.1.20). Fix: fastapi-text2sql 102a675, live on green, checked by hand
-- in English and French. text2sql-eval.py skips any evaluation that already has a live execution
-- row for the same API_VERSION, models and LANG. The French rows do not exist yet: the French
-- campaign runs after the fix and needs no retire. Soft delete; phase 10 of the next run
-- hard-deletes them.
--
-- HOW (voie 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-1-479-20261130.sql
-- Expected: section 1 shows 2 English executions, section 3 shows nothing.
--
-- THEN, scheduled tasks still off:
--   EVAL_IDS=1,479 EVAL_LANGUAGE=en API_VERSION=1.1.21 ./text2sql-eval.sh

-- 1. What is there.
SELECT LANG, ID_T2S_EVALUATION, COUNT(*) AS executions
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND TEXT2SQL_MODEL = 'gpt-6-sol'
  AND COMPLEX_MODEL = 'gpt-6.1-sol'
  AND RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND LANG = 'en'
  AND ID_T2S_EVALUATION IN (1, 479)
GROUP BY LANG, ID_T2S_EVALUATION ORDER BY ID_T2S_EVALUATION;

-- 2. Retire them (soft delete).
UPDATE T_WC_T2S_EVALUATION_EXECUTION
SET DELETED = 1
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND TEXT2SQL_MODEL = 'gpt-6-sol'
  AND COMPLEX_MODEL = 'gpt-6.1-sol'
  AND RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND LANG = 'en'
  AND ID_T2S_EVALUATION IN (1, 479);

-- 3. Check: nothing live is left for 1 and 479 in English on this tuple.
SELECT ID_T2S_EVALUATION, COUNT(*) AS still_live
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0
  AND API_VERSION = '001.001.021'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol'
  AND TEXT2SQL_MODEL = 'gpt-6-sol'
  AND COMPLEX_MODEL = 'gpt-6.1-sol'
  AND RESULT_ENTITY_MODEL = 'gpt-6-luna'
  AND LANG = 'en'
  AND ID_T2S_EVALUATION IN (1, 479)
GROUP BY ID_T2S_EVALUATION;
