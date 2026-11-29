-- lite.sql — the whole lite edition (it shares no layers with the others).
-- Word classes and morphology only: everything partsOfSpeech() and
-- lemmatize() need, without senses, synsets or concepts.
--
-- Runs with the OEWN database attached as `source`.

PRAGMA journal_mode = MEMORY;
PRAGMA synchronous = OFF;

-- One row per word (lowercase), with every part of speech it can be, as
-- single-letter ids: n, v, a, s (adjective satellite), r. Example: 'nv'.
CREATE TABLE lemma (
  text TEXT PRIMARY KEY NOT NULL,
  parts TEXT NOT NULL
) WITHOUT ROWID;

-- WordNet's irregular forms, e.g. ('ran', 'v', 'run'), ('better', 'a', 'good').
CREATE TABLE irregular_form (
  form TEXT NOT NULL,
  part_of_speech_id CHAR(1) NOT NULL,
  lemma TEXT NOT NULL,
  PRIMARY KEY (form, part_of_speech_id, lemma)
) WITHOUT ROWID;

BEGIN;
INSERT INTO lemma
  SELECT w.word, group_concat(DISTINCT y.posid)
  FROM source.words w
  JOIN source.senses s ON s.wordid = w.wordid
  JOIN source.synsets y ON y.synsetid = s.synsetid
  GROUP BY w.word;

INSERT INTO irregular_form
  SELECT DISTINCT m.morph, lm.posid, w.word
  FROM source.morphs m
  JOIN source.lexes_morphs lm ON lm.morphid = m.morphid
  JOIN source.words w ON w.wordid = lm.wordid;
COMMIT;
