-- WIKIPEDIA-CRAWLER-037: three checks on the award rerun, and how many matched results name a variant
-- of a prize (short film, first work, documentary...) that the matched award does not name. Read-only.
SELECT ID_MOVIE, MOVIE_TITLE, YEAR(DAT_RELEASE) AS Y FROM T_WC_T2S_MOVIE WHERE ID_MOVIE IN (676, 63193, 18);
SELECT p.PERSON_NAME, a.AWARD_NAME, pa.AWARD_YEAR, pa.SOURCE, pa.ID_MOVIE_FOR FROM T_WC_T2S_PERSON_AWARD pa JOIN T_WC_T2S_AWARD a ON a.ID_AWARD = pa.ID_AWARD JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = pa.ID_PERSON WHERE p.ID_PERSON IN (9088, 19797) AND a.AWARD_NAME LIKE 'Academy Award for Best Act%';
CREATE TEMPORARY TABLE TMP_V AS
SELECT w.ID_ROW, w.RESULT_CODE, w.MATCH_ROUTE, w.CATEGORY_NAME, w.AWARD_NAME AS BODY, COALESCE(a.AWARD_NAME, n.NOMINATION_NAME) AS MATCHED, CONCAT_WS(' ', a.AWARD_NAME, a.AWARD_NAME_FR, n.NOMINATION_NAME, n.NOMINATION_NAME_FR) AS NAMES
FROM T_WC_T2S_WIKIPEDIA_AWARD w LEFT JOIN T_WC_T2S_AWARD a ON a.ID_AWARD = w.ID_AWARD LEFT JOIN T_WC_T2S_NOMINATION n ON n.ID_NOMINATION = w.ID_NOMINATION
WHERE w.ID_AWARD IS NOT NULL OR w.ID_NOMINATION IS NOT NULL;
SELECT COUNT(*) AS MATCHED_ROWS, SUM(V) AS WITH_A_FOREIGN_QUALIFIER FROM (
  SELECT (LOWER(CATEGORY_NAME) REGEXP 'short|court.?m|documenta|first|premi[eè]re? (oe|œ|film|long)|petit|small|little|special|sp[ée]cial|animat|jeune|youth|young|student|[ée]tudiant|honou?r|nouveau|children|enfant|public|audience|generation')
     AND NOT (LOWER(NAMES) REGEXP 'short|court.?m|documenta|first|premi[eè]re? (oe|œ|film|long)|petit|small|little|special|sp[ée]cial|animat|jeune|youth|young|student|[ée]tudiant|honou?r|nouveau|children|enfant|public|audience|generation') AS V FROM TMP_V) x;
SELECT MATCHED, CATEGORY_NAME, COUNT(*) AS N FROM TMP_V
WHERE LOWER(CATEGORY_NAME) REGEXP 'short|court.?m|documenta|first|premi[eè]re? (oe|œ|film|long)|petit|small|little|special|sp[ée]cial|animat|jeune|youth|young|student|[ée]tudiant|honou?r|nouveau|children|enfant|public|audience|generation'
  AND NOT (LOWER(NAMES) REGEXP 'short|court.?m|documenta|first|premi[eè]re? (oe|œ|film|long)|petit|small|little|special|sp[ée]cial|animat|jeune|youth|young|student|[ée]tudiant|honou?r|nouveau|children|enfant|public|audience|generation')
GROUP BY MATCHED, CATEGORY_NAME ORDER BY N DESC LIMIT 60;
