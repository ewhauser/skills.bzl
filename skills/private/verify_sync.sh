#!/usr/bin/env bash

set -euo pipefail

if [[ "$#" -ne 4 ]]; then
  echo "usage: $0 <staged_tree> <destination> <manifest> <update_target>" >&2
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
update_target="$4"
workspace_dir="${BUILD_WORKSPACE_DIRECTORY:-$(pwd)}"
destination_dir="${workspace_dir}/${destination_rel}"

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

verify_staged_tree() {
  local staged_dir="$1"
  local synced_dir="$2"
  local staged_path
  local synced_path
  local relative_path

  while IFS= read -r -d '' staged_path; do
    relative_path="${staged_path#"${staged_dir}/"}"
    synced_path="${synced_dir}/${relative_path}"

    if [[ -L "${staged_path}" ]]; then
      if [[ ! -L "${synced_path}" ]] || [[ "$(readlink "${staged_path}")" != "$(readlink "${synced_path}")" ]]; then
        echo "Managed path '${relative_path}' has a stale or missing symlink." >&2
        return 1
      fi
    elif [[ -d "${staged_path}" ]]; then
      if [[ ! -d "${synced_path}" || -L "${synced_path}" ]]; then
        echo "Managed path '${relative_path}' has a stale or missing directory." >&2
        return 1
      fi
    elif [[ -f "${staged_path}" ]]; then
      if [[ ! -f "${synced_path}" || -L "${synced_path}" ]]; then
        echo "Managed path '${relative_path}' has a stale or missing file." >&2
        return 1
      fi
      if ! cmp -s "${staged_path}" "${synced_path}"; then
        echo "Managed path '${relative_path}' is out of date." >&2
        diff -u "${staged_path}" "${synced_path}" >&2 || true
        return 1
      fi
    else
      echo "Managed path '${relative_path}' has an unsupported file type." >&2
      return 1
    fi
  done < <(find "${staged_dir}" -mindepth 1 -print0)
}

if [[ ! -d "${destination_dir}" ]]; then
  echo "${destination_rel} is missing. Run 'bazel run ${update_target}' to create it." >&2
  exit 1
fi
expected="$(mktemp)"
trap 'rm -f "${expected}"' EXIT

grep -v '^$' "${manifest}" | LC_ALL=C sort > "${expected}"

while IFS= read -r skill; do
  [[ -z "${skill}" ]] && continue
  if [[ ! -d "${destination_dir}/${skill}" ]]; then
    echo "Managed skill '${skill}' is missing. Run 'bazel run ${update_target}'." >&2
    exit 1
  fi
  staged_skill_dir="$(resolve_staged_skill_dir "${skill}")" || {
    echo "Managed skill '${skill}' is missing from the staged tree. Run 'bazel run ${update_target}'." >&2
    exit 1
  }
  if ! verify_staged_tree "${staged_skill_dir}" "${destination_dir}/${skill}"; then
    echo "Managed skill '${skill}' is out of date. Run 'bazel run ${update_target}'." >&2
    exit 1
  fi
done < "${expected}"
