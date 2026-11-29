/// The complete edition database for Lexicor.
///
/// This package only ships data. Add it to your dependencies next to
/// `lexicor`, then open it with:
///
/// ```dart
/// final lexicor = await Lexicor.init(edition: DictionaryEdition.complete);
/// ```
library;

/// Path of the database inside this package, relative to its `lib/` folder.
const String lexicorCompleteDatabasePath = 'assets/complete.sqlite';

/// Flutter asset key for the database (see the Lexicor README for copying it
/// to a file and passing it as `customPath`).
const String lexicorCompleteFlutterAsset = 'packages/lexicor_complete/assets/complete.sqlite';
