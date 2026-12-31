#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/tests/fixtures/kal_test_ext.c"
OUT_DIR="$REPO_ROOT/build"
mkdir -p "$OUT_DIR"

CC_BIN="${CC:-cc}"
if [ "$(uname -s)" = "Darwin" ]; then
	"$CC_BIN" -dynamiclib -fPIC -O2 "$SRC" -o "$OUT_DIR/libkal_test_ext.dylib" -lm
	ln -sf "libkal_test_ext.dylib" "$OUT_DIR/libkal_test_ext.so"
else
	"$CC_BIN" -shared -fPIC -O2 "$SRC" -o "$OUT_DIR/libkal_test_ext.so" -lm
fi

echo "Built $OUT_DIR/libkal_test_ext.so"
