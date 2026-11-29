import 'dart:convert';
import 'dart:io';

import 'package:lexicor/src/core/asset_locator.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('asset_locator_test'));
  tearDown(() => temp.deleteSync(recursive: true));

  /// Lays out `<temp>/pkg/lib/assets/<asset>` and a package config in
  /// `<temp>/project/.dart_tool/` that points `fake_edition` at it.
  Directory project({String asset = 'data.sqlite'}) {
    File('${temp.path}/pkg/lib/assets/$asset').createSync(recursive: true);
    final project = Directory('${temp.path}/project/lib/src')..createSync(recursive: true);
    File('${temp.path}/project/.dart_tool/package_config.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'configVersion': 2,
          'packages': [
            {'name': 'fake_edition', 'rootUri': '../../pkg', 'packageUri': 'lib/'},
          ],
        }),
      );
    return project;
  }

  test('finds an asset through the nearest package_config.json', () {
    final locator = AssetLocator(searchRoots: [project()]);

    final path = locator.locate('fake_edition', 'data.sqlite');

    expect(path, isNotNull);
    expect(File(path!).existsSync(), isTrue);
  });

  test('returns null for a missing asset or package', () {
    final locator = AssetLocator(searchRoots: [project()]);

    expect(locator.locate('fake_edition', 'other.sqlite'), isNull);
    expect(locator.locate('unknown_package', 'data.sqlite'), isNull);
  });

  test('ignores a malformed package_config.json', () {
    final root = Directory('${temp.path}/broken')..createSync();
    File('${root.path}/.dart_tool/package_config.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{not json');

    expect(AssetLocator(searchRoots: [root]).locate('fake_edition', 'data.sqlite'), isNull);
  });
}
