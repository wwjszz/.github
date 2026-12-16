#!/usr/bin/env bash
set -euo pipefail

export GIT_COMMITTER_NAME='github-actions[bot]'
export GIT_COMMITTER_EMAIL='41898282+github-actions[bot]@users.noreply.github.com'

export LC_ALL=C
mkdir -p artifacts

if [[ ! -f ./build.sh || ! -x ./build.sh ]]; then
    echo "Initializing the project..."
    git_setup
fi

if [[ ! -f ./build.sh || ! -x ./build.sh ]]; then
    echo "Project build.sh is missing or not executable." >&2
    exit 1
fi

echo "Synchronizing version tags..."
git fetch --prune origin '+refs/tags/*:refs/tags/*'

tags_before="$(git tag --list | sort)"

echo "Creating version tag..."
if [[ -n "${RELEASE_TAG:-}" ]]; then
    git check-ref-format "refs/tags/$RELEASE_TAG"
    git tag -a -m "$RELEASE_TAG" -- "$RELEASE_TAG"
    git push origin "refs/tags/$RELEASE_TAG"
else
    ./build.sh -T
fi

tags_after="$(git tag --list | sort)"
release_tag="$(comm -13 \
    <(printf '%s\n' "$tags_before") \
    <(printf '%s\n' "$tags_after"))"

if [[ -z "$release_tag" || "$release_tag" == *$'\n'* ]]; then
    echo "Expected exactly one new version tag." >&2
    exit 1
fi

printf '%s\n' "$release_tag" > artifacts/release-tag.txt
echo "Recorded release tag: $release_tag"
