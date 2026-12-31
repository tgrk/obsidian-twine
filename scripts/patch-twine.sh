#!/bin/sh
set -eu

fail() {
	printf '%s\n' "$*" >&2
	exit 1
}

use_adb=false
if [ "${1-}" = --adb ]; then
	use_adb=true
	shift
fi
[ "$#" -ge 1 ] && [ "$#" -le 2 ] && [ -n "$1" ] ||
	fail "Usage: $0 [--adb] VAULT [MAIN_JS]"
vault=$1
bundle=${2-"$(dirname "$0")/../main.js"}
[ -f "$bundle" ] && [ -s "$bundle" ] || fail "Missing or empty $bundle. Run pnpm run build first."

if "$use_adb"; then
	case $vault in /*) ;; *) fail "Use an absolute Android vault path." ;; esac
	remote=$(adb shell -T mktemp /data/local/tmp/twine.XXXXXX)
	case $remote in *[!a-zA-Z0-9./]*) fail "Invalid characters in adb temporary path." ;; esac
	case $remote in /data/local/tmp/twine.??????) ;; *) fail "Unexpected adb temporary path." ;; esac
	trap 'adb shell -T rm -f "$remote"' EXIT
	adb push "$bundle" "$remote"
	adb exec-out cat "$remote" | cmp - "$bundle" || fail "Android transfer verification failed."
	# adb passes the command through the device shell before sh reads our script.
	quoted=$(printf '%s' "$vault" | sed "s/'/'\\\\''/g")
	adb shell -T "sh -s -- '$quoted' '$remote'" < "$0"
	exit 0
fi

case $vault in /*) ;; *) vault=./$vault ;; esac
plugin=$vault/.obsidian/plugins/twine
main=$plugin/main.js
[ -f "$main" ] && [ ! -L "$main" ] &&
	grep -Eq '"id"[[:space:]]*:[[:space:]]*"twine"' "$plugin/manifest.json" ||
	fail "Expected an existing Twine installation in $plugin"

if cmp -s "$bundle" "$main"; then
	printf 'Already installed in %s\n' "$plugin"
	exit 0
fi

staged=$(mktemp "$plugin/.twine.XXXXXX")
trap 'rm -f "$staged"' EXIT
cp "$bundle" "$staged"
cmp "$bundle" "$staged"
backup=$(mktemp "$plugin/main.js.bak.XXXXXX")
cp "$main" "$backup"
cmp "$main" "$backup"
printf 'Backup saved to %s\n' "$backup"
mv -f "$staged" "$main"
cmp "$bundle" "$main"
printf 'Patched %s. Disable and re-enable Twine in Obsidian to reload.\n' "$main"
