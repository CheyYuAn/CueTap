#!/bin/bash
# Signs a built cuetap. Usage: scripts/sign.sh <path to cuetap> [--require-identity]
# macOS ties permissions to the signature. With the same certificate each time they survive an
# upgrade; an ad hoc signature is a new program with every build. Set CUETAP_SIGN_IDENTITY to use a
# certificate of your own. Without any, this signs ad hoc, unless --require-identity is given.
set -euo pipefail
binary="$1"
name="${CUETAP_SIGN_IDENTITY:-Shadow Development}"
# The hash, because two certificates can share a name. -v leaves out the ones that are not valid.
identity="$(security find-identity -v -p codesigning | awk -v name="\"$name\"" 'index($0, name) { print $2; exit }')"
if [[ -z "$identity" ]]; then
    if [[ "${2:-}" == --require-identity ]]; then
        printf 'No valid signing certificate named "%s".\n' "$name" >&2
        exit 1
    fi
    identity=-
fi
# Xcode signs the tool with an empty com.apple.application-identifier entitlement, and a process
# carrying it is never given a menu bar slot. Signing anew without entitlements drops it.
codesign --remove-signature "$binary"
codesign --force --sign "$identity" --identifier com.cuetap.cuetap "$binary"
codesign --verify --strict "$binary"
