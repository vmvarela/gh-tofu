# Applies synthetic state to a disposable local Zot registry with the ORAS backend.
# Requires Podman and an installed gh-tofu v1.13.14 extension. No extension changes.
# Never uses real remote state. Regenerate with: make demo

Require gh
Require podman
Require curl

Set Shell "zsh"
Set Width 1400
Set Height 600
Set FontSize 14
Set Theme "OneHalfDark"
Output "docs/assets/oras.gif"

Hide
Type 'PROMPT="demo %# "'
Enter
Type 'export GH_NO_UPDATE_NOTIFIER=1'
Enter
Type 'export GH_NO_EXTENSION_UPDATE_NOTIFIER=1'
Enter
Type 'gh tofu version | head -n 1 | grep -Fx "OpenTofu v1.13.14" >/dev/null || exit 1'
Enter
Type 'export CHECKPOINT_DISABLE=1; unset TF_DATA_DIR TF_WORKSPACE TF_ENCRYPTION'
Enter
Type 'DEMO=$(mktemp -d) || exit 1'
Enter
Type 'unset TF_CLI_ARGS TF_CLI_ARGS_init TF_CLI_ARGS_apply TF_CLI_ARGS_output TF_CLI_ARGS_workspace TF_CLI_ARGS_history; export TF_IN_AUTOMATION=1 TF_CLI_CONFIG_FILE="$DEMO/tofurc"; touch "$TF_CLI_CONFIG_FILE"'
Enter
# Empty auth file: this disposable local registry needs no credentials, and the
# demo must not read any local credential store.
Type 'printf "{\"auths\":{}}\n" > "$DEMO/auth.json" && export REGISTRY_AUTH_FILE="$DEMO/auth.json"'
Enter
Type 'CONTAINER=""; cleanup() { [ -z "$CONTAINER" ] || podman rm -f "$CONTAINER" >/dev/null 2>&1 || true; rm -rf "$DEMO"; }; trap cleanup EXIT'
Enter
Type 'CONTAINER=$(podman run -d --rm -p 127.0.0.1::5000 ghcr.io/project-zot/zot:v2.1.21) || exit 1'
Enter
Type 'PORT=$(podman port "$CONTAINER" 5000/tcp | head -n1); PORT=${PORT##*:}'
Enter
Type 'for i in {1..30}; do curl -fsS "http://127.0.0.1:$PORT/v2/" >/dev/null 2>&1 && break; sleep 1; done; curl -fsS "http://127.0.0.1:$PORT/v2/" >/dev/null || exit 1'
Enter
Type 'cat > "$DEMO/main.tf" <<EOF'
Enter
Type 'resource "terraform_data" "demo" {'
Enter
Type '  input = "hello from ORAS"'
Enter
Type '}'
Enter
Type ''
Enter
Type 'output "value" {'
Enter
Type '  value = terraform_data.demo.output'
Enter
Type '}'
Enter
Type 'EOF'
Enter
Type 'cat > "$DEMO/backend.tf" <<EOF'
Enter
Type 'terraform {'
Enter
Type '  backend "oras" {'
Enter
Type '    repository   = "127.0.0.1:$PORT/gh-tofu-demo"'
Enter
Type '    insecure     = true'
Enter
Type '    max_versions = 5'
Enter
Type '  }'
Enter
Type '}'
Enter
Type 'EOF'
Enter
Type 'clear'
Enter
Sleep 300ms
Show

Type 'cd "$DEMO"'
Enter
Sleep 500ms
Type 'cat backend.tf'
Enter
Sleep 2s
Type 'gh tofu init'
Enter
Sleep 6s
Type 'gh tofu apply -auto-approve'
Enter
Sleep 8s
Type 'gh tofu output'
Enter
Sleep 3s
Type 'gh tofu history list'
Enter
Sleep 6s

Hide
Type 'cleanup; trap - EXIT'
Enter
Sleep 1s
