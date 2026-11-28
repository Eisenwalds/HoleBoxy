#!/usr/bin/env bash
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${HOLEBOXY_BIN:-$ROOT/zig-out/bin}"
GNU="/gnu/store/2pc3s7fp2pi2jkv5ny6d3j9s862nx1bk-coreutils-9.1/bin"
TMP="$(mktemp -d /tmp/opencode/holeboxy-test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0

ok() { pass=$((pass+1)); printf 'ok - %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'not ok - %s\n' "$1"; printf '  %s\n' "$2"; }

assert_eq() {
  local name="$1" expected="$2" got="$3"
  if [ "$expected" = "$got" ]; then ok "$name"; else bad "$name" "expected: [$expected] got: [$got]"; fi
}

assert_exit() {
  local name="$1" expected="$2"; shift 2
  set +e
  "$@" >/dev/null 2>&1
  local rc=$?
  set -e
  if [ "$rc" = "$expected" ]; then ok "$name"; else bad "$name" "expected exit $expected got $rc"; fi
}

run() { "$@"; }

# echo
assert_eq "echo basic" "$(printf 'a b\n')" "$($BIN/echo a b)"
assert_eq "echo -n" "$(printf 'a b')" "$($BIN/echo -n a b)"
assert_eq "echo -e" "$(printf 'a\tb\n')" "$($BIN/echo -e 'a\tb')"
assert_eq "echo no args" "$(printf '\n')" "$($BIN/echo)"

# catty
printf 'hello\nworld\n' > "$TMP/c.txt"
assert_eq "catty file" "$(cat "$TMP/c.txt")" "$($BIN/catty "$TMP/c.txt")"
assert_eq "catty stdin" "hello" "$(printf 'hello' | $BIN/catty)"
assert_eq "catty -n" "$(printf '     1\thello\n     2\tworld\n')" "$($BIN/catty -n "$TMP/c.txt")"

# wc
printf 'a b\nc\n' > "$TMP/wc.txt"
assert_eq "wc default" "$($GNU/wc "$TMP/wc.txt")" "$($BIN/wc "$TMP/wc.txt")"
assert_eq "wc -l" "$($GNU/wc -l "$TMP/wc.txt")" "$($BIN/wc -l "$TMP/wc.txt")"
assert_eq "wc stdin" "$(printf 'a b\n' | $GNU/wc)" "$(printf 'a b\n' | $BIN/wc)"

# head/tail
printf '1\n2\n3\n4\n5\n' > "$TMP/ht.txt"
assert_eq "head -n 2" "$(printf '1\n2\n')" "$($BIN/head -n 2 "$TMP/ht.txt")"
assert_eq "tail -n 2" "$(printf '4\n5\n')" "$($BIN/tail -n 2 "$TMP/ht.txt")"
assert_eq "head stdin" "$(printf '1\n2\n3\n')" "$(printf '1\n2\n3\n4\n' | $BIN/head -n 3)"

# sort
printf 'b\na\n10\n2\n' > "$TMP/s.txt"
assert_eq "sort" "$($GNU/sort "$TMP/s.txt")" "$($BIN/sort "$TMP/s.txt")"
assert_eq "sort -n" "$($GNU/sort -n "$TMP/s.txt")" "$($BIN/sort -n "$TMP/s.txt")"
assert_eq "sort -ru" "$(printf 'b\na\n')" "$(printf 'a\nb\na\n' | $BIN/sort -ru)"

# rev
assert_eq "rev" "$(printf 'cba\n')" "$(printf 'abc\n' | $BIN/rev)"

# tr
assert_eq "tr lower upper" "$(printf 'ABC\n')" "$(printf 'abc\n' | $BIN/tr a-z A-Z)"
assert_eq "tr -d" "$(printf 'ac\n')" "$(printf 'abc\n' | $BIN/tr -d b)"
assert_eq "tr -s" "$(printf 'abcb\n')" "$(printf 'aabbbcb\n' | $BIN/tr -s ab)"

# sha256sum
assert_eq "sha256sum stdin" "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  -" "$(printf 'abc' | $BIN/sha256sum)"

# realpath
mkdir -p "$TMP/rp/d"
touch "$TMP/rp/f"
assert_eq "realpath f" "$($GNU/realpath "$TMP/rp/f")" "$($BIN/realpath "$TMP/rp/f")"
assert_eq "realpath -m" "$($GNU/realpath -m "$TMP/rp/nope/../x")" "$($BIN/realpath -m "$TMP/rp/nope/../x")"

# base64
assert_eq "base64 enc" "$(printf 'hello' | $GNU/base64)" "$(printf 'hello' | $BIN/base64)"
assert_eq "base64 dec" "hello" "$(printf 'aGVsbG8=\n' | $BIN/base64 -d)"

# seq
assert_eq "seq 3" "$($GNU/seq 3)" "$($BIN/seq 3)"
assert_eq "seq -w" "$($GNU/seq -w 8 10)" "$($BIN/seq -w 8 10)"
assert_eq "seq -s" "$($GNU/seq -s, 3)" "$($BIN/seq -s, 3)"

# rm/cp/mv
mkdir -p "$TMP/rmd"
touch "$TMP/rmd/a"
$BIN/rm "$TMP/rmd/a"
if [ -e "$TMP/rmd/a" ]; then bad "rm file" "file still exists"; else ok "rm file"; fi
mkdir -p "$TMP/cpsrc/sub"
printf 'x' > "$TMP/cpsrc/sub/f"
$BIN/cp -r "$TMP/cpsrc" "$TMP/cpdst"
assert_eq "cp -r" "x" "$(cat "$TMP/cpdst/sub/f")"
printf 'y' > "$TMP/mv1"
$BIN/mv "$TMP/mv1" "$TMP/mv2"
assert_eq "mv" "y" "$(cat "$TMP/mv2")"

# cmp
printf 'abc' > "$TMP/a"; printf 'abc' > "$TMP/b"; printf 'axc' > "$TMP/c"
assert_exit "cmp equal" 0 $BIN/cmp "$TMP/a" "$TMP/b"
assert_exit "cmp diff" 1 $BIN/cmp "$TMP/a" "$TMP/c"

# basename/dirname
assert_eq "basename" "file.txt" "$($BIN/basename /a/b/file.txt)"
assert_eq "dirname" "/a/b" "$($BIN/dirname /a/b/file.txt)"

# true/false
assert_exit "true" 0 $BIN/true
assert_exit "false" 1 $BIN/false

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
