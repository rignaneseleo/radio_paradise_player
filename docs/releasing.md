# Releasing

## Signing key

Every release must use the same key, or Android refuses to update the installed app. Make one once and keep a
copy somewhere safe. It must never be committed.

```sh
keytool -genkeypair -v -keystore android/release.jks -alias release -keyalg RSA -keysize 4096 -validity 10000
```

To sign local builds, create `android/key.properties` (git-ignored, like the keystore):

```properties
storeFile=release.jks
storePassword=...
keyAlias=release
keyPassword=...
```

To sign releases on GitHub, add these repository secrets under Settings > Secrets and variables > Actions:

| Secret | Value |
| --- | --- |
| `KEYSTORE_BASE64` | `base64 -w0 android/release.jks` (macOS: `base64 -i android/release.jks`) |
| `KEYSTORE_PASSWORD` | Keystore password |
| `KEY_ALIAS` | Key alias |
| `KEY_PASSWORD` | Key password |

## Publish a version

1. Set `version` in `pubspec.yaml`. The number after `+` must go up every time.
2. Move the notes in `CHANGELOG.md` under the new version.
3. Commit, then tag and push: `git tag v1.2.0 && git push origin v1.2.0`.

The Release workflow runs the checks, builds a signed APK and creates a GitHub release with it. It stops if a
secret is missing or the tag does not match `pubspec.yaml`.

## Google Play

Play takes an app bundle instead of an APK, signed with the same key:

```sh
flutter build appbundle --release --target-platform android-arm64,android-x64
```
