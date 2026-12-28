#!/usr/bin/env bash
#
# Prints the flags that give a build its version: --build-name and
# --build-number, which become Android's versionName and versionCode, and the
# --dart-define flags that the settings screen's footer shows
# (app/lib/core/build_info.dart). Use it on any build a person will run:
#
#   cd app && flutter build apk --release --flavor store $(../tool/build_defines.sh)
#
# Unquoted on purpose: the output is four flags and no value contains a space,
# so word splitting is what turns one string into four arguments.
#
# Every build gets a new version. A store and a tablet both refuse a version
# code they have already seen, and finding that out costs a whole build. So the
# number is not kept in a file that somebody has to remember to bump: it is the
# minutes since the epoch below. The clock is the one counter that every
# workflow, branch and re-run shares. github.run_number is per workflow and does
# not move on a re-run, and a bump committed by CI would need write access to
# main.
#
# pubspec's `0.5.1+16` becomes version `0.5.1.2005`, code 2005. The first part is
# still set by hand, per release; pubspec's `+16` is ignored here.
#
# Set BUILD_NUMBER to use one number for several builds, as android-apk.yml does
# for its two flavours; `--number` prints a fresh one. A build that skips this
# script is not stamped at all and says "Development build".
set -euo pipefail

cd "$(dirname "$0")/.."

# 2026-12-27T00:00:00Z. Never move it later: numbers would go backwards, and
# Android refuses to install a lower version code over a higher one. The date
# is recent so that numbers start small, but above 16, the last code set by hand.
epoch=1798329600

number=${BUILD_NUMBER:-$((($(date -u +%s) - epoch) / 60))}
if ! [[ "$number" =~ ^[1-9][0-9]*$ ]]; then
  echo "The build number must be a positive whole number, not '$number'." >&2
  exit 1
fi

if [ "${1:-}" = '--number' ]; then
  echo "$number"
  exit 0
fi

version=$(sed -n 's/^version: *//p' app/pubspec.yaml | head -1)
if [ -z "$version" ]; then
  echo 'Could not read version from app/pubspec.yaml' >&2
  exit 1
fi
name="${version%%+*}.$number"

# Seconds, in UTC, with the Z: DateTime.tryParse in build_info.dart wants an
# ISO-8601 instant, and a local time would read differently on the device than
# on the machine that built it.
printf -- '--build-name=%s --build-number=%s --dart-define=APP_VERSION=%s --dart-define=BUILD_TIME=%s\n' \
  "$name" "$number" "$name" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
