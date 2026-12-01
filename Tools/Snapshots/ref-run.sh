#!/bin/bash
# Captures the full manifest with the Debug app of another ref into a reference run in the snapshot store
# (runs/ref-<tag>-<macOS major>-<scale>x). Approved baselines are never touched.
set -euo pipefail
: "${REF:?use make snapshots-ref-run REF=<git ref>}"
root=$(pwd -P)
commit=$(git rev-parse --verify --end-of-options "${REF}^{commit}")
mkdir -p build
scratch=$(mktemp -d "$root/build/snapshot-ref.XXXXXXXX")
tree="$scratch/source"
cleanup() {
    if [[ -d "$tree/.git" || -f "$tree/.git" ]]; then git worktree remove --force "$tree" || return 1; fi
    rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
git worktree add --detach "$tree" "$commit"
# Seed the old ref's package cache with the current checkout's clones, then let Xcode resolve exactly the versions
# the old ref pins (an older release can pin another fork or version than master does).
if [[ -d "$1/SourcePackages" ]]; then
    cp -Rc "$1/SourcePackages" "$scratch/packages" || cp -R "$1/SourcePackages/." "$scratch/packages/"
fi
export GIT_TERMINAL_PROMPT=0
xcodebuild -quiet -project "$tree/Surimono.xcodeproj" -scheme Surimono -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$scratch/DerivedData" \
    -clonedSourcePackagesDirPath "$scratch/packages" -onlyUsePackageVersionsFromResolvedFile build
swift run -c release --package-path Tools/Snapshots surimono-snapshots render-ref \
    "$scratch/DerivedData/Build/Products/Debug/Surimono.app" "$tree" "$REF"
