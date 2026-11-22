# macOS signing & notarization

Gatekeeper blocks unsigned or un-notarized `.dmg` downloads. The cosign /
minisign signatures on release artifacts prove *provenance* (who built it)
but do **not** satisfy Gatekeeper — that requires an Apple **Developer ID
Application** certificate plus notarization by Apple.

## What the release workflow does

`publish-macos` in `.github/workflows/release.yml` builds
`quickgui-<ver>-macos-<arch>.dmg` with fastforge + appdmg, then runs an
optional **Codesign & notarize** step. The step is a no-op unless the
Apple secrets below are configured, so releases keep working before the
account exists — the resulting dmg simply shows the "unidentified
developer" Gatekeeper prompt.

## Required Apple Developer Program membership

1. Enroll at <https://developer.apple.com/programs/> (US$99/yr).
2. Create a **Developer ID Application** certificate:
   - Xcode → Settings → Accounts → Manage Certificates → "+" →
     *Developer ID Application*, or
   - developer.apple.com → Certificates → "+" → *Developer ID Application*.
3. Export the cert+key as `.p12`, base64-encode it:
   `base64 -i cert.p12 | pbcopy`.
4. Create an **App Store Connect API key** (Users and Access → Integrations
   → App Store Connect API → Team Keys) with the *Developer* role —
   `notarytool` uses this, no Apple-ID app password needed.

## GitHub secrets to configure

| Secret | Value |
|---|---|
| `APPLE_CERT_P12` | base64 of the `.p12` (cert + private key) |
| `APPLE_CERT_PASSWORD` | `.p12` export password |
| `APPLE_API_KEY` | contents of `AuthKey_<KEYID>.p8` |
| `APPLE_API_KEY_ID` | the key id (e.g. `ABC123DEFG`) |
| `APPLE_API_ISSUER` | issuer UUID from App Store Connect |

## What the step does (when secrets exist)

1. Mounts the dmg, locates `quickgui.app`.
2. Imports the cert into a temp keychain, finds the
   *Developer ID Application* identity.
3. `codesign --deep --options runtime --timestamp` the app and verifies.
4. Detaches, `xcrun notarytool submit --wait` the dmg, `stapler staple`.
5. `spctl --assess` sanity-checks the signature.

## Local verification

```sh
codesign -dv --verbose=4 "/Applications/Quickgui.app"
spctl --assess --type execute -vv "/Applications/Quickgui.app"
xcrun stapler validate "/Applications/Quickgui.app"
```

A stapled, notarized app shows `source=Notarized Developer ID` from `spctl`.
