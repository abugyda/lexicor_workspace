// Builds Lexicor's edition databases from an Open English WordNet SQLite file
// (https://github.com/x-englishwordnet/sqlite).
//
// Usage (from the workspace root):
//   dart run tool/build_database.dart <oewn.sqlite> [--edition lite|essential|standard|complete|all]
//                                                   [--out-dir <dir>]
//
// Each edition is built from SQL layers in tool/sql/:
//   lite      = lite.sql                                         -> packages/lexicor_lite
//   essential = essential.sql                                    -> packages/lexicor_essential
//   standard  = essential + relations + definitions              -> packages/lexicor_standard
//   complete  = essential + relations + definitions + complete   -> packages/lexicor_complete
//
// Without --out-dir, databases are written into the packages' lib/assets/.
// Each build goes to a temporary file first, so a failed build never
// replaces a working database.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// Bump when Lexicor's own schema changes in a way the library must detect.
const schemaVersion = '1';

final class Edition {
  const new(this.name, this.package, this.layers);

  final String name;
  final String package;
  final List<String> layers;

  String get fileName => '$name.sqlite';
}

const editions = [
  Edition('lite', 'lexicor_lite', ['lite.sql']),
  Edition('essential', 'lexicor_essential', ['essential.sql']),
  Edition('standard', 'lexicor_standard', ['essential.sql', 'relations.sql', 'definitions.sql']),
  Edition('complete', 'lexicor_complete', [
    'essential.sql',
    'relations.sql',
    'definitions.sql',
    'complete.sql',
  ]),
];

void main(List<String> args) {
  final positional = <String>[];
  var editionArg = 'all';
  String? outDir;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--edition':
        editionArg = args[++i];
      case '--out-dir':
        outDir = args[++i];
      default:
        positional.add(args[i]);
    }
  }

  if (positional.length != 1) {
    stderr.writeln(
      'Usage: dart run tool/build_database.dart <oewn.sqlite> '
      '[--edition lite|essential|standard|complete|all] [--out-dir <dir>]',
    );
    exit(64);
  }

  final sourcePath = p.absolute(positional.single);
  if (!File(sourcePath).existsSync()) {
    stderr.writeln('Error: source database not found at $sourcePath');
    exit(66);
  }

  final selected = editionArg == 'all'
      ? editions
      : editions.where((edition) => edition.name == editionArg).toList();
  if (selected.isEmpty) {
    stderr.writeln(
      'Error: unknown edition "$editionArg" (lite, essential, standard, complete, all).',
    );
    exit(64);
  }

  final root = Directory.current.path;
  for (final edition in selected) {
    final target = outDir == null
        ? p.join(root, 'packages', edition.package, 'lib', 'assets', edition.fileName)
        : p.join(outDir, edition.fileName);
    _build(
      edition: edition,
      sourcePath: sourcePath,
      sqlDir: p.join(root, 'tool', 'sql'),
      target: target,
    );
  }
}

void _build({
  required Edition edition,
  required String sourcePath,
  required String sqlDir,
  required String target,
}) {
  final temp = '$target.building';
  final sourceLabel = p.basenameWithoutExtension(sourcePath);

  stdout
    ..writeln('\n--- Lexicor ${edition.name} edition ---')
    ..writeln('Source : $sourcePath')
    ..writeln('Layers : ${edition.layers.join(' + ')}')
    ..writeln('Target : $target');

  Directory(p.dirname(target)).createSync(recursive: true);
  if (File(temp).existsSync()) File(temp).deleteSync();

  final stopwatch = Stopwatch()..start();
  final db = sqlite3.open(temp);
  try {
    db.execute('ATTACH DATABASE ? AS source;', [sourcePath]);
    for (final layer in edition.layers) {
      db.execute(File(p.join(sqlDir, layer)).readAsStringSync());
    }
    db
      ..execute('DETACH DATABASE source;')
      ..execute(
        'CREATE TABLE lexicor_metadata (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL);',
      );
    final insert = db.prepare('INSERT INTO lexicor_metadata (key, value) VALUES (?, ?);');
    for (final entry in {
      'edition': edition.name,
      'source': sourceLabel,
      'schema_version': schemaVersion,
    }.entries) {
      insert.execute([entry.key, entry.value]);
    }
    insert.close();

    db
      ..execute('ANALYZE;')
      ..execute('VACUUM;')
      ..execute('PRAGMA journal_mode = DELETE;');
  } on Object catch (error) {
    db.close();
    if (File(temp).existsSync()) File(temp).deleteSync();
    stderr.writeln('Error building ${edition.name}: $error');
    exit(1);
  }
  db.close();

  _replace(temp, target);
  final size = File(target).lengthSync() / 1024 / 1024;
  stdout.writeln(
    'Done: ${p.basename(target)} ${size.toStringAsFixed(1)} MB '
    'in ${(stopwatch.elapsedMilliseconds / 1000).toStringAsFixed(1)}s',
  );
}

/// Moves [temp] over [target]. On Windows, antivirus or IDE indexers often hold
/// a just-written file open for a moment, so retry briefly before giving up.
void _replace(String temp, String target) {
  for (var attempt = 1; ; attempt++) {
    try {
      if (File(target).existsSync()) File(target).deleteSync();
      File(temp).renameSync(target);
      return;
    } on FileSystemException {
      if (attempt == 20) rethrow;
      sleep(const Duration(milliseconds: 250));
    }
  }
}
