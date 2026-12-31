-- TMDB-MOVIE-PREPROCESS-087. Retire the 9 live executions of evaluation 2538 ("Movies based on a true story" /
-- "Films inspirés d'une histoire vraie") on API 1.1.21, all models: 5 English, 4 French.
--
-- WHY. They ran from 2026-11-30 to 2026-12-22, before the prompt fix of 2026-12-24: the prompts named a topic
-- 'true story' that does not exist, and the answer came from the small topic 'real story' instead of 'based on true
-- story'. They score 1 only because 2538 asked for no more than one row at the time; it now asserts the topic and two
-- films. The evaluator skips a configuration that already has a live execution, and the fix shipped without a version
-- bump, so these rows must be retired before 2538 can run again on 1.1.21.
-- Rows listed in check-2538-live-executions-20261231.txt.
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   cd ~/docker/text2sql-eval && git pull --ff-only
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-2538-true-story.sql
-- Expected: section 1 shows en 5 and fr 4, section 2 RETIRED = 9, section 3 STILL_LIVE = 0. A rerun retires 0.
-- UNDO: UPDATE T_WC_T2S_EVALUATION_EXECUTION SET DELETED = 0 WHERE ID_ROW IN (the 9 ids below).

-- 1. The rows to retire, per language. Read-only.
SELECT LANG, COUNT(*) AS LIVE
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE ID_ROW IN (25723, 26970, 28118, 28119, 28286, 28287, 29183, 30566, 31987)
  AND ID_T2S_EVALUATION = 2538 AND API_VERSION = '001.001.021' AND DELETED = 0
GROUP BY LANG ORDER BY LANG;

-- 2. Retire them. Soft delete (DELETED = 1), what every evaluator query filters on.
UPDATE T_WC_T2S_EVALUATION_EXECUTION
SET DELETED = 1, TIM_UPDATED = NOW()
WHERE ID_ROW IN (25723, 26970, 28118, 28119, 28286, 28287, 29183, 30566, 31987)
  AND ID_T2S_EVALUATION = 2538 AND API_VERSION = '001.001.021' AND DELETED = 0;
SELECT ROW_COUNT() AS RETIRED;

-- 3. Check: no run from before the fix is left on 1.1.21.
SELECT COUNT(*) AS STILL_LIVE
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE ID_T2S_EVALUATION = 2538 AND API_VERSION = '001.001.021' AND DELETED = 0
  AND TIM_EXECUTION < '2026-12-24';
