-- essential.sql — base layer of the essential, standard and complete editions.
-- Words, senses, synsets (part of speech + domain), and irregular morphology:
-- everything lookup(), synonyms() and lemmatize() need.
--
-- Runs with the OEWN database attached as `source` (see tool/sql/oewn.sql for
-- the upstream schema).

PRAGMA journal_mode = MEMORY;
PRAGMA synchronous = OFF;
PRAGMA foreign_keys = OFF;

CREATE TABLE part_of_speech (
  id CHAR(1) PRIMARY KEY NOT NULL,
  name VARCHAR(20) NOT NULL
);

CREATE TABLE domain_category (
  id INTEGER PRIMARY KEY NOT NULL,
  name VARCHAR(32) NOT NULL,
  part_of_speech_id CHAR(1) NOT NULL REFERENCES part_of_speech(id)
);

CREATE TABLE word (
  id INTEGER PRIMARY KEY NOT NULL,
  text VARCHAR(80) NOT NULL
);

CREATE TABLE synset (
  id INTEGER PRIMARY KEY NOT NULL,
  part_of_speech_id CHAR(1) NOT NULL REFERENCES part_of_speech(id),
  domain_category_id INTEGER NOT NULL REFERENCES domain_category(id)
);

CREATE TABLE sense (
  id INTEGER PRIMARY KEY NOT NULL,
  word_id INTEGER NOT NULL REFERENCES word(id),
  synset_id INTEGER NOT NULL REFERENCES synset(id),
  sense_sort_order INTEGER DEFAULT 0
);

CREATE TABLE morphological_form (
  id INTEGER PRIMARY KEY NOT NULL,
  text VARCHAR(70) NOT NULL
);

CREATE TABLE word_morphology (
  word_id INTEGER NOT NULL REFERENCES word(id),
  part_of_speech_id CHAR(1) NOT NULL REFERENCES part_of_speech(id),
  morphological_form_id INTEGER NOT NULL REFERENCES morphological_form(id)
);

BEGIN;
INSERT INTO part_of_speech SELECT posid, pos FROM source.poses;
INSERT INTO domain_category SELECT domainid, domainname, posid FROM source.domains;
INSERT INTO word SELECT wordid, word FROM source.words;
INSERT INTO morphological_form SELECT morphid, morph FROM source.morphs;
INSERT INTO synset SELECT synsetid, posid, domainid FROM source.synsets;
INSERT INTO sense SELECT senseid, wordid, synsetid, sensenum FROM source.senses;
INSERT INTO word_morphology SELECT DISTINCT wordid, posid, morphid FROM source.lexes_morphs;
COMMIT;

CREATE INDEX idx_word_text           ON word(text);
CREATE INDEX idx_sense_word_id       ON sense(word_id);
CREATE INDEX idx_sense_synset_id     ON sense(synset_id);
CREATE INDEX idx_word_morph_word_pos ON word_morphology(word_id, part_of_speech_id);
CREATE INDEX idx_synset_domain       ON synset(domain_category_id);
CREATE INDEX idx_sense_word_order    ON sense(word_id, sense_sort_order);
