# Lexicor workspace

Monorepo for [Lexicor](packages/lexicor), the offline Open English WordNet library for Dart, and
its edition (data) packages.

| Package                                           | Contents                                                                                                   | Size    |
|---------------------------------------------------|------------------------------------------------------------------------------------------------------------|---------|
| [`lexicor`](packages/lexicor)                     | The library. Code only, no data.                                                                           | —       |
| [`lexicor_lite`](packages/lexicor_lite)           | Parts of speech and morphology                                                                             | 2.9 MB  |
| [`lexicor_essential`](packages/lexicor_essential) | + concepts (synsets), domains, synonyms                                                                    | 19.5 MB |
| [`lexicor_standard`](packages/lexicor_standard)   | + relations, definitions, usage examples                                                                   | 37.7 MB |
| [`lexicor_complete`](packages/lexicor_complete)   | + pronunciations, capitalisation, sense keys and frequencies, ILI/Wikidata links, verb frames, usage notes | 56.0 MB |

Apps depend on `lexicor` plus one edition package. See the
[`lexicor` README](packages/lexicor/README.md) for the API.

## Development

This is a [pub workspace](https://dart.dev/tools/pub/workspaces) managed with
[melos](https://melos.invertase.dev/); run commands from the repository root.

```bash
dart pub get
melos run analyze
melos run test
```

### Building the databases

The edition databases are built from an Open English WordNet SQLite release
([x-englishwordnet/sqlite](https://github.com/x-englishwordnet/sqlite)). Download the
ready-to-use `.sqlite.zip`, unzip it into `tool/db/` (gitignored), then:

```bash
melos run build            # all four editions
melos run build:lite       # or one: build:essential, build:standard, build:complete
```

The scripts point at `tool/db/oewn-plus-2026-sqlite-3.0.1.sqlite`. Each build writes into its
package's `lib/assets/` folder, via a temporary file so a failed build never replaces a working
database. Builds record the edition, source file and schema version in a `lexicor_metadata`
table, which `Lexicor.edition` and `Lexicor.dataSource` read back.

Editions are assembled from SQL layers in [`tool/sql/`](tool/sql):

| Edition   | Layers                                                                 |
|-----------|------------------------------------------------------------------------|
| lite      | `lite.sql`                                                             |
| essential | `essential.sql`                                                        |
| standard  | `essential.sql` + `relations.sql` + `definitions.sql`                  |
| complete  | `essential.sql` + `relations.sql` + `definitions.sql` + `complete.sql` |

`tool/sql/oewn.sql` documents the upstream schema the layers read from.

### Moving to a new OEWN release

1. Unzip the new release into `tool/db/` and update the path in the `melos` scripts in
   `pubspec.yaml`.
2. Compare its `relations`, `domains` and `poses` tables with the current source: `RelationType`,
   `DomainCategory` and `SpeechPart` map to those IDs, so a renumbering would silently mislabel
   results.
3. Run `melos run build` and `melos run test`.
4. If the Lexicor schema changes in a way the library must detect, bump `schemaVersion` in
   `tool/build_database.dart` and `Lexicor.supportedSchemaVersion` together.

Prefer the **plus** releases: the 2026 base release drops named entities (people, places, Latin
taxonomy) and all instance relations.

## License

The code is MIT licensed ([LICENSE](LICENSE)). The databases are derived from the
[Open English WordNet](https://en-word.net/) and licensed
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); each edition package's LICENSE
carries the attribution notice.
