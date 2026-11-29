/// The essential edition database for Lexicor.
///
/// This package only ships data. Add it to your dependencies next to
/// `lexicor`, then open it with:
///
/// ```dart
/// final lexicor = await Lexicor.init(edition: DictionaryEdition.essential);
/// ```
library;

/// Path of the database inside this package, relative to its `lib/` folder.
const String lexicorEssentialDatabasePath = 'assets/essential.sqlite';

/// Flutter asset key for the database (see the Lexicor README for copying it
/// to a file and passing it as `customPath`).
const String lexicorEssentialFlutterAsset = 'packages/lexicor_essential/assets/essential.sqlite';
