#!/usr/bin/env bash
# Verifies the Android release signing configuration BEFORE anything is built.
#
# Reads the configuration from the environment (in CI these come from repository
# secrets/variables, see .github/workflows/android-release.yml):
#   ANDROID_KEYSTORE_BASE64    base64 of the release keystore (.jks)            [secret]
#   ANDROID_KEYSTORE_PASSWORD  keystore password                                [secret]
#   ANDROID_KEY_ALIAS          key alias inside the keystore                    [secret]
#   ANDROID_KEY_PASSWORD       password of that key                             [secret]
#   EXPECTED_SHA256            fingerprint saved earlier (ANDROID_KEY_SHA256)   [variable, optional]
#   ACCEPT_NEW_KEY             "true" to allow a fingerprint that differs from EXPECTED_SHA256
#
# Writes a report to $GITHUB_STEP_SUMMARY (or stdout) and exits non-zero when the
# configuration is missing, wrong, expired or looks like a debug/test key.
# Secret values are never printed. Run it locally the same way to test a keystore.

set -uo pipefail

OUT="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
FAILED=0
WARNED=0
ROWS=""
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

row() { ROWS+="| $1 | $2 | $3 |"$'\n'; }
ok() { row "$1" "✅" "$2"; }
bad() { row "$1" "❌" "$2"; FAILED=1; annotate error "$1: $2"; }
warn() { row "$1" "⚠️" "$2"; WARNED=1; annotate warning "$1: $2"; }
info() { row "$1" "ℹ️" "$2"; }
annotate() { [ -n "${GITHUB_ACTIONS:-}" ] && echo "::$1 title=Android signing::$2" >&2 || true; }

# keytool prints noise like "Picked up JAVA_TOOL_OPTIONS" on stderr; drop it.
clean() { grep -v -e '^Picked up ' -e 'proprietary format' -e '^Warning:$' -e '^$' || true; }

guide() {
  cat >> "$OUT" <<'EOF'

### How to set up the official release key

Do this once on your own computer (never generate or paste the key in a public place):

1. Create the key and upload the settings to this repository:
   ```
   ./tool/android-signing-setup.sh
   ```
   It asks for the alias, your name/organisation and the passwords, creates the keystore
   and stores everything with `gh secret set` / `gh variable set`.
2. Keep a **backup** of the generated `.jks` file and its passwords. If you lose them you
   can never publish an update that installs over the existing app.
3. Run this workflow again (Actions → Android Release → Run workflow → tick
   "Only check the signing configuration") to confirm everything is correct.

Already have a release keystore? Add these under Settings → Secrets and variables → Actions:

| Name | Kind | Value |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | secret | `base64 < your.jks \| tr -d '\n'` |
| `ANDROID_KEYSTORE_PASSWORD` | secret | keystore password |
| `ANDROID_KEY_ALIAS` | secret | key alias |
| `ANDROID_KEY_PASSWORD` | secret | key password (often the same as the keystore password) |
| `ANDROID_KEY_SHA256` | variable (optional) | SHA-256 fingerprint, detects accidental key changes |

Each of these can also be typed into the matching box of "Run workflow" for one run (it overrides the saved value). Inputs are visible to anyone who can see the repository, only the secrets are private.
EOF
}

finish() {
  {
    echo "## Android signing configuration"
    echo
    echo "| Setting | Status | Detail |"
    echo "| --- | --- | --- |"
    printf '%s' "$ROWS"
    echo
  } > "$WORK/report.md"
  # Report first, then (when needed) the setup guide
  cat "$WORK/report.md" >> "$OUT"
  if [ "$FAILED" -ne 0 ]; then
    echo "**Result: not ready. Fix the items marked ❌ and run the workflow again.**" >> "$OUT"
    [ "${NEEDS_GUIDE:-0}" = "1" ] && guide
    exit 1
  fi
  if [ "$WARNED" -ne 0 ]; then
    echo "**Result: ready, with warnings.**" >> "$OUT"
  else
    echo "**Result: ready.**" >> "$OUT"
  fi
  exit 0
}

# ---------------------------------------------------------------- built-in key
# No keystore given (secret or Run workflow box): fall back to the key stored in the repository.
DEFAULT_KEYSTORE="tool/signing/proxypin-release.jks"
if [ -z "${ANDROID_KEYSTORE_BASE64:-}" ] && [ -f "$DEFAULT_KEYSTORE" ]; then
  ANDROID_KEYSTORE_BASE64="$(base64 < "$DEFAULT_KEYSTORE" | tr -d '\n')"
  info "Keystore source" "no keystore secret or input, using the built-in key \`$DEFAULT_KEYSTORE\`"
fi

# ---------------------------------------------------------------- required settings
missing=()
for name in ANDROID_KEYSTORE_BASE64 ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD; do
  if [ -z "${!name:-}" ]; then
    missing+=("$name")
    bad "\`$name\`" "not set"
  else
    ok "\`$name\`" "set"
  fi
done
if [ "${#missing[@]}" -gt 0 ]; then
  NEEDS_GUIDE=1
  finish
fi

# ---------------------------------------------------------------- keystore file
KS="$WORK/release.jks"
if ! { printf '%s' "$ANDROID_KEYSTORE_BASE64" | tr -d '[:space:]' | base64 -d > "$KS" 2>/dev/null || printf '%s' "$ANDROID_KEYSTORE_BASE64" | tr -d '[:space:]' | base64 -D > "$KS" 2>/dev/null; } || [ ! -s "$KS" ]; then
  bad "Keystore file" "\`ANDROID_KEYSTORE_BASE64\` is not valid base64 (create it with \`base64 < your.jks \\| tr -d '\\n'\`)"
  finish
fi

export KS_STORE_PASS="$ANDROID_KEYSTORE_PASSWORD"
export KS_KEY_PASS="$ANDROID_KEY_PASSWORD"

if ! LIST="$(keytool -list -keystore "$KS" -storepass:env KS_STORE_PASS 2>&1)"; then
  bad "Keystore file" "cannot be opened: wrong \`ANDROID_KEYSTORE_PASSWORD\` or not a keystore"
  finish
fi
ok "Keystore file" "opens with the keystore password"

# ---------------------------------------------------------------- alias
if ! DETAIL="$(keytool -list -v -keystore "$KS" -storepass:env KS_STORE_PASS -alias "$ANDROID_KEY_ALIAS" 2>&1)"; then
  aliases="$(printf '%s\n' "$LIST" | clean | awk -F', ' '/PrivateKeyEntry/{print $1}' | paste -sd, - | sed 's/,/, /g')"
  bad "Key alias" "\`$ANDROID_KEY_ALIAS\` not found. Aliases in this keystore: ${aliases:-none}"
  finish
fi
DETAIL="$(printf '%s\n' "$DETAIL" | clean)"
if ! printf '%s\n' "$DETAIL" | grep -q 'Entry type: PrivateKeyEntry'; then
  bad "Key alias" "\`$ANDROID_KEY_ALIAS\` is not a private key entry"
  finish
fi
ok "Key alias" "\`$ANDROID_KEY_ALIAS\` exists"

# ---------------------------------------------------------------- key password
if keytool -importkeystore -srckeystore "$KS" -srcstorepass:env KS_STORE_PASS -srcalias "$ANDROID_KEY_ALIAS" \
    -srckeypass:env KS_KEY_PASS -destkeystore "$WORK/check.p12" -deststoretype PKCS12 \
    -deststorepass:env KS_STORE_PASS -destkeypass:env KS_KEY_PASS -noprompt > /dev/null 2>&1; then
  ok "Key password" "unlocks the key"
else
  bad "Key password" "\`ANDROID_KEY_PASSWORD\` does not unlock \`$ANDROID_KEY_ALIAS\`"
  finish
fi

# ---------------------------------------------------------------- certificate details
OWNER="$(printf '%s\n' "$DETAIL" | sed -n 's/^Owner: //p' | head -n 1)"
VALID="$(printf '%s\n' "$DETAIL" | sed -n 's/^Valid from: //p' | head -n 1)"
UNTIL="${VALID##*until: }"
SHA256="$(printf '%s\n' "$DETAIL" | sed -n 's/^[[:space:]]*SHA256: //p' | head -n 1)"
SIGALG="$(printf '%s\n' "$DETAIL" | sed -n 's/^Signature algorithm name: //p' | head -n 1)"
KEYALG="$(printf '%s\n' "$DETAIL" | sed -n 's/^Subject Public Key Algorithm: //p' | head -n 1)"

if printf '%s' "$OWNER" | grep -qiE 'Android Debug|ProxyPin CI|CN=test'; then
  bad "Certificate" "looks like a debug/test key (\`$OWNER\`). Use an official release key"
else
  ok "Certificate" "\`$OWNER\`"
fi
if printf '%s' "$OWNER" | grep -q 'CN=Unknown'; then
  warn "Certificate owner" "name fields were left as Unknown, consider a key with your real name/organisation"
fi

info "Algorithm" "${KEYALG:-unknown}, ${SIGALG:-unknown}"

if UNTIL_EPOCH="$(date -d "$UNTIL" +%s 2>/dev/null)"; then
  NOW="$(date +%s)"
  if [ "$UNTIL_EPOCH" -le "$NOW" ]; then
    bad "Validity" "expired on $UNTIL"
  elif [ "$UNTIL_EPOCH" -le $((NOW + 365 * 86400)) ]; then
    warn "Validity" "expires within a year ($UNTIL)"
  else
    ok "Validity" "until $UNTIL"
  fi
else
  info "Validity" "${VALID:-unknown}"
fi

# ---------------------------------------------------------------- fingerprint vs previous configuration
NORM() { printf '%s' "$1" | tr -d ': ' | tr '[:lower:]' '[:upper:]'; }
if [ -z "$SHA256" ]; then
  warn "Fingerprint" "could not read the SHA-256 fingerprint"
elif [ -n "${EXPECTED_SHA256:-}" ]; then
  if [ "$(NORM "$SHA256")" = "$(NORM "$EXPECTED_SHA256")" ]; then
    ok "Fingerprint" "matches the saved \`ANDROID_KEY_SHA256\` (\`$SHA256\`)"
  elif [ "${ACCEPT_NEW_KEY:-false}" = "true" ]; then
    warn "Fingerprint" "differs from the saved \`ANDROID_KEY_SHA256\`, accepted. Update the variable to \`$SHA256\`. Installed apps signed with the old key cannot be updated"
  else
    bad "Fingerprint" "\`$SHA256\` differs from the saved \`ANDROID_KEY_SHA256\` (\`$EXPECTED_SHA256\`). A different key means installed apps cannot update. If this is intended, run with \"Accept a different signing key\" and update the variable"
  fi
else
  info "Fingerprint" "\`$SHA256\`. Save it to detect accidental key changes: \`gh variable set ANDROID_KEY_SHA256 --body '$SHA256'\`"
fi

finish
