#!/bin/bash
#
# CLI runner wrapper
#

#
# CLI tool wrapper
#
run() {
  # extract repository name
  export CWD="$(basename $(dirname $(realpath "${0}")))"

  # extract Docker GID from the system
  export DOCKER_GID=$(getent group docker | cut -d: -f3)

  # construct container image string
  export CONTAINER_IMAGE_REGISTRY="ghcr.io" # docker.io
  export CONTAINER_IMAGE_NAMESPACE="stefanbosak" # developmententity
  export CONTAINER_IMAGE_NAME="${CWD}"
  export CONTAINER_IMAGE_TAG="initial"
  export CONTAINER_IMAGE="${CONTAINER_IMAGE_REGISTRY}/${CONTAINER_IMAGE_NAMESPACE}/${CONTAINER_IMAGE_NAME}:${CONTAINER_IMAGE_TAG}"

  # check prerequisite - Docker
  if [ -z "$(which docker)" ]; then
      echo "Docker is missing, terminating..."
      exit 1
  fi

  # check prerequisite - cosign
  if [ ! -z "$(which cosign)" ]; then
    export CONTAINER_IMAGE_DIGEST=$(docker buildx imagetools inspect "${CONTAINER_IMAGE}" --format '{{json .}}' | jq -r '.manifest.digest')

    cosign verify \
      --certificate-identity-regexp="https://github\.com/${CONTAINER_IMAGE_NAMESPACE}/${CONTAINER_IMAGE_NAME}/\.github/workflows/.*" \
      --certificate-oidc-issuer="https://token.actions.githubusercontent.com" \
      "${CONTAINER_IMAGE}@${CONTAINER_IMAGE_DIGEST}" > /dev/null 2>&1

    if [ ${?} -ne 0 ]; then
      echo "Signature for container image ${CONTAINER_IMAGE} is not valid, terminating..."
      exit 1
    fi
  fi

  TOOL=${CWD/-cli/}
  TOOL_ARGS=("")
  TOOL_VENDOR="augment"

  # docker options and limits
  CPU_LIMIT="$(($(nproc) / 2 + 1))"
  MEMORY_LIMIT="$(($(free -k | awk '/^Mem:/{print $NF}')/2))k"
  PID_LIMIT=500

  if [ -e "/dev/dri" ]; then
    GPU_OPTIONS='all,"capabilities=gpu"'
    GPU_ARGS=(--gpus "${GPU_OPTIONS}")
  fi

  # pull up-to-date image and start CLI tool
  docker run --init --quiet --rm -it --pull=always \
    --shm-size=1G \
    --cap-drop=ALL \
    --ulimit core=0 \
    --security-opt no-new-privileges \
    --name="${TOOL}" \
    --cpus="${CPU_LIMIT}" \
    --memory="${MEMORY_LIMIT}" \
    --memory-swap="${MEMORY_LIMIT}" \
    --memory-reservation="256M" \
    "${GPU_ARGS[@]}" \
    --pids-limit=${PID_LIMIT} \
    --group-add "${DOCKER_GID}" \
    --env-file "${HOME}/.${TOOL_VENDOR}/.env" \
    -v /var/run/docker.sock:/var/run/docker.sock \
    -v "${HOME}/.${TOOL_VENDOR}:/home/${USER}/.${TOOL_VENDOR}" \
    -v "${HOME}/workspace:/workspace" \
    -v "${HOME}/.docker:/home/${USER}/.docker:ro" \
    -v "${HOME}/.docker/mcp:/home/${USER}/.docker/mcp" \
    -w "/workspace" \
    "${CONTAINER_IMAGE}" \
    "${TOOL}" "${TOOL_ARGS[@]}" "${@}"
}

# run
run "${@}"
