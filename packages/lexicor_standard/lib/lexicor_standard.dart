/// The standard edition database for Lexicor.
///
/// This package only ships data. Add it to your dependencies next to
/// `lexicor`, then open it with:
///
/// ```dart
/// final lexicor = await Lexicor.init(edition: DictionaryEdition.standard);
/// ```
library;

/// Path of the database inside this package, relative to its `lib/` folder.
const String lexicorStandardDatabasePath = 'assets/standard.sqlite';

/// Flutter asset key for the database (see the Lexicor README for copying it
/// to a file and passing it as `customPath`).
const String lexicorStandardFlutterAsset = 'packages/lexicor_standard/assets/standard.sqlite';
