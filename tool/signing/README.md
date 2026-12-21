# Built-in signing key

`proxypin-release.jks` is the release key for this fork. It is committed **on purpose and is
public**, so every build is signed with the same key and updates install over each other.

- Alias: `proxypin`. The store and key passwords are the fallback values in
  `.github/workflows/android-release.yml`.
- It is only a fallback: a keystore, password or alias you provide (repository secrets or the
  "Run workflow" boxes) always wins.
- Because it is public, anyone can sign an APK with it. Do not use it for anything that needs
  trust. To use a private key instead, run `tool/android-signing-setup.sh` and the secrets it
  stores will replace this one. Installed apps signed with this key can then not be updated.
