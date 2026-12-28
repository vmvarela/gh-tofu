#!/usr/bin/env bash
set -Eeuo pipefail
trap 'echo "ERROR: Git E2E failed at line $LINENO" >&2' ERR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GH_TOFU_BIN="${GH_TOFU_BIN:-$ROOT/dist/gh-tofu}"
[[ -x "$GH_TOFU_BIN" ]] || { echo "ERROR: gh-tofu binary not found: $GH_TOFU_BIN" >&2; exit 1; }

WORK="$(mktemp -d)"
REPO="$WORK/state.git"
WRITER="$WORK/writer"
READER="$WORK/reader"
HOLDER_PID=""
cleanup() {
  local status=$?
  if [[ -n "$HOLDER_PID" ]]; then
    touch "$WORK/release"
    wait "$HOLDER_PID" || true
  fi
  if [[ "$status" -ne 0 ]]; then
    for log in "$WORK/"*.log; do
      [[ ! -f "$log" ]] || cat "$log" >&2
    done
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Keep the fixture independent of an operator's CLI configuration and workspace.
unset TF_DATA_DIR TF_WORKSPACE TF_ENCRYPTION
while IFS= read -r name; do unset "$name"; done < <(git rev-parse --local-env-vars)
for name in ${!TF_CLI_ARGS@} ${!TF_BACKEND_GIT_@}; do unset "$name"; done
export TF_IN_AUTOMATION=1 CHECKPOINT_DISABLE=1 TF_CLI_CONFIG_FILE="$WORK/tofurc"
touch "$TF_CLI_CONFIG_FILE"
export GH_TOFU_E2E_GATE=""
git init --quiet --bare --initial-branch=main "$REPO"
mkdir "$WRITER" "$READER"
python3 - "$REPO" > "$WRITER/main.tf" <<'PY'
import json
import sys
print('terraform {\n  backend "git" {\n    repository = ' + json.dumps(sys.argv[1]) + '\n  }\n}')
PY
cat >> "$WRITER/main.tf" <<'HCL'
variable "value" {
  type = string
}
resource "terraform_data" "value" {
  input            = var.value
  triggers_replace = [var.value]

  provisioner "local-exec" {
    command = <<-EOT
      if [ -n "$GH_TOFU_E2E_GATE" ]; then
        touch "$GH_TOFU_E2E_GATE/held"
        for i in $(seq 1 60); do
          [ ! -f "$GH_TOFU_E2E_GATE/release" ] || exit 0
          sleep 1
        done
        exit 1
      fi
    EOT
  }
}
output "value" {
  value = terraform_data.value.output
}
HCL
cp "$WRITER/main.tf" "$READER/main.tf"

writer() { "$GH_TOFU_BIN" -chdir="$WRITER" "$@"; }
reader() { "$GH_TOFU_BIN" -chdir="$READER" "$@"; }
apply_value() { writer apply -auto-approve -input=false -no-color "-var=value=$1"; }
tip() { git --git-dir="$REPO" rev-parse refs/heads/main; }

echo "Checking Git state across separate CLI processes"
writer init -input=false -no-color
apply_value one
FIRST_COMMIT="$(tip)"
reader init -input=false -no-color
reader plan -detailed-exitcode -input=false -no-color -var=value=one
[[ "$(reader output -raw value)" == one ]]
apply_value two
SECOND_COMMIT="$(tip)"
[[ "$FIRST_COMMIT" != "$SECOND_COMMIT" ]]
[[ "$(reader output -raw value)" == two ]]

echo "Checking history against the repository's actual commits"
reader history list --json > "$WORK/history.json"
reader history show --json 1 > "$WORK/first.json"
reader history show --json 2 > "$WORK/second.json"
reader history pull --output "$WORK/recovery.tfstate" 1
cp "$WORK/recovery.tfstate" "$WORK/recovery.original"
if reader history pull --output "$WORK/recovery.tfstate" 2 > "$WORK/overwrite.log" 2>&1; then
  echo "ERROR: history pull overwrote an existing file" >&2
  exit 1
fi
grep -Fq "file exists" "$WORK/overwrite.log"
cmp "$WORK/recovery.original" "$WORK/recovery.tfstate"
reader history pull --output "$WORK/recovery-second.tfstate" 2
python3 -I - "$WORK" "$FIRST_COMMIT" "$SECOND_COMMIT" <<'PY'
import json
import pathlib
import stat
import sys

work = pathlib.Path(sys.argv[1])
history = json.loads((work / "history.json").read_text())
assert [(v["version"], v["digest"]) for v in history] == [(1, sys.argv[2]), (2, sys.argv[3])]
assert all("resources" not in v and "outputs" not in v for v in history)

first = json.loads((work / "first.json").read_text())
second = json.loads((work / "second.json").read_text())
assert first["outputs"]["value"]["value"] == "one"
assert second["outputs"]["value"]["value"] == "two"
assert first["lineage"] == second["lineage"] and first["serial"] < second["serial"]

recovery = work / "recovery.tfstate"
assert json.loads(recovery.read_text()) == first
assert json.loads((work / "recovery-second.tfstate").read_text()) == second
assert stat.S_IMODE(recovery.stat().st_mode) == 0o600
PY

echo "Checking that concurrent CLI processes cannot acquire the same lock"
GH_TOFU_E2E_GATE="$WORK" "$GH_TOFU_BIN" -chdir="$WRITER" apply \
  -auto-approve -input=false -no-color -var=value=locked > "$WORK/holder.log" 2>&1 &
HOLDER_PID=$!
for _ in {1..60}; do
  [[ ! -f "$WORK/held" ]] || break
  kill -0 "$HOLDER_PID"
  sleep 0.5
done
[[ -f "$WORK/held" ]]
LOCK_REF="refs/heads/locks/tfstate/default.tfstate:tfstate/default.tfstate.lock"
LOCK_ID="$(git --git-dir="$REPO" show "$LOCK_REF" | python3 -c 'import json,sys; print(json.load(sys.stdin)["ID"])')"
[[ -n "$LOCK_ID" ]]
if reader plan -lock-timeout=0s -input=false -no-color -var=value=locked > "$WORK/lock.log" 2>&1; then
  echo "ERROR: competing plan acquired the lock" >&2
  exit 1
fi
grep -Fq "Error acquiring the state lock" "$WORK/lock.log"
grep -Fq "$LOCK_ID" "$WORK/lock.log"
touch "$WORK/release"
wait "$HOLDER_PID"
HOLDER_PID=""
[[ "$(reader output -raw value)" == locked ]]
reader plan -detailed-exitcode -lock-timeout=0s -input=false -no-color -var=value=locked
if git --git-dir="$REPO" cat-file -e "$LOCK_REF" 2>/dev/null; then
  echo "ERROR: lock remained after successful apply and plan" >&2
  exit 1
fi

echo "Git backend E2E lifecycle passed."
