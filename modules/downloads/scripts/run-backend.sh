#!/usr/bin/env bash
set -euo pipefail

MOD_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$MOD_DIR/backend/Cargo.toml"
TARGET_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/paithosh/downloads-target"
BIN="$TARGET_DIR/release/paithosh-downloads"
HASH_FILE="$TARGET_DIR/release/.build-hash"

CURRENT_HASH="$(
    {
        cat "$MANIFEST"
        [[ -f "$MOD_DIR/backend/Cargo.lock" ]] && cat "$MOD_DIR/backend/Cargo.lock"
        LC_ALL=C ls -1 "$MOD_DIR"/backend/src/*.rs | sort | xargs cat
    } | sha256sum | awk '{print $1}'
)"

CACHED_HASH=""
[[ -f "$HASH_FILE" ]] && CACHED_HASH="$(cat "$HASH_FILE" 2>/dev/null || true)"

if [[ ! -x "$BIN" || "$CURRENT_HASH" != "$CACHED_HASH" ]]; then
    printf '{"type":"building"}\n'
    mkdir -p "$TARGET_DIR/release"
    CARGO_TARGET_DIR="$TARGET_DIR" cargo build --release --quiet --manifest-path "$MANIFEST"
    printf '%s\n' "$CURRENT_HASH" > "$HASH_FILE"
fi

exec "$BIN" "$@"
