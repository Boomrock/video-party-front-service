#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

docker_command=(docker)
if ! docker info >/dev/null 2>&1; then
  docker_command=(sudo docker)
fi

if (( $# == 0 )); then
  set -- up --build --detach --wait --wait-timeout 90
fi

exec "${docker_command[@]}" compose --project-name party-video --file compose.yml "$@"
