#!/usr/bin/env bash
#
# Moves app/pubspec.yaml to the next version and prints it: 0.5.1+16 becomes
# 0.5.2+17. The first part is what people see; the number after the `+` is
# Android's version code, which a store refuses to accept twice.
#
#   tool/bump_version.sh [pubspec.yaml]
#
# The Android APK workflow runs this when "bump" is ticked, which it is by
# default. For a bigger step, such as 0.6.0, edit the first part by hand and
# leave the code alone.
set -euo pipefail

pubspec=${1:-$(dirname "$0")/../app/pubspec.yaml}

line=$(grep -m1 '^version:' "$pubspec" || true)
if ! [[ "$line" =~ ^version:\ *([0-9]+)\.([0-9]+)\.([0-9]+)\+([0-9]+)$ ]]; then
  echo "Expected 'version: 1.2.3+4' in $pubspec, found '$line'." >&2
  exit 1
fi

next="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}.$((BASH_REMATCH[3] + 1))+$((BASH_REMATCH[4] + 1))"

# Not `sed -i`, whose flags differ between Linux and macOS.
updated=$(sed "s/^version:.*/version: $next/" "$pubspec")
printf '%s\n' "$updated" > "$pubspec"
echo "$next"
