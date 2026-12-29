#!/bin/sh
# The only way Napkin opens its history: history.sh read|aside DIR LIMIT
#
#   read   print the history file, at most LIMIT bytes of it
#   aside  keep an unreadable history file under a name of its own
#
# Exits 0 when done, 3 when the file was too big and has been put aside, and
# anything else when the folder or file is not a private one of this user's.
# Either way the folder then holds a private history file, ready to be saved to.
set -u
umask 077
dir=$2 limit=$3
file=$dir/history.json

# A real folder, ours, closed to others.
[ ! -L "$dir" ] && mkdir -p -- "$dir" && [ -d "$dir" ] && [ -O "$dir" ] && chmod 700 -- "$dir" || exit 1

fresh() { (set -C; : > "$file") 2>/dev/null; }

# Every copy gets a new name, so an earlier one is never replaced.
aside() {
  copy=$(mktemp "$dir/history.recovered.XXXXXX") && mv -f -- "$file" "$copy" && fresh
}

if [ ! -e "$file" ] && [ ! -L "$file" ]; then fresh; exit; fi
[ ! -L "$file" ] && [ -f "$file" ] && [ -O "$file" ] && chmod 600 -- "$file" || exit 1

if [ "$1" = aside ]; then aside; exit; fi

# Opened once. What is checked and what is read are the same open file, and the
# read itself stops at the limit.
exec 3< "$file" || exit 1
[ "$(stat -c %d:%i -- "$file")" = "$(stat -L -c %d:%i /proc/self/fd/3)" ] || exit 1
if [ "$(stat -L -c %s /proc/self/fd/3)" -gt "$limit" ]; then aside || exit 1; exit 3; fi
head -c "$limit" <&3
