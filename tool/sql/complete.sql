-- complete.sql — layer 4 (complete edition only).
-- Everything else OEWN provides that the standard edition leaves out.

-- Standard WordNet sense keys (e.g. 'hood%1:14:01::) and corpus frequencies.
ALTER TABLE sense ADD COLUMN sense_key TEXT;
ALTER TABLE sense ADD COLUMN tag_count INTEGER;

-- Original capitalisation; `word.text` is always lowercase.
CREATE TABLE cased_word (
  id INTEGER PRIMARY KEY NOT NULL,
  word_id INTEGER NOT NULL REFERENCES word(id),
  text TEXT NOT NULL
);

-- IPA pronunciations, per word and part of speech, with variety (GB, US, ...).
CREATE TABLE pronunciation (
  id INTEGER PRIMARY KEY NOT NULL,
  ipa TEXT NOT NULL
);
CREATE TABLE word_pronunciation (
  word_id INTEGER NOT NULL REFERENCES word(id),
  part_of_speech_id CHAR(1) NOT NULL REFERENCES part_of_speech(id),
  pronunciation_id INTEGER NOT NULL REFERENCES pronunciation(id),
  variety TEXT
);

-- Cross-resource identifiers.
CREATE TABLE ili (
  synset_id INTEGER PRIMARY KEY NOT NULL REFERENCES synset(id),
  ili TEXT NOT NULL
);
CREATE TABLE wikidata (
  synset_id INTEGER NOT NULL REFERENCES synset(id),
  wikidata TEXT NOT NULL
);

-- Verb syntax: generic frames ("Somebody ----s") and example templates.
CREATE TABLE verb_frame (id INTEGER PRIMARY KEY NOT NULL, frame TEXT NOT NULL);
CREATE TABLE verb_template (id INTEGER PRIMARY KEY NOT NULL, template TEXT NOT NULL);
CREATE TABLE sense_verb_frame (
  synset_id INTEGER NOT NULL REFERENCES synset(id),
  word_id INTEGER NOT NULL REFERENCES word(id),
  frame_id INTEGER NOT NULL REFERENCES verb_frame(id)
);
CREATE TABLE sense_verb_template (
  synset_id INTEGER NOT NULL REFERENCES synset(id),
  word_id INTEGER NOT NULL REFERENCES word(id),
  template_id INTEGER NOT NULL REFERENCES verb_template(id)
);

-- Adjective position (attributive, predicative, immediately postnominal).
CREATE TABLE adjective_position (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL);
CREATE TABLE sense_adjective_position (
  synset_id INTEGER NOT NULL REFERENCES synset(id),
  word_id INTEGER NOT NULL REFERENCES word(id),
  position_id TEXT NOT NULL REFERENCES adjective_position(id)
);

-- Usage notes such as "'plenty' is nonstandard".
CREATE TABLE usage_note (
  id INTEGER PRIMARY KEY NOT NULL,
  synset_id INTEGER REFERENCES synset(id),
  word_id INTEGER REFERENCES word(id),
  text TEXT NOT NULL
);

-- Attribution of a usage example (author or work), when upstream has one.
ALTER TABLE sample ADD COLUMN source TEXT;

BEGIN;
UPDATE sense SET sense_key = s.sensekey, tag_count = s.tagcount
  FROM source.senses s WHERE s.senseid = sense.id;

INSERT INTO cased_word SELECT casedwordid, wordid, casedword FROM source.casedwords;
INSERT INTO pronunciation SELECT pronunciationid, pronunciation FROM source.pronunciations;
INSERT INTO word_pronunciation
  SELECT DISTINCT wordid, posid, pronunciationid, variety FROM source.lexes_pronunciations;
INSERT OR IGNORE INTO ili SELECT synsetid, ili FROM source.ilis;
INSERT INTO wikidata SELECT synsetid, wikidata FROM source.wikidatas;
INSERT INTO verb_frame SELECT frameid, frame FROM source.vframes;
INSERT INTO verb_template SELECT templateid, template FROM source.vtemplates;
INSERT INTO sense_verb_frame SELECT DISTINCT synsetid, wordid, frameid FROM source.senses_vframes;
INSERT INTO sense_verb_template
  SELECT DISTINCT synsetid, wordid, templateid FROM source.senses_vtemplates;
INSERT INTO adjective_position SELECT positionid, position FROM source.adjpositions;
INSERT INTO sense_adjective_position
  SELECT DISTINCT synsetid, wordid, positionid FROM source.senses_adjpositions;
INSERT INTO usage_note SELECT usageid, synsetid, wordid, usagenote FROM source.usages;

-- Same numbering as definitions.sql, so row ids line up.
UPDATE sample SET source = numbered.source
  FROM (
    SELECT row_number() OVER (ORDER BY sampleid, synsetid) AS id, source
    FROM source.samples
  ) AS numbered
  WHERE numbered.id = sample.id AND numbered.source IS NOT NULL;
COMMIT;

CREATE UNIQUE INDEX idx_sense_key               ON sense(sense_key);
CREATE INDEX idx_cased_word_word_id             ON cased_word(word_id);
CREATE INDEX idx_word_pronunciation_word_id     ON word_pronunciation(word_id);
CREATE INDEX idx_wikidata_synset_id             ON wikidata(synset_id);
CREATE INDEX idx_sense_verb_frame_synset_word   ON sense_verb_frame(synset_id, word_id);
CREATE INDEX idx_sense_verb_template_synset_word ON sense_verb_template(synset_id, word_id);
CREATE INDEX idx_sense_adjective_position       ON sense_adjective_position(synset_id, word_id);
CREATE INDEX idx_usage_note_synset_id           ON usage_note(synset_id);
