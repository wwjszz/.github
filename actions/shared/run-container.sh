#!/usr/bin/env bash
set -euo pipefail

: "${GITHUB_WORKSPACE:?GITHUB_WORKSPACE is required}"
: "${RUNNER_TEMP:?RUNNER_TEMP is required}"
: "${SSH_AUTH_SOCK:?SSH_AUTH_SOCK is required}"
: "${BUILD_IMAGE:?BUILD_IMAGE is required}"

action_script="${1:?An action script path relative to actions/ is required}"
shift
actions_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ ! -f "$actions_dir/$action_script" ]]; then
    echo "Action script was not found: $action_script" >&2
    exit 1
fi

if [[ ! -S "$SSH_AUTH_SOCK" ]]; then
    echo "SSH agent socket was not found." >&2
    exit 1
fi

# Resolve the runner-only short alias to the shared host path.
ssh_socket="$(realpath -e -- "$SSH_AUTH_SOCK")"

# Map workspace to a clean container path instead of exposing host directories.
workspace_name="$(basename -- "$GITHUB_WORKSPACE")"
container_workspace="/runner-data/work/$workspace_name"

# Stage scripts in the shared runner temporary directory.
temp_dir="$(mktemp -d "$RUNNER_TEMP/cicd-build.XXXXXX")"
trap 'rm -rf -- "$temp_dir"' EXIT

cp -R -- "$actions_dir" "$temp_dir/actions"

# Use the GitHub host key from the verified workflow.
known_hosts="$temp_dir/known_hosts"

printf '%s\n' \
    'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' \
    > "$known_hosts"

echo "Starting build container: image=$BUILD_IMAGE, script=$action_script, workdir=$container_workspace"

docker run --rm --init \
    --security-opt no-new-privileges \
    --mount "type=bind,src=$GITHUB_WORKSPACE,dst=$container_workspace" \
    --mount "type=bind,src=$temp_dir/actions,dst=/opt/ci,readonly" \
    --mount "type=bind,src=$ssh_socket,dst=/run/ci-ssh-agent.sock,readonly" \
    --mount "type=bind,src=$known_hosts,dst=/run/ci-known-hosts,readonly" \
    --mount "type=bind,src=/mnt,dst=/mnt,readonly" \
    --mount "type=bind,src=/sys,dst=/sys,readonly" \
    --workdir "$container_workspace" \
    --env "BUILD_IMAGE=$BUILD_IMAGE" \
    --env GITHUB_REF \
    --env GITHUB_SHA \
    --env RELEASE_TAG \
    --env REQUIRE_NEXUS \
    --env STAR_NEXUS_URL \
    --env STAR_NEXUS_REPO \
    --env STAR_NEXUS_USER \
    --env STAR_NEXUS_TOKEN \
    --env TZ=Asia/Shanghai \
    --env SSH_AUTH_SOCK=/run/ci-ssh-agent.sock \
    --env GIT_TERMINAL_PROMPT=0 \
    --env 'GIT_SSH_COMMAND=ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/run/ci-known-hosts -o ConnectionAttempts=3 -o ConnectTimeout=20' \
    --entrypoint /bin/bash \
    "$BUILD_IMAGE" \
    /opt/ci/shared/container-entrypoint.sh "/opt/ci/$action_script" "$@"
