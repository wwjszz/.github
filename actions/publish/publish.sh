#!/usr/bin/env bash
set -euo pipefail

: "${RELEASE_TAG:?RELEASE_TAG is required}"
: "${STAR_NEXUS_URL:?STAR_NEXUS_URL is required}"
: "${STAR_NEXUS_REPO:?STAR_NEXUS_REPO is required}"
: "${STAR_NEXUS_USER:?STAR_NEXUS_USER is required}"
: "${STAR_NEXUS_TOKEN:?STAR_NEXUS_TOKEN is required}"

echo "Publishing library to Nexus..."
star_publish --tag "$RELEASE_TAG"
