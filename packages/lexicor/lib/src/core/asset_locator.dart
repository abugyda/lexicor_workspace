import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

/// Finds files under `lib/assets/` of a package (for example `lexicor_standard`)
/// on disk.
///
/// 1. `Isolate.resolvePackageUriSync` handles JIT runs (`dart run`,
///    `dart test`), where the isolate knows its package config.
/// 2. AOT snapshots (`dart compile aot-snapshot`, analyzer plugins) have no
///    package config, so that returns `null`. In that case the nearest
///    `.dart_tool/package_config.json` above each of [searchRoots] is read
///    instead. By default those are the running script's directory and the
///    working directory.
final class AssetLocator({
  /// Directories to search upward from for a package config, or `null` for
  /// the defaults.
  final List<Directory>? searchRoots,
}) {
  /// Creates a locator that searches from [searchRoots].
  this;

  /// Returns the path of `lib/assets/<assetName>` in [package], or `null` when
  /// it can't be found (for example in a Flutter app, where assets must be
  /// copied and passed as `customPath`).
  String? locate(String package, String assetName) {
    final viaIsolate = _resolvedByIsolate(package, assetName);
    if (viaIsolate != null) return viaIsolate;

    for (final root in searchRoots ?? _defaultSearchRoots()) {
      final found = _resolvedByPackageConfig(root.absolute, package, assetName);
      if (found != null) return found;
    }
    return null;
  }

  static List<Directory> _defaultSearchRoots() => [
    if (Platform.script.scheme == 'file') File.fromUri(Platform.script).parent,
    Directory.current,
  ];

  static String? _resolvedByIsolate(String package, String assetName) {
    try {
      final uri = Isolate.resolvePackageUriSync(Uri.parse('package:$package/assets/$assetName'));
      if (uri == null || uri.scheme != 'file') return null;
      final path = uri.toFilePath();
      return File(path).existsSync() ? path : null;
    } on Object {
      // Not supported in this runtime (e.g. some AOT configurations).
      return null;
    }
  }

  static String? _resolvedByPackageConfig(Directory start, String package, String assetName) {
    Directory? directory = start;
    while (directory != null) {
      final config = File(
        '${directory.path}${Platform.pathSeparator}.dart_tool'
        '${Platform.pathSeparator}package_config.json',
      );
      if (config.existsSync()) {
        final asset = _assetFromConfig(config, package, assetName);
        if (asset != null) return asset;
      }
      final parent = directory.parent;
      directory = parent.path == directory.path ? null : parent;
    }
    return null;
  }

  static String? _assetFromConfig(File config, String packageName, String assetName) {
    try {
      final json = jsonDecode(config.readAsStringSync());
      if (json is! Map || json['packages'] is! List) return null;
      for (final package in json['packages'] as List) {
        if (package is! Map || package['name'] != packageName) continue;
        // rootUri is relative to the config file; both URIs need a trailing
        // slash so resolve() appends instead of replacing the last segment.
        final root = config.parent.uri.resolve(_dir(package['rootUri'] as String));
        final lib = root.resolve(_dir((package['packageUri'] as String?) ?? 'lib/'));
        final asset = File.fromUri(lib.resolve('assets/$assetName'));
        return asset.existsSync() ? asset.path : null;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static String _dir(String uri) => uri.endsWith('/') ? uri : '$uri/';
}
