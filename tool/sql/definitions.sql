-- definitions.sql — layer 3 (standard and complete editions).
-- Synset definitions (Concept.definition) and usage examples (examples()).

ALTER TABLE synset ADD COLUMN definition TEXT;

-- Usage examples. Upstream `sampleid` is NOT unique (it is unique only together
-- with synsetid), so it must not be used as the key: doing that with
-- INSERT OR IGNORE silently dropped ~7% of examples in Lexicor 0.2.0. Rows are
-- numbered in a fixed order instead; complete.sql relies on the same order.
CREATE TABLE sample (
  id INTEGER PRIMARY KEY NOT NULL,
  synset_id INTEGER NOT NULL REFERENCES synset(id),
  text TEXT NOT NULL
);

BEGIN;
UPDATE synset SET definition = s.definition
  FROM source.synsets s WHERE s.synsetid = synset.id;

INSERT INTO sample (id, synset_id, text)
  SELECT row_number() OVER (ORDER BY sampleid, synsetid), synsetid, sample
  FROM source.samples;
COMMIT;

CREATE INDEX idx_sample_synset_id ON sample(synset_id);
