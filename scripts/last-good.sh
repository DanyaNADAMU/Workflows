#!/bin/sh
# Resolve the rollback target: the newest production release that is known good.
#
# Why not "the release before the current one": after a manual rollback the
# previous deployment *is* the broken version, so the next incident would roll
# back into it. Known-good is therefore derived from history:
#
#   * it reached a `success` deployment status,
#   * it has been running for at least the soak window,
#   * no status of that deployment is `failure`/`error` (a rollback marks the
#     release it escaped from as failed, which is what keeps it out forever).
#
# State lives in the GitHub Deployments API, not in a file: no bot commits
# (which would break the "every commit is signed" invariant), survives host
# rebuilds, and cannot drift from what actually ran.
#
# Usage:
#   last-good.sh [--repo owner/name] [--environment production]
#                [--soak-hours N] [--max-candidates N] [--json]
#
# Requires: gh (authenticated), jq.
# Exit: 0 with a tag on stdout, 1 when history has no qualifying release.
set -eu

REPO=${GITHUB_REPOSITORY:-}
ENVIRONMENT=production
SOAK_HOURS=24
MAX_CANDIDATES=20
JSON=0

while [ $# -gt 0 ]; do
    case "$1" in
        --repo) REPO=$2; shift 2 ;;
        --environment) ENVIRONMENT=$2; shift 2 ;;
        --soak-hours) SOAK_HOURS=$2; shift 2 ;;
        --max-candidates) MAX_CANDIDATES=$2; shift 2 ;;
        --json) JSON=1; shift ;;
        -h|--help) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "last-good: unknown argument: $1" >&2; exit 2 ;;
    esac
done

[ -n "$REPO" ] || { echo "last-good: --repo or GITHUB_REPOSITORY is required" >&2; exit 2; }
command -v gh >/dev/null || { echo "last-good: gh is required" >&2; exit 2; }
command -v jq >/dev/null || { echo "last-good: jq is required" >&2; exit 2; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

cutoff=$(date -u -d "-${SOAK_HOURS} hours" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
    || date -u -v-"${SOAK_HOURS}"H +%Y-%m-%dT%H:%M:%SZ)

gh api "repos/$REPO/deployments?environment=$ENVIRONMENT&per_page=100" > "$TMP/deployments.json"

# Newest first, soaked, at most MAX_CANDIDATES lookups (each needs a statuses
# call; 100 deployments would be 100 requests for a list we only scan).
jq -r --arg cutoff "$cutoff" --argjson max "$MAX_CANDIDATES" '
    [ .[] | select(.created_at < $cutoff) ]
    | sort_by(.created_at) | reverse
    | .[:$max]
    | .[] | [.id, .ref, .sha, .created_at] | @tsv
' "$TMP/deployments.json" > "$TMP/candidates.tsv"

if [ ! -s "$TMP/candidates.tsv" ]; then
    echo "last-good: no production deployment older than ${SOAK_HOURS}h" >&2
    exit 1
fi

while IFS="$(printf '\t')" read -r id ref sha created; do
    gh api "repos/$REPO/deployments/$id/statuses?per_page=100" > "$TMP/statuses.json"
    success=$(jq '[.[] | select(.state == "success")] | length' "$TMP/statuses.json")
    failed=$(jq '[.[] | select(.state == "failure" or .state == "error")] | length' "$TMP/statuses.json")
    if [ "$success" -gt 0 ] && [ "$failed" -eq 0 ]; then
        if [ "$JSON" -eq 1 ]; then
            jq -n --arg ref "$ref" --arg sha "$sha" --arg at "$created" \
                --argjson id "$id" \
                '{tag: $ref, sha: $sha, deployment_id: $id, created_at: $at}'
        else
            printf '%s\n' "$ref"
        fi
        exit 0
    fi
done < "$TMP/candidates.tsv"

echo "last-good: every soaked production deployment is failed or failed-then-marked" >&2
exit 1
