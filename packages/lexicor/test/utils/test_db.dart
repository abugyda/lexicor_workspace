// test/utils/test_db.dart

import 'package:sqlite3/sqlite3.dart';

/// Creates an in-memory database with minimal test data.
///
/// By default it has the standard-edition schema (relations, definitions and
/// a `sample` table), so tests can exercise those code paths without the real
/// databases on disk. Pass [essential] to get the essential-edition schema
/// instead (no relation tables, no `sample` table, no `synset.definition`),
/// or [lite] for the lite schema (`lemma` and `irregular_form` only, derived
/// from the same words). Pass [metadata] to add a `lexicor_metadata` table.
Database createTestDatabase({
  bool withSamples = false,
  bool essential = false,
  bool lite = false,
  Map<String, String>? metadata,
}) {
  final db = sqlite3.openInMemory()
    // 1. Schema
    ..execute('''
      CREATE TABLE part_of_speech (id CHAR(1) PRIMARY KEY, name VARCHAR(20));
      CREATE TABLE domain_category (id INTEGER PRIMARY KEY, name VARCHAR(32), part_of_speech_id CHAR(1));
      CREATE TABLE relationship_type (id INTEGER PRIMARY KEY, name VARCHAR(50), is_recursive BOOLEAN);
      CREATE TABLE word (id INTEGER PRIMARY KEY, text VARCHAR(80));
      CREATE TABLE synset (id INTEGER PRIMARY KEY, part_of_speech_id CHAR(1), domain_category_id INTEGER, definition TEXT);
      CREATE TABLE sense (id INTEGER PRIMARY KEY, word_id INTEGER, synset_id INTEGER, sense_sort_order INTEGER);
      CREATE TABLE morphological_form (id INTEGER PRIMARY KEY, text VARCHAR(70));
      CREATE TABLE word_morphology (word_id INTEGER, part_of_speech_id CHAR(1), morphological_form_id INTEGER);
      CREATE TABLE sample (id INTEGER PRIMARY KEY, synset_id INTEGER, text TEXT);
      CREATE TABLE semantic_relationship (
        source_synset_id INTEGER, target_synset_id INTEGER, relationship_type_id INTEGER,
        PRIMARY KEY (source_synset_id, target_synset_id, relationship_type_id)
      ) WITHOUT ROWID;
      CREATE TABLE lexical_relationship (
        source_sense_id INTEGER, target_sense_id INTEGER, relationship_type_id INTEGER,
        PRIMARY KEY (source_sense_id, target_sense_id, relationship_type_id)
      ) WITHOUT ROWID;
    ''')
    // 2. Lookup data
    ..execute("INSERT INTO part_of_speech VALUES ('n','noun'),('v','verb'),('a','adjective');")
    ..execute(
      "INSERT INTO domain_category VALUES (3,'noun.tops','n'),(29,'verb.body','v'),(0,'adj.all','a');",
    )
    // relation types: hypernym(1, recursive), antonym(30, non-recursive), hyponym(2, recursive)
    ..execute(
      "INSERT INTO relationship_type VALUES (1,'hypernym',1),(2,'hyponym',1),(30,'antonym',0);",
    )
    // 3. Words
    // IDs: run=1, move=2, sprint=3, fast=4, slow=5, locomote=6
    ..execute(
      "INSERT INTO word VALUES (1,'run'),(2,'move'),(3,'sprint'),(4,'fast'),(5,'slow'),(6,'locomote');",
    )
    // 4. Synsets + definitions
    //   run->100, move->101, sprint->102, locomote->103
    ..execute('''
      INSERT INTO synset VALUES
        (100,'v',29,'move fast by using one''s feet'),
        (101,'v',29,'change location; move'),
        (102,'v',29,'run or move very quickly'),
        (103,'v',29,'move from one place to another');
    ''')
    // 5. Senses
    ..execute('INSERT INTO sense VALUES (10,1,100,1),(11,2,101,1),(12,3,102,1),(13,6,103,1);')
    // 6. Semantic relations
    //   run(100) --hypernym--> move(101)
    //   move(101) --hypernym--> locomote(103)
    //   move(101) --hyponym--> run(100)
    ..execute('''
      INSERT INTO semantic_relationship VALUES
        (100,101,1),
        (101,103,1),
        (101,100,2);
    ''')
    // 7. Lexical relations — fast(4)<->slow(5) antonym
    ..execute(
      "INSERT INTO synset VALUES (200,'a',0,'moving quickly'),(201,'a',0,'not moving quickly');",
    )
    ..execute('INSERT INTO sense VALUES (20,4,200,1),(21,5,201,1);')
    ..execute('INSERT INTO lexical_relationship VALUES (20,21,30);')
    // 8. Morphology — 'ran' inflects to 'run'
    ..execute("INSERT INTO morphological_form VALUES (50,'ran');")
    ..execute("INSERT INTO word_morphology VALUES (1,'v',50);")
    // 9. Synonyms — add 'jog' to synset 100 so synonyms returns 2 words
    ..execute("INSERT INTO word VALUES (7,'jog');")
    ..execute('INSERT INTO sense VALUES (14,7,100,2);')
    // 10. Regular-inflection lemmas for suffix-rule morphology.
    //   user(n) box(n) loading(n) bake(v) fly(v) load(v) seed(v) see(v) tall(s, satellite)
    ..execute('''
      INSERT INTO word VALUES
        (8,'user'),(9,'box'),(10,'loading'),(11,'bake'),(12,'fly'),
        (13,'load'),(14,'seed'),(15,'see'),(16,'tall');
    ''')
    ..execute('''
      INSERT INTO synset VALUES
        (300,'n',3,'a person who uses something'),
        (301,'n',3,'a container'),
        (302,'n',3,'the labor of loading something'),
        (303,'v',29,'cook in an oven'),
        (304,'v',29,'travel through the air'),
        (305,'v',29,'fill or place a load on'),
        (306,'v',29,'sow seeds'),
        (307,'v',29,'perceive by sight'),
        (308,'s',0,'above average in size');
    ''')
    ..execute('''
      INSERT INTO sense VALUES
        (30,8,300,1),(31,9,301,1),(32,10,302,1),(33,11,303,1),(34,12,304,1),
        (35,13,305,1),(36,14,306,1),(37,15,307,1),(38,16,308,1);
    ''');

  // 11. Sample sentences (only inserted when testing full-DB paths)
  if (withSamples) {
    db.execute('''
      INSERT INTO sample VALUES
        (1, 100, 'she ran to catch the bus'),
        (2, 100, 'he runs every morning');
    ''');
  }

  if (lite) {
    db.execute('''
      CREATE TABLE lemma (text TEXT PRIMARY KEY NOT NULL, parts TEXT NOT NULL) WITHOUT ROWID;
      INSERT INTO lemma
        SELECT w.text, group_concat(DISTINCT s.part_of_speech_id)
        FROM word w JOIN sense se ON se.word_id = w.id JOIN synset s ON s.id = se.synset_id
        GROUP BY w.text;
      CREATE TABLE irregular_form (form TEXT NOT NULL, part_of_speech_id CHAR(1) NOT NULL,
        lemma TEXT NOT NULL, PRIMARY KEY (form, part_of_speech_id, lemma)) WITHOUT ROWID;
      INSERT INTO irregular_form
        SELECT mf.text, wm.part_of_speech_id, w.text
        FROM morphological_form mf
        JOIN word_morphology wm ON wm.morphological_form_id = mf.id
        JOIN word w ON w.id = wm.word_id;
      DROP TABLE relationship_type;
      DROP TABLE semantic_relationship;
      DROP TABLE lexical_relationship;
      DROP TABLE sample;
      DROP TABLE word_morphology;
      DROP TABLE morphological_form;
      DROP TABLE sense;
      DROP TABLE synset;
      DROP TABLE word;
      DROP TABLE domain_category;
      DROP TABLE part_of_speech;
    ''');
  } else if (essential) {
    db.execute('''
      DROP TABLE relationship_type;
      DROP TABLE semantic_relationship;
      DROP TABLE lexical_relationship;
      DROP TABLE sample;
      ALTER TABLE synset DROP COLUMN definition;
    ''');
  }

  if (metadata != null) {
    db.execute('CREATE TABLE lexicor_metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);');
    for (final MapEntry(:key, :value) in metadata.entries) {
      db.execute('INSERT INTO lexicor_metadata VALUES (?, ?);', [key, value]);
    }
  }

  return db;
}
