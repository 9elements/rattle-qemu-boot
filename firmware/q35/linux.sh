#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

mkdir -p "$1"
out=$(realpath "$1")
cd "$(dirname "$0")/../../rattle"
sha256sum build/rattle | tee "$out/compiler.sha256"
printf 'hello\n' > "$out/hello"
bazel run //tests/programs/cat < "$out/hello" > "$out/cat.stdout" 2> "$out/cat.log" || {
    tail -40 "$out/cat.log" >&2
    exit 1
}
cmp "$out/hello" "$out/cat.stdout"
cat "$out/cat.stdout"
bazel test --nocache_test_results //tests/runner/stack:stack_test 2>&1 | tee "$out/stack.log"
