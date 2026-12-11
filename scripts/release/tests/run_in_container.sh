#!/usr/bin/env bash
# Run the offline release tests (release.sh + broker/CLI unit tests) in a small disposable Linux
# container (Windows has no flock/setsid/GNU coreutils). Streams the scripts in with tar.
#   bash scripts/release/tests/run_in_container.sh
set -euo pipefail
cd "$(dirname "$0")/../../.."
tar -c scripts/release scripts/deploy infrastructure/docker-compose.notification-release.example.yml \
  | MSYS_NO_PATHCONV=1 docker run --rm -i --memory 512m debian:12-slim bash -c '
  set -e
  apt-get update -qq >/dev/null && apt-get install -y -qq python3 openssh-client >/dev/null
  mkdir /work && cd /work && tar -x && find . -name "*.sh" -exec sed -i "s/\r$//" {} +
  bash scripts/release/tests/test_release_sh.sh
  python3 -m unittest discover -s scripts/deploy/automation/tests 2>&1 | tail -3'
