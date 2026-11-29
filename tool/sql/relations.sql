-- relations.sql — layer 2 (standard and complete editions).
-- Semantic (synset-to-synset) and lexical (sense-to-sense) relations, used by
-- related() and traverse().

CREATE TABLE relationship_type (
  id INTEGER PRIMARY KEY NOT NULL,
  name VARCHAR(50) NOT NULL,
  is_recursive BOOLEAN NOT NULL DEFAULT 0
);

-- WITHOUT ROWID: the primary key is the only index these junction tables need.
CREATE TABLE semantic_relationship (
  source_synset_id INTEGER NOT NULL,
  target_synset_id INTEGER NOT NULL,
  relationship_type_id INTEGER NOT NULL,
  PRIMARY KEY (source_synset_id, target_synset_id, relationship_type_id)
) WITHOUT ROWID;

CREATE TABLE lexical_relationship (
  source_sense_id INTEGER NOT NULL,
  target_sense_id INTEGER NOT NULL,
  relationship_type_id INTEGER NOT NULL,
  PRIMARY KEY (source_sense_id, target_sense_id, relationship_type_id)
) WITHOUT ROWID;

BEGIN;
INSERT INTO relationship_type SELECT relationid, relation, recurses FROM source.relations;

INSERT OR IGNORE INTO semantic_relationship
  SELECT DISTINCT synset1id, synset2id, relationid FROM source.semrelations;

INSERT OR IGNORE INTO lexical_relationship
  SELECT DISTINCT s1.senseid, s2.senseid, lr.relationid FROM source.lexrelations lr
  JOIN source.senses s1 ON (lr.word1id = s1.wordid AND lr.synset1id = s1.synsetid)
  JOIN source.senses s2 ON (lr.word2id = s2.wordid AND lr.synset2id = s2.synsetid);
COMMIT;
