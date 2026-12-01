#!/bin/bash
# Builds the Debug app of another ref in a temporary worktree under build/ and captures a showcase set with it into
# the reference run ref-<tag>-macos<major>. The documents always come from this checkout (or DIR for arXiv).
# usage: ref-run.sh <derived data of this checkout> <set> [<dir>]
set -euo pipefail
: "${REF:?use make showcase-run SET=… REF=<git ref>}"
root=$(pwd -P)
commit=$(git rev-parse --verify --end-of-options "${REF}^{commit}")
mkdir -p build
scratch=$(mktemp -d "$root/build/showcase-ref.XXXXXXXX")
tree="$scratch/source"
cleanup() {
    if [[ -d "$tree/.git" || -f "$tree/.git" ]]; then git worktree remove --force "$tree" || return 1; fi
    rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
git worktree add --detach "$tree" "$commit"
# Seed the old ref's package cache with this checkout's clones, then resolve exactly what the old ref pins.
if [[ -d "$1/SourcePackages" ]]; then
    cp -Rc "$1/SourcePackages" "$scratch/packages" || cp -R "$1/SourcePackages/." "$scratch/packages/"
fi
export GIT_TERMINAL_PROMPT=0
xcodebuild -quiet -project "$tree/Surimono.xcodeproj" -scheme Surimono -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$scratch/DerivedData" \
    -clonedSourcePackagesDirPath "$scratch/packages" -onlyUsePackageVersionsFromResolvedFile build
swift run -c release --package-path Tools/Showcase surimono-showcase run --set "$2" --dir "${3:-}" \
    --only "${ONLY:-}" --app "$scratch/DerivedData/Build/Products/Debug/Surimono.app" --ref "$REF" --commit "$commit"
