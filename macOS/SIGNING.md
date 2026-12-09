# Stable macOS permission identity

Local builds use the existing **Isola Signing** code-signing certificate instead of
an ad-hoc signature. No Apple Developer ID or paid membership is required for this
local signing setup. Windows has no macOS TCC identity and is unchanged.

## Why permissions were being lost

`codesign --sign -` creates an ad-hoc signature. Isola's installed ad-hoc build has
a designated requirement tied to its code-directory hash, which changes when the
signed app changes. Its bundle identifier alone is not a stable permission identity.

A certificate-signed build uses its bundle identifier and signing certificate in
its designated requirement. Keep both unchanged across updates. Do not recreate
the certificate, even with the same name, or fall back to ad-hoc signing.

See Apple's [code signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)
and [self-signed identities](https://developer.apple.com/library/archive/technotes/tn2206/_index.html).

## Build locally

From the repository root:

```sh
macOS/build_app.sh
```

The script resolves the exact certificate name `Isola Signing` from valid
code-signing identities in the keychain. To select another existing identity,
provide its exact name or SHA-1 fingerprint:

```sh
SIGNING_IDENTITY='Isola Signing' macOS/build_app.sh
```

Missing or ambiguous identities stop the build before it changes build output.
The same resolved identity signs the app and its bundled native adapter code.
The completed bundle is checked with `codesign --verify --deep --strict`.

Keep the certificate and its private key securely backed up outside the repository.
Do not commit or distribute the private key. Import that same identity if building
on another Mac; generating another certificate does not preserve the identity.

## Migrate and verify

Switching from the old ad-hoc build to certificate signing changes the identity.
Install the certificate-signed app at `/Applications/Isola.app`, then quit/reopen
and grant any permissions macOS requests again. Existing ad-hoc grants cannot be
assumed to transfer. If a stale Privacy & Security entry remains, remove/re-add
Isola there yourself. Do not edit the TCC database or disable macOS protections.

After granting access, test the affected feature, install a later build signed
with the same certificate, and test again. Stable signing identity is necessary;
actual permission retention across an installed update still needs this live test.

```sh
codesign --display --requirements - /Applications/Isola.app
codesign --verify --deep --strict /Applications/Isola.app
```

The requirement should contain the bundle identifier and certificate, not only
`cdhash`. Compare requirements between builds when investigating lost access.

## CI and distribution

Hosted CI currently explicitly uses `SIGNING_IDENTITY=-`. Those artifacts are
still ad-hoc and do not gain permission continuity from the local change.
Release signing requires securely importing the same persistent identity into a
protected CI keychain and selecting it for every release. Never generate a new
certificate per CI run or expose its private key to pull-request builds.

Self-signing does not provide Developer ID trust or Apple notarization, and it
does not remove Gatekeeper warnings. Do not use an identifier-only custom
requirement to let unrelated code inherit Isola's permissions.
