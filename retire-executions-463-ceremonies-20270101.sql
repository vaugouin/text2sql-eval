-- Retire the 104 answers (52 award questions, English and French) given on green on 2026-12-31, so
-- the evaluator asks them again on violet: it skips any evaluation that already has a live execution
-- for the same API version, models and language, and only re-scores the old answer.
--
-- WHY. Violet still says 1.1.21 but now filters the wins on a ceremony given by its number ("the 84th
-- Academy Awards") and finds the awards of "César" written alone (FASTAPI-TEXT2SQL-463). The award
-- tables changed too in the night of 2027-01-01: wins are dated by their ceremony. Scores of the
-- retired answers: 38 of 52 in English, 39 of 52 in French, before question 39 was corrected
-- (doc/sql/check-037-award-failures-rerun-20261231.txt).
--
-- HOW (route 2: T_WC_T2S_EVALUATION_EXECUTION is not one of the agent-writable tables):
--   ~/docker/tools/runsqlvaugouindb.sh ~/docker/text2sql-eval/retire-executions-463-ceremonies-20270101.sql
-- Expected: section 1 shows 104 rows, section 2 retires 104, section 3 shows 0. Safe to run again:
-- it never touches an answer given after 16:42 on 2027-01-01, when violet restarted with the fix.
-- The next evaluator run purges the rows.

-- 1. What is there. Read-only: 104 rows expected.
SELECT ID_ROW, ID_T2S_EVALUATION, LANG, TIM_EXECUTION, ASSERTIONS_TOTAL_SCORE AS TOTAL
FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0 AND API_VERSION = '001.001.021' AND TIM_EXECUTION < '2027-01-01 16:42:00'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol' AND TEXT2SQL_MODEL = 'gpt-6-sol' AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND RESULT_ENTITY_MODEL = 'gpt-6-luna' AND VISION_MODEL IS NULL AND (EMBEDDING_MODEL IS NULL OR EMBEDDING_MODEL = 'text-embedding-3-large')
  AND ID_T2S_EVALUATION IN (39,65,75,197,331,332,337,338,694,883,959,2194,2278,2283,2289,2291,2301,2302,2303,2304,2305,2309,2310,2311,2313,2337,2343,2349,2399,2400,2447,2456,2469,2470,2486,2487,2585,2632,2699,2712,2713,2714,2731,2864,2898,2919,2943,2944,3020,3075,3089,3091,3093,3095,3097,3098,3110,3117)
ORDER BY LANG, ID_T2S_EVALUATION;

-- 2. Retire them. Soft delete only (DELETED = 1), what every evaluator query filters on.
UPDATE T_WC_T2S_EVALUATION_EXECUTION SET DELETED = 1, TIM_UPDATED = NOW()
WHERE DELETED = 0 AND API_VERSION = '001.001.021' AND TIM_EXECUTION < '2027-01-01 16:42:00'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol' AND TEXT2SQL_MODEL = 'gpt-6-sol' AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND RESULT_ENTITY_MODEL = 'gpt-6-luna' AND VISION_MODEL IS NULL AND (EMBEDDING_MODEL IS NULL OR EMBEDDING_MODEL = 'text-embedding-3-large')
  AND ID_T2S_EVALUATION IN (39,65,75,197,331,332,337,338,694,883,959,2194,2278,2283,2289,2291,2301,2302,2303,2304,2305,2309,2310,2311,2313,2337,2343,2349,2399,2400,2447,2456,2469,2470,2486,2487,2585,2632,2699,2712,2713,2714,2731,2864,2898,2919,2943,2944,3020,3075,3089,3091,3093,3095,3097,3098,3110,3117);
SELECT ROW_COUNT() AS retired;

-- 3. Check: 0 left.
SELECT COUNT(*) AS still_live FROM T_WC_T2S_EVALUATION_EXECUTION
WHERE DELETED = 0 AND API_VERSION = '001.001.021' AND TIM_EXECUTION < '2027-01-01 16:42:00'
  AND ENTITY_EXTRACTION_MODEL = 'gpt-6-sol' AND TEXT2SQL_MODEL = 'gpt-6-sol' AND COMPLEX_MODEL = 'gpt-6.2-sol'
  AND RESULT_ENTITY_MODEL = 'gpt-6-luna' AND VISION_MODEL IS NULL AND (EMBEDDING_MODEL IS NULL OR EMBEDDING_MODEL = 'text-embedding-3-large')
  AND ID_T2S_EVALUATION IN (39,65,75,197,331,332,337,338,694,883,959,2194,2278,2283,2289,2291,2301,2302,2303,2304,2305,2309,2310,2311,2313,2337,2343,2349,2399,2400,2447,2456,2469,2470,2486,2487,2585,2632,2699,2712,2713,2714,2731,2864,2898,2919,2943,2944,3020,3075,3089,3091,3093,3095,3097,3098,3110,3117);
