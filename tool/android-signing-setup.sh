#!/usr/bin/env bash
# Creates the OFFICIAL Android release key for this app and stores the signing
# configuration in the GitHub repository, so the Android Release workflow can sign
# APKs with it. Run it once on your own computer:
#
#   ./tool/android-signing-setup.sh
#
# It asks for everything the key needs (alias, who the key belongs to, validity,
# passwords), creates the keystore, then uploads these with the GitHub CLI (`gh`):
#   secrets:   ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_PASSWORD,
#              ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD
#   variable:  ANDROID_KEY_SHA256 (fingerprint, lets the workflow detect a changed key)
# Without `gh` it prints the commands to run instead.
#
# IMPORTANT: back up the generated .jks file and its passwords somewhere safe (a
# password manager). Without them you can never publish an update that installs
# over the existing app. Never commit the keystore (the .gitignore already skips it).
#
# Every question can be preset with an environment variable (KEYSTORE_FILE, KEY_ALIAS,
# CERT_NAME, CERT_UNIT, CERT_ORG, CERT_CITY, CERT_STATE, CERT_COUNTRY, VALIDITY_YEARS,
# STORE_PASS, KEY_PASS, UPLOAD=yes|no, GITHUB_REPO) to run without prompts.

set -euo pipefail

need() {
  command -v "$1" > /dev/null 2>&1 || { echo "Missing required tool: $1" >&2; exit 1; }
}
need keytool
need base64

# ask VAR "Question" "default": keeps a value already set in the environment
ask() {
  local var="$1" prompt="$2" def="${3:-}" val
  if [ -n "${!var:-}" ]; then return; fi
  if [ -n "$def" ]; then
    read -r -p "$prompt [$def]: " val
    val="${val:-$def}"
  else
    read -r -p "$prompt: " val
  fi
  printf -v "$var" '%s' "$val"
}

# Distinguished-name values must escape commas
dn() { printf '%s' "$1" | sed 's/,/\\,/g'; }

echo "== Android release key setup =="
echo

ask KEYSTORE_FILE "Keystore file to create" "./proxypin-release.jks"
if [ -e "$KEYSTORE_FILE" ]; then
  echo "Refusing to overwrite existing file: $KEYSTORE_FILE" >&2
  echo "Choose another path, or move the old keystore away (back it up first!)." >&2
  exit 1
fi

ask KEY_ALIAS "Key alias" "proxypin"
echo
echo "Who owns this key? This is stored in the signing certificate."
ask CERT_NAME "Your name or the app name (CN)" "ProxyPin"
ask CERT_UNIT "Organisational unit (optional, press Enter to skip)" "-"
ask CERT_ORG "Organisation (O)" "$CERT_NAME"
ask CERT_CITY "City (optional, press Enter to skip)" "-"
ask CERT_STATE "State / province (optional, press Enter to skip)" "-"
ask CERT_COUNTRY "Country code, 2 letters (C), e.g. PH" "PH"
if ! printf '%s' "$CERT_COUNTRY" | grep -Eq '^[A-Za-z]{2}$'; then
  echo "Country code must be exactly 2 letters." >&2
  exit 1
fi
ask VALIDITY_YEARS "Validity in years (25+ recommended)" "27"
if ! printf '%s' "$VALIDITY_YEARS" | grep -Eq '^[0-9]+$' || [ "$VALIDITY_YEARS" -lt 1 ]; then
  echo "Validity must be a whole number of years." >&2
  exit 1
fi
DAYS=$((VALIDITY_YEARS * 365 + VALIDITY_YEARS / 4))

DNAME="CN=$(dn "$CERT_NAME")"
[ "$CERT_UNIT" != "-" ] && DNAME+=", OU=$(dn "$CERT_UNIT")"
DNAME+=", O=$(dn "$CERT_ORG")"
[ "$CERT_CITY" != "-" ] && DNAME+=", L=$(dn "$CERT_CITY")"
[ "$CERT_STATE" != "-" ] && DNAME+=", ST=$(dn "$CERT_STATE")"
DNAME+=", C=$(printf '%s' "$CERT_COUNTRY" | tr '[:lower:]' '[:upper:]')"

# Passwords: typed twice, or generated when left empty
GENERATED=0
if [ -z "${STORE_PASS:-}" ]; then
  echo
  read -r -s -p "Keystore password (min 6 chars, Enter = generate a random one): " STORE_PASS
  echo
  if [ -z "$STORE_PASS" ]; then
    need openssl
    STORE_PASS="$(openssl rand -base64 36 | tr -dc 'A-Za-z0-9' | cut -c1-24)"
    GENERATED=1
  else
    read -r -s -p "Repeat keystore password: " again
    echo
    [ "$STORE_PASS" = "$again" ] || { echo "Passwords do not match." >&2; exit 1; }
  fi
fi
[ "${#STORE_PASS}" -ge 6 ] || { echo "Password must be at least 6 characters." >&2; exit 1; }
KEY_PASS="${KEY_PASS:-$STORE_PASS}"

export KS_STORE_PASS="$STORE_PASS" KS_KEY_PASS="$KEY_PASS"

echo
echo "Creating $KEYSTORE_FILE ..."
echo "  Owner: $DNAME"
echo "  Valid: $VALIDITY_YEARS years"
keytool -genkeypair -keystore "$KEYSTORE_FILE" -storetype JKS \
  -keyalg RSA -keysize 2048 -validity "$DAYS" \
  -alias "$KEY_ALIAS" -dname "$DNAME" \
  -storepass:env KS_STORE_PASS -keypass:env KS_KEY_PASS 2>&1 | grep -v -e '^Picked up ' -e 'proprietary format' -e '^Warning:$' -e '^$' || true
[ -s "$KEYSTORE_FILE" ] || { echo "Key creation failed." >&2; exit 1; }
chmod 600 "$KEYSTORE_FILE" 2> /dev/null || true

FINGERPRINT="$(keytool -list -v -keystore "$KEYSTORE_FILE" -alias "$KEY_ALIAS" -storepass:env KS_STORE_PASS 2> /dev/null | sed -n 's/^[[:space:]]*SHA256: //p' | head -n 1)"
echo
echo "Key created. SHA-256 fingerprint:"
echo "  $FINGERPRINT"

# ------------------------------------------------------------------ GitHub
REPO="${GITHUB_REPO:-$(git config --get remote.origin.url 2> /dev/null | sed -E 's#.*github\.com[:/]##; s#\.git$##; s#/$##')}"
b64() { base64 < "$KEYSTORE_FILE" | tr -d '\n'; }

upload() {
  echo "Uploading to $REPO ..."
  b64 | gh secret set ANDROID_KEYSTORE_BASE64 -R "$REPO"
  printf '%s' "$STORE_PASS" | gh secret set ANDROID_KEYSTORE_PASSWORD -R "$REPO"
  printf '%s' "$KEY_ALIAS" | gh secret set ANDROID_KEY_ALIAS -R "$REPO"
  printf '%s' "$KEY_PASS" | gh secret set ANDROID_KEY_PASSWORD -R "$REPO"
  gh variable set ANDROID_KEY_SHA256 --body "$FINGERPRINT" -R "$REPO"
  echo "Done. Secrets and variable stored in $REPO."
}

UPLOADED=0
if command -v gh > /dev/null 2>&1 && gh auth status > /dev/null 2>&1 && [ -n "$REPO" ]; then
  ask UPLOAD "Store the signing configuration in GitHub repo $REPO now? (yes/no)" "yes"
  if [ "$UPLOAD" = "yes" ] || [ "$UPLOAD" = "y" ]; then
    upload
    UPLOADED=1
  fi
fi

if [ "$UPLOADED" -eq 0 ]; then
  echo
  echo "Store the configuration in GitHub yourself (repo: ${REPO:-<owner/repo>}):"
  echo "  base64 < \"$KEYSTORE_FILE\" | tr -d '\\n' | gh secret set ANDROID_KEYSTORE_BASE64"
  echo "  gh secret set ANDROID_KEYSTORE_PASSWORD     # keystore password"
  echo "  gh secret set ANDROID_KEY_ALIAS             # $KEY_ALIAS"
  echo "  gh secret set ANDROID_KEY_PASSWORD          # key password"
  echo "  gh variable set ANDROID_KEY_SHA256 --body '$FINGERPRINT'"
fi

echo
echo "=============================== IMPORTANT ==============================="
echo "Back up these NOW (password manager + a second copy of the file):"
echo "  keystore file : $KEYSTORE_FILE"
echo "  key alias     : $KEY_ALIAS"
if [ "$GENERATED" -eq 1 ]; then
  echo "  password      : $STORE_PASS   (generated, shown only this once; also the key password)"
else
  echo "  passwords     : the ones you typed"
fi
echo "If they are lost, installed copies of the app can never be updated."
echo "========================================================================="
echo
echo "Next: run the workflow with \"Only check the signing configuration\" ticked."
