# shellcheck shell=bash
# Sourced by build.sh, verify.sh and update-oras-state.sh after ROOT is set.
# Loads the ordered patch list into PATCHES.

if [[ ! -f "$ROOT/patches/patches.list" ]]; then
  echo "ERROR: missing patch list: $ROOT/patches/patches.list" >&2
  exit 1
fi

PATCHES=()
while IFS= read -r patch_name || [[ -n "$patch_name" ]]; do
  if [[ -z "$patch_name" || "$patch_name" == \#* ]]; then
    continue
  fi
  PATCHES+=("$ROOT/patches/$patch_name")
done <"$ROOT/patches/patches.list"
if [[ ${#PATCHES[@]} -eq 0 ]]; then
  echo "ERROR: patches/patches.list lists no patches" >&2
  exit 1
fi
