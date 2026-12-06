#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/test-module-cache
export CLANG_MODULE_CACHE_PATH="$PWD/.build/test-module-cache"
swift run --disable-sandbox --scratch-path .build/test UnmoorCoreTests
