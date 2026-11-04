# Ranga

A payments-first personal finance app for Rwanda, built with Flutter for Android first.

Ranga is a separate codebase. Menya/Montra is a working example to learn from, so nothing here depends on it or copies from it.

- [Product requirements](docs/RANGA-PRD.md)
- [MVP implementation plan](docs/RANGA-MVP-IMPLEMENTATION-PLAN.md)

## Development

Requires Flutter 3.47.8 and Java 17.

```bash
flutter pub get
```

```bash
flutter analyze
```

```bash
flutter test
```

```bash
flutter run
```

The encryption tests need a connected Android device, because they use the real SQLCipher build and Android Keystore.

**Warning:** when `flutter test` finishes on a device, it uninstalls `tech.corecrest.ranga` as well as the test app, which deletes that app's data. Never run these tests on a device with a Ranga install you need to keep.

```bash
flutter test integration_test -d <device-id>
```

## Project layout

| Path | Holds |
|---|---|
| `lib/data/database/` | The encrypted database, its key, and the schema migrations |
| `lib/ledger/` | The accounting rules: posting, balances, and corrections |
| `lib/accounts/` | The account screens |
| `lib/transactions/` | Adding transactions, transfers, corrections, and Activities |
| `lib/widgets/` | Form fields shared across screens |
| `lib/theme/` | Colors, spacing, and the Material theme |
| `lib/app/` | App startup |
| `integration_test/` | Tests that need a real device |

The design behind these is in the [data model](docs/RANGA-DATA-MODEL.md).

## Continuous integration

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) checks formatting, runs the analyzer, and runs the tests on every push to `main` and every pull request.

## Releases

Pushing a version tag runs those checks, builds a signed APK and app bundle, and creates a GitHub release with generated notes.

1. Update `version` in `pubspec.yaml`, and raise the build number after the `+`. Android refuses to install a lower build number over a higher one, so it must only ever go up.
2. Commit the change to `main`.
3. Tag that commit and push the tag. The tag must match the version, so `0.2.0+2` is tagged `v0.2.0`:

```bash
git tag v0.2.0
```

```bash
git push origin v0.2.0
```

A version with a suffix, such as `0.2.0-beta.1`, is published as a pre-release.

### Signing key

Release builds fail without a signing key instead of falling back to the debug key, because users can't upgrade from a debug-signed build to a properly signed one.

Add these repository secrets under **Settings > Secrets and variables > Actions**:

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | The keystore file, base64-encoded |
| `ANDROID_KEYSTORE_PASSWORD` | The keystore password |
| `ANDROID_KEY_ALIAS` | The key alias |
| `ANDROID_KEY_PASSWORD` | The key password |

Keep a backup of the keystore outside this repository. If it's lost, existing installs can't be upgraded with a new one. Never commit it or `android/key.properties`.

To build a release locally, create `android/key.properties`:

```properties
storeFile=release.jks
storePassword=...
keyAlias=...
keyPassword=...
```

`storeFile` is relative to `android/app`.
