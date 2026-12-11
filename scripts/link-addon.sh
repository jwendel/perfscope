#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
    echo "Usage: $0 <path-to-WoW/_forever_/Interface/AddOns> [--copy]" >&2
    exit 1
fi

ADDONS_DIR="$1"
MODE="${2:---symlink}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${REPO_ROOT}/PerfScope"
DEST_DIR="${ADDONS_DIR}/PerfScope"

if [[ ! -d "${ADDONS_DIR}" ]]; then
    echo "Error: AddOns directory does not exist: ${ADDONS_DIR}" >&2
    exit 1
fi

if [[ "${MODE}" == "--copy" ]]; then
    rm -rf "${DEST_DIR}"
    cp -r "${SRC_DIR}" "${DEST_DIR}"
    echo "Copied ${SRC_DIR} -> ${DEST_DIR}"
else
    if [[ -L "${DEST_DIR}" ]]; then
        rm "${DEST_DIR}"
    elif [[ -e "${DEST_DIR}" ]]; then
        echo "Error: ${DEST_DIR} already exists and is not a symlink. Remove it or pass --copy." >&2
        exit 1
    fi
    ln -s "${SRC_DIR}" "${DEST_DIR}"
    echo "Symlinked ${DEST_DIR} -> ${SRC_DIR}"
fi
