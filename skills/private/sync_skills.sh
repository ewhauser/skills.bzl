#!/usr/bin/env bash

set -euo pipefail

if [[ "$#" -ne 3 ]]; then
  echo "usage: $0 <staged_tree> <destination> <manifest>" >&2
  exit 1
fi

resolve_input_path() {
  local candidate="$1"
  local normalized="$1"
  local script_dir

  if [[ "${normalized}" == ./* ]]; then
    normalized="${normalized#./}"
  fi

  if [[ -n "${RUNFILES_DIR:-}" && -e "${RUNFILES_DIR}/_main/${normalized}" ]]; then
    candidate="${RUNFILES_DIR}/_main/${normalized}"
    if [[ -d "${candidate}" ]]; then
      candidate="$(cd "${candidate}" && pwd -P)"
    else
      candidate="$(cd "$(dirname "${candidate}")" && pwd -P)/$(basename "${candidate}")"
    fi
    echo "${candidate}"
    return 0
  fi

  script_dir="$(cd "$(dirname "$0")" && pwd)"
  if [[ -e "${script_dir}.runfiles/_main/${normalized}" ]]; then
    candidate="${script_dir}.runfiles/_main/${normalized}"
    if [[ -d "${candidate}" ]]; then
      candidate="$(cd "${candidate}" && pwd -P)"
    else
      candidate="$(cd "$(dirname "${candidate}")" && pwd -P)/$(basename "${candidate}")"
    fi
    echo "${candidate}"
    return 0
  fi

  if [[ -e "${candidate}" ]]; then
    if [[ -d "${candidate}" ]]; then
      candidate="$(cd "${candidate}" && pwd -P)"
    else
      candidate="$(cd "$(dirname "${candidate}")" && pwd -P)/$(basename "${candidate}")"
    fi
    echo "${candidate}"
    return 0
  fi

  return 1
}

staged_tree="$(resolve_input_path "$1")"
destination_rel="$2"
manifest="$(resolve_input_path "$3")"
workspace_dir="${BUILD_WORKSPACE_DIRECTORY:-$(pwd)}"
destination_dir="${workspace_dir}/${destination_rel}"

if [[ ! -d "${staged_tree}" ]]; then
  echo "staged skills tree not found: ${staged_tree}" >&2
  exit 1
fi

mkdir -p "${destination_dir}"

resolve_staged_skill_dir() {
  local skill="$1"
  local candidate=""

  if [[ -d "${staged_tree}/${skill}" ]]; then
    echo "${staged_tree}/${skill}"
    return 0
  fi

  while IFS= read -r path; do
    [[ -z "${path}" ]] && continue
    if [[ -n "${candidate}" ]]; then
      echo "multiple staged directories found for skill '${skill}'" >&2
      return 1
    fi
    candidate="${path}"
  done < <(find "${staged_tree}" -type d -name "${skill}" | LC_ALL=C sort)

  if [[ -z "${candidate}" ]]; then
    return 1
  fi

  echo "${candidate}"
}

merge_staged_tree() {
  local staged_dir="$1"
  local synced_dir="$2"
  local staged_path
  local synced_path

  if [[ -L "${synced_dir}" || ( -e "${synced_dir}" && ! -d "${synced_dir}" ) ]]; then
    chmod u+rw "${synced_dir}" 2>/dev/null || true
    rm -f "${synced_dir}"
  fi
  mkdir -p "${synced_dir}"
  chmod u+rwx "${synced_dir}" 2>/dev/null || true

  while IFS= read -r -d '' staged_path; do
    synced_path="${synced_dir}/${staged_path##*/}"

    if [[ -L "${staged_path}" ]]; then
      if [[ -e "${synced_path}" || -L "${synced_path}" ]]; then
        chmod -R u+rwX "${synced_path}" 2>/dev/null || true
        rm -rf "${synced_path}"
      fi
      cp -P "${staged_path}" "${synced_path}"
    elif [[ -d "${staged_path}" ]]; then
      merge_staged_tree "${staged_path}" "${synced_path}"
    else
      if [[ -e "${synced_path}" || -L "${synced_path}" ]]; then
        chmod -R u+rwX "${synced_path}" 2>/dev/null || true
        rm -rf "${synced_path}"
      fi
      cp -p "${staged_path}" "${synced_path}"
    fi
  done < <(find "${staged_dir}" -mindepth 1 -prune -print0)
}

declare -a skills=()
while IFS= read -r skill; do
  [[ -z "${skill}" ]] && continue
  skills+=("${skill}")
done < <(grep -v '^$' "${manifest}" | LC_ALL=C sort)

for skill in "${skills[@]}"; do
  skill_src="$(resolve_staged_skill_dir "${skill}")" || {
    echo "expected staged skill directory missing for skill '${skill}' under ${staged_tree}" >&2
    exit 1
  }
  skill_dest="${destination_dir}/${skill}"
  merge_staged_tree "${skill_src}" "${skill_dest}"
  chmod -R u+rwX "${skill_dest}" 2>/dev/null || true
done
