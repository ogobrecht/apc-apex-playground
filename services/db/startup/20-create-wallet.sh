#!/bin/bash

# Oracle sources startup hooks. Keep shell options, traps and exits local.
(
  set -euo pipefail

  cert_dir=/pod/certificates
  wallet_path="$cert_dir/wallet"
  root_bundle="$cert_dir/trusted-root-certificates.txt"
  project_ca="$cert_dir/root-ca.crt"

  fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
  }

  [[ -n ${APEX_WALLET_PWD:-} ]] || fail "APEX_WALLET_PWD is required to create the wallet"
  for cert_file in "$root_bundle" "$project_ca"; do
    [[ -r $cert_file && -s $cert_file ]] || fail "Certificate file is unreadable or empty: $cert_file"
  done

  fingerprints=$(sha256sum "$root_bundle" "$project_ca")
  if [[ -s $wallet_path/ewallet.p12 && -s $wallet_path/cwallet.sso && -f $wallet_path/.roots.sha256 ]] &&
     [[ $(<"$wallet_path/.roots.sha256") == "$fingerprints" ]] &&
     openssl pkcs12 -in "$wallet_path/ewallet.p12" -passin env:APEX_WALLET_PWD -noout 2>/dev/null; then
    printf 'INFO : Wallet is up to date: %s\n' "$wallet_path"
    exit 0
  fi

  tmpdir=$(mktemp -d "$cert_dir/.wallet.XXXXXX")
  cleanup() {
    if [[ -d $tmpdir/previous && ! -e $wallet_path ]]; then
      mv -T -- "$tmpdir/previous" "$wallet_path" || fail "Previous wallet is still at $tmpdir/previous"
    fi
    rm -rf -- "$tmpdir"
  }
  trap cleanup EXIT

  # The bundle can contain comments and blank lines outside the PEM blocks.
  awk -v outdir="$tmpdir" '
    /^-----BEGIN CERTIFICATE-----\r?$/ {
      if (file != "") exit 1
      file = sprintf("%s/cert-%04d.pem", outdir, ++count)
    }
    file != "" {
      sub(/\r$/, "")
      print > file
    }
    /^-----END CERTIFICATE-----$/ {
      if (file == "") exit 1
      close(file)
      file = ""
    }
    END { if (count == 0 || file != "") exit 1 }
  ' "$root_bundle" || fail "Invalid PEM certificate bundle: $root_bundle"

  staged_wallet="$tmpdir/wallet"
  mkdir "$staged_wallet"
  printf 'INFO : Creating Oracle wallet at %s\n' "$wallet_path"
  orapki wallet create -wallet "$staged_wallet" -pwd "$APEX_WALLET_PWD" -auto_login -nologo ||
    fail "Wallet creation failed"

  printf 'INFO : Importing Mozilla root certificates and the APC project CA\n'
  for cert in "$tmpdir"/cert-*.pem "$project_ca"; do
    orapki wallet add -wallet "$staged_wallet" -trusted_cert -cert "$cert" \
      -pwd "$APEX_WALLET_PWD" -nologo >/dev/null ||
      fail "Trusted certificate import failed: $cert"
  done

  [[ -s $staged_wallet/ewallet.p12 && -s $staged_wallet/cwallet.sso ]] ||
    fail "Wallet creation did not produce both wallet files"
  [[ $(sha256sum "$root_bundle" "$project_ca") == "$fingerprints" ]] ||
    fail "Certificate inputs changed during wallet creation"
  printf '%s\n' "$fingerprints" > "$staged_wallet/.roots.sha256"

  # Replace the current wallet only after all imports succeed.
  if [[ -e $wallet_path ]]; then
    mv -T -- "$wallet_path" "$tmpdir/previous"
  fi
  mv -T -- "$staged_wallet" "$wallet_path"
  printf 'INFO : Wallet is ready: %s\n' "$wallet_path"
)
