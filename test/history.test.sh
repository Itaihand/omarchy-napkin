#!/bin/sh
# Run with: sh test/history.test.sh
# Exercises history.sh in a temporary folder of its own.
tool=$(dirname "$0")/../history.sh
top=$(mktemp -d) dir=$top/state file=$top/state/history.json
fail() { echo "FAILED: $1"; exit 1; }
run() { sh "$tool" "$1" "$dir" 100; }
copies() { ls "$dir" | grep -c recovered; }

[ -z "$(run read)" ] && [ "$(stat -c %a "$dir" "$file" | tr '\n' ' ')" = "700 600 " ] || fail "a new history is private"
echo '{"notes":[]}' > "$file"; chmod 755 "$dir"; chmod 644 "$file"
[ "$(run read)" = '{"notes":[]}' ] && [ "$(stat -c %a "$dir" "$file" | tr '\n' ' ')" = "700 600 " ] || fail "open permissions are closed"
for n in 1 2; do
  head -c 101 /dev/zero | tr '\0' "$n" > "$file"
  out=$(run read); [ $? = 3 ] && [ -z "$out" ] && [ ! -s "$file" ] && [ "$(copies)" = "$n" ] || fail "oversized file $n is put aside"
done
echo broken > "$file"; run aside && [ "$(copies)" = 3 ] && grep -qx broken "$dir"/history.recovered.* && [ ! -s "$file" ] || fail "a damaged file is kept"
head -c 100 /dev/zero | tr '\0' x > "$file"; [ "$(run read | wc -c)" = 100 ] || fail "exactly the limit is read"
mv "$file" "$top/target"; ln -s "$top/target" "$file"; run read && fail "a linked file is refused"
mv "$dir" "$top/real"; ln -s "$top/real" "$dir"; run read && fail "a linked folder is refused"
mv "$dir" "$top/link"; mkdir "$dir"; mkfifo "$file"; run read && fail "a pipe is refused"
echo "ok (left in $top)"
