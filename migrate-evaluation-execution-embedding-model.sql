-- PROVIDER-INDEP-004 (2026-12-14): the embeddings model of a campaign joins the run signature.
-- A row written by `text2sql-eval.py --embedding-model <model>` carries the model the API searched
-- ChromaDB with: text-embedding-3-large (OpenAI) or gemini-embedding-2 (the <name>_gemini768 copies).
-- NULL = text-embedding-3-large: every row written before this column was searched with it.
-- DDL: voie 2 (Philippe), then relaunch structurevaugouindb.sh so the dumps follow.

ALTER TABLE T_WC_T2S_EVALUATION_EXECUTION
  ADD COLUMN IF NOT EXISTS EMBEDDING_MODEL varchar(50) DEFAULT NULL
  COMMENT 'PROVIDER-INDEP-004 : modele d''embeddings des recherches ChromaDB (text-embedding-3-large ou gemini-embedding-2). NULL = text-embedding-3-large.'
  AFTER CACHE_PASS;

SHOW COLUMNS FROM T_WC_T2S_EVALUATION_EXECUTION LIKE 'EMBEDDING_MODEL';
