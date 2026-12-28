#!/usr/bin/env bash
#
# Moves app/pubspec.yaml to the next version and prints it. From 0.5.1+16:
#
#   tool/bump_version.sh patch   # 0.5.2+17
#   tool/bump_version.sh minor   # 0.6.0+17
#   tool/bump_version.sh major   # 1.0.0+17
#
# The first part is what people see. The number after the `+` is Android's
# version code, which a store refuses to accept twice, so it always goes up by
# one and never resets. A second argument names a different pubspec.yaml.
#
# The Android APK workflow runs this unless its "bump" is set to none.
set -euo pipefail

part=${1:-}
pubspec=${2:-$(dirname "$0")/../app/pubspec.yaml}

line=$(grep -m1 '^version:' "$pubspec" || true)
if ! [[ "$line" =~ ^version:\ *([0-9]+)\.([0-9]+)\.([0-9]+)\+([0-9]+)$ ]]; then
  echo "Expected 'version: 1.2.3+4' in $pubspec, found '$line'." >&2
  exit 1
fi

major=${BASH_REMATCH[1]} minor=${BASH_REMATCH[2]} patch=${BASH_REMATCH[3]} code=${BASH_REMATCH[4]}

case "$part" in
  patch) patch=$((patch + 1)) ;;
  minor) minor=$((minor + 1)) patch=0 ;;
  major) major=$((major + 1)) minor=0 patch=0 ;;
  *)
    echo "usage: $0 patch|minor|major [pubspec.yaml]" >&2
    exit 1
    ;;
esac
next="$major.$minor.$patch+$((code + 1))"

# Not `sed -i`, whose flags differ between Linux and macOS.
updated=$(sed "s/^version:.*/version: $next/" "$pubspec")
printf '%s\n' "$updated" > "$pubspec"
echo "$next"
