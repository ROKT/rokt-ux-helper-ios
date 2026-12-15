#!/bin/sh
# Writes a release version into every file that carries it. Run from the repository root:
#
#   scripts/bump-version.sh <version> [patch|minor|major]
#
# Both release paths run it: the monorepo release tooling and .github/workflows/release-draft.yml. Each then updates
# CHANGELOG.md and opens the release pull request. It writes VERSION, the podspec's s.version and RoktUX.version. The
# bump type is accepted for a common interface and not needed here. Works with GNU and BSD sed.
set -eu

usage() {
	echo "usage: $0 <version> [patch|minor|major], where <version> is like 1.2.3" >&2
	exit 2
}

VERSION="${1:-}"
# Anything but digits and dots (a newline included) is refused before any file is touched.
case "${VERSION}" in
"" | *[!0-9.]*) usage ;;
*) ;;
esac
printf '%s' "${VERSION}" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || usage

case "${2:-}" in
"" | patch | minor | major) ;;
*) usage ;;
esac

fail() {
	echo "$0: ${1}" >&2
	exit 1
}

[ -f VERSION ] || fail "run from the repository root (no VERSION file here)"

# sed -i differs between GNU and BSD sed, so the podspec is rewritten through a temporary copy, removed if sed fails.
PODSPEC=RoktUXHelper.podspec
tmp="${PODSPEC}.bump.$$"
if ! sed -e "s/^\([[:space:]]*s\.version[[:space:]]*=[[:space:]]*\).*\$/\1'${VERSION}'/" "${PODSPEC}" >"${tmp}"; then
	rm -f "${tmp}"
	exit 1
fi
mv "${tmp}" "${PODSPEC}"
grep -Eq "^[[:space:]]*s\.version[[:space:]]*=[[:space:]]*'${VERSION}'\$" "${PODSPEC}" ||
	fail "could not set s.version in ${PODSPEC}"

SOURCE=Sources/RoktUXHelper/RoktUXVersion.swift
tmp="${SOURCE}.bump.$$"
if ! sed -e "s/^\([[:space:]]*static let version = \)\".*\"\$/\1\"${VERSION}\"/" "${SOURCE}" >"${tmp}"; then
	rm -f "${tmp}"
	exit 1
fi
mv "${tmp}" "${SOURCE}"
grep -Eq "^[[:space:]]*static let version = \"${VERSION}\"\$" "${SOURCE}" ||
	fail "could not set RoktUX.version in ${SOURCE}"

# VERSION last: it is the file that starts a release, so it changes only once everything else has.
printf '%s\n' "${VERSION}" >VERSION
