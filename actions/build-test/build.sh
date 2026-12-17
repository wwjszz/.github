#!/usr/bin/env bash

set -eo pipefail

build_type="${1:-Release}"
run_tests="${2:-true}"
coverage="${3:-false}"
install_artifacts="${4:-false}"

case "$build_type" in
    Debug|Release|RelWithDebInfo)
        ;;
    *)
        echo "Unsupported build type: $build_type" >&2
        exit 1
        ;;
esac

case "$run_tests" in
    true|false)
        ;;
    *)
        echo "run-tests must be true or false." >&2
        exit 1
        ;;
esac

case "$coverage" in
    true|false)
        ;;
    *)
        echo "coverage must be true or false." >&2
        exit 1
        ;;
esac

case "$install_artifacts" in
    true|false)
        ;;
    *)
        echo "install must be true or false." >&2
        exit 1
        ;;
esac

echo "Initializing the project..."
git_setup --clean
# 如果不要求发布，不会要求必须全部都是预编译包
if [[ "${REQUIRE_NEXUS:-false}" == "true" ]]; then
    : "${STAR_NEXUS_URL:?STAR_NEXUS_URL is required}"
    : "${STAR_NEXUS_REPO:?STAR_NEXUS_REPO is required}"

    git_setup --require-nexus
else
    git_setup
fi

if [[ ! -f ./build.sh || ! -x ./build.sh ]]; then
    echo "Project build.sh is missing or not executable." >&2
    exit 1
fi

args=(-t "$build_type")

if [[ "$coverage" == "true" ]]; then
    args+=(-Cu)
elif [[ "$run_tests" == "true" ]]; then
    args+=(-u)
else
    args+=(-b)
fi

if [[ "$install_artifacts" == "true" ]]; then
    args+=(-i)
fi

echo "Running ./build.sh ${args[*]}"
./build.sh "${args[@]}"
