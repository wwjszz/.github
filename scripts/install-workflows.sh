#!/usr/bin/env bash
# Install workflow entry points into the current Git repository.
set -euo pipefail

DEFAULT_BUILD_IMAGE_REPO="localhost:5000/cxx_builder_devtoolset_8"
DEFAULT_BUILD_IMAGE_TAG="1.5-test"
WORKFLOW_REPO_URL="git@github.com:wwjszz/.github.git"
DEFAULT_BRANCH="master"

usage() {
  cat <<USAGE
Usage: bash /path/to/install-workflows.sh [--deploy-target TARGET] [--publish-library] [--ref REF] [--build-image TAG]

  --deploy-target TARGET  none, app or strategy (default: none)
  --publish-library       Publish a C++ library to Nexus on release (default: off)
  --ref REF               wwjszz/.github tag or branch (default: latest remote tag, fallback: ${DEFAULT_BRANCH})
  --build-image TAG       Build image tag like 1.4 or 1.5-test (default: ${DEFAULT_BUILD_IMAGE_TAG})
  -h, --help              Show this help

Fetches wwjszz/.github at REF over SSH and installs all .yml/.yaml templates from workflow-templates/.
Writes deploy-target, publish-library, workflow @REF and build-image into the installed workflows.
USAGE
}

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

deploy_target=none
publish_library=false
workflow_ref=""
build_image_tag="$DEFAULT_BUILD_IMAGE_TAG"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --deploy-target)
      [[ $# -ge 2 ]] || die 'Missing value for --deploy-target'
      deploy_target=$2
      shift 2
      ;;
    --deploy-target=*)
      deploy_target=${1#*=}
      shift
      ;;
    --publish-library)
      publish_library=true
      shift
      ;;
    --ref)
      [[ $# -ge 2 && -n "$2" ]] || die 'Missing value for --ref'
      workflow_ref=$2
      shift 2
      ;;
    --ref=*)
      workflow_ref=${1#*=}
      [[ -n "$workflow_ref" ]] || die '--ref cannot be empty'
      shift
      ;;
    --build-image)
      [[ $# -ge 2 ]] || die 'Missing value for --build-image'
      build_image_tag=$2
      shift 2
      ;;
    --build-image=*)
      build_image_tag=${1#*=}
      shift
      ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1 (see --help)" ;;
  esac
done

case "$deploy_target" in
  none|app|strategy) ;;
  *) die '--deploy-target must be none, app or strategy' ;;
esac
[[ -n "$build_image_tag" ]] || die '--build-image cannot be empty'

build_image="${DEFAULT_BUILD_IMAGE_REPO}:${build_image_tag}"

target_root=$(git rev-parse --show-toplevel 2>/dev/null) || die 'Run inside the target Git working tree'
target_dir="$target_root/.github/workflows"
for directory in "$target_root/.github" "$target_dir"; do
  [[ ! -L "$directory" ]] || die "Target directory must not be a symlink: $directory"
done

if [[ -z "$workflow_ref" ]]; then
  tags_output=$(git ls-remote --tags --refs --sort=-v:refname "$WORKFLOW_REPO_URL")
  workflow_ref=$(awk 'NR==1 { sub("^.*refs/tags/", "", $2); print $2 }' <<< "$tags_output")
  workflow_ref="${workflow_ref:-$DEFAULT_BRANCH}"
fi

scratch=$(mktemp -d "${TMPDIR:-/tmp}/cicd-workflows.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

git -c advice.detachedHead=false clone --quiet --depth 1 --single-branch --branch "$workflow_ref" \
  "$WORKFLOW_REPO_URL" "$scratch/source"

templates_dir="$scratch/source/workflow-templates"
[[ -d "$templates_dir" ]] || die "Missing source directory: workflow-templates/"

shopt -s nullglob
workflows=()
for template in "$templates_dir"/*.yml "$templates_dir"/*.yaml; do
  [[ -f "$template" ]] || continue
  workflows+=("$(basename -- "$template")")
done
shopt -u nullglob

[[ ${#workflows[@]} -gt 0 ]] || die "No .yml or .yaml templates found in workflow-templates/"

if [[ "$publish_library" == true ]] && ! grep -Eq '^[[:space:]]+publish-library:' "$templates_dir/release.yml"; then
  die "Release template at $workflow_ref does not support --publish-library. Select a newer --ref."
fi

mkdir "$scratch/generated"
for workflow in "${workflows[@]}"; do
  template="$templates_dir/$workflow"
  sed \
    -e "s|^\([[:space:]]*deploy-target:\).*|\1 $deploy_target|" \
    -e "s|^\([[:space:]]*publish-library:\).*|\1 $publish_library|" \
    -e "s|^\([[:space:]]*build-image:\).*|\1 $build_image|" \
    -e "s|\(uses:[[:space:]]*wwjszz/\.github/\.github/workflows/[^[:space:]@]*\)@[^[:space:]]*|\1@$workflow_ref|" \
    "$template" > "$scratch/generated/$workflow"
done

# Check all destinations before writing any files.
for workflow in "${workflows[@]}"; do
  destination="$target_dir/$workflow"
  [[ ! -L "$destination" && ( ! -e "$destination" || -f "$destination" ) ]] ||
    die "Target must be a regular file: $destination"
done

mkdir -p "$target_dir"
for workflow in "${workflows[@]}"; do
  destination="$target_dir/$workflow"
  if [[ -e "$destination" ]]; then
    if cmp -s "$scratch/generated/$workflow" "$destination"; then
      printf 'Skipped (identical): .github/workflows/%s\n' "$workflow"
    else
      cp -- "$scratch/generated/$workflow" "$destination"
      printf 'Updated: .github/workflows/%s\n' "$workflow"
    fi
  else
    cp -- "$scratch/generated/$workflow" "$destination"
    printf 'Installed: .github/workflows/%s\n' "$workflow"
  fi
done

printf '\nRelease deploy-target: %s, publish-library: %s, ref: %s, build-image: %s. Review .github/workflows/, then commit and push.\n' \
  "$deploy_target" "$publish_library" "$workflow_ref" "$build_image"
