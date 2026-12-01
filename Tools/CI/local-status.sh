#!/bin/bash
# Links locally run tests to the commit they ran on, as GitHub commit statuses (CI does not run on pull requests or
# master; the release workflow checks these statuses instead).
#
#   local-status.sh record <macOS major> <summary> [<commit>]
#       Marks <commit> (default HEAD) as verified on that macOS: context local/macos-<major>, state success.
#       Refuses when the checkout has uncommitted changes, when <commit> is not HEAD of that checkout, or when the
#       commit is not on the remote yet (GitHub accepts statuses only for commits it has).
#   local-status.sh preflight
#       The same checks as record for HEAD, without posting anything (run before a long test run).
#   local-status.sh check [<commit>]
#       Prints the local/macos-* statuses of <commit> (default HEAD) and exits 1 unless every required macOS has one.
#
# Environment: SURIMONO_REQUIRED_MACOS (default "15 26 27"), SURIMONO_REPO (default: from the origin remote).
set -euo pipefail

required="${SURIMONO_REQUIRED_MACOS:-15 26 27}"
repo="${SURIMONO_REPO:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"

die() { echo "local-status: $*" >&2; exit 2; }

statuses() { # <sha> -> "context state description" lines for local/macos-*
    gh api "repos/$repo/commits/$1/statuses?per_page=100" --paginate \
        --jq '.[] | select(.context | startswith("local/macos-")) | [.context, .state, .description] | @tsv' |
        # The API lists newest first; keep the latest status per context.
        awk -F'\t' '!seen[$1]++'
}

preflight_checks() { # <sha>
    [[ "$1" == "$(git rev-parse HEAD)" ]] || die "$1 is not HEAD; record from a checkout of the commit that was tested"
    [[ -z "$(git status --porcelain)" ]] ||
        die "the checkout has uncommitted or untracked files, so the tests would not run on $1 alone"
    git fetch --quiet origin
    [[ -n "$(git branch -r --contains "$1")" ]] || die "$1 is not on origin yet; push it first"
}

case "${1:-}" in
preflight)
    preflight_checks "$(git rev-parse HEAD)"
    echo "HEAD $(git rev-parse HEAD) can be recorded"
    ;;
record)
    [[ $# -ge 3 ]] || die "usage: local-status.sh record <macOS major> <summary> [<commit>]"
    major="$2" summary="$3"
    [[ "$major" =~ ^[0-9]+$ ]] || die "macOS major must be a number, not '$major'"
    sha=$(git rev-parse "${4:-HEAD}^{commit}")
    preflight_checks "$sha"
    gh api -X POST "repos/$repo/statuses/$sha" \
        -f state=success -f context="local/macos-$major" -f description="${summary:0:140}" --silent
    echo "Recorded local/macos-$major on $sha: $summary"
    ;;
check)
    sha=$(git rev-parse "${2:-HEAD}^{commit}")
    found=$(statuses "$sha")
    [[ -n "$found" ]] && printf '%s\n' "$found"
    missing=()
    for major in $required; do
        grep -q "^local/macos-$major	success	" <<<"$found" || missing+=("$major")
    done
    if ((${#missing[@]})); then
        echo "local-status: $sha has no successful local verification on macOS ${missing[*]}" >&2
        exit 1
    fi
    echo "$sha is verified locally on macOS $required"
    ;;
*)
    die "usage: local-status.sh record <macOS major> <summary> [<commit>] | check [<commit>]"
    ;;
esac
