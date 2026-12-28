# Applies encrypted state to a disposable local Git repository and shows workspace isolation.
# Requires Git and an installed gh-tofu v1.13.14 extension. No extension changes.
# The passphrase is synthetic; a real setup exports its own TF_VAR_passphrase.
# Regenerate with: make demo

Require gh
Require git

Set Shell "zsh"
Set Width 1400
Set Height 600
Set FontSize 14
Set Theme "OneHalfDark"
Output "docs/assets/git.gif"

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
Type 'cleanup() { rm -rf "$DEMO"; }; trap cleanup EXIT; mkdir -p "$DEMO/work"'
Enter
Type 'unset $(git rev-parse --local-env-vars); git init -q --bare "$DEMO/state.git" || exit 1'
Enter
# Synthetic passphrase for the recording only (OpenTofu requires at least 16 characters).
Type 'export TF_VAR_passphrase=demo-only-passphrase-123'
Enter
Type 'cat > "$DEMO/work/main.tf" <<EOF'
Enter
Type 'variable "passphrase" {'
Enter
Type '  type      = string'
Enter
Type '  sensitive = true'
Enter
Type '}'
Enter
Type ''
Enter
Type 'resource "terraform_data" "workspace" {'
Enter
Type '  input = terraform.workspace'
Enter
Type '}'
Enter
Type ''
Enter
Type 'output "workspace" {'
Enter
Type '  value = terraform.workspace'
Enter
Type '}'
Enter
Type 'EOF'
Enter
Type 'cat > "$DEMO/work/backend.tf" <<EOF'
Enter
Type 'terraform {'
Enter
Type '  backend "git" {'
Enter
Type '    repository = "file://$DEMO/state.git"'
Enter
Type '  }'
Enter
Type ''
Enter
Type '  encryption {'
Enter
Type '    key_provider "pbkdf2" "demo" {'
Enter
Type '      passphrase = var.passphrase'
Enter
Type '    }'
Enter
Type '    method "aes_gcm" "demo" {'
Enter
Type '      keys = key_provider.pbkdf2.demo'
Enter
Type '    }'
Enter
Type '    state {'
Enter
Type '      method = method.aes_gcm.demo'
Enter
Type '    }'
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

Type 'echo "Demo only: export your own TF_VAR_passphrase (16+ chars) in real use."'
Enter
Sleep 1s
Type 'cd "$DEMO/work"'
Enter
Sleep 500ms
Type 'cat backend.tf'
Enter
Sleep 2s
Type 'gh tofu init'
Enter
Sleep 4s
Type 'gh tofu apply -auto-approve'
Enter
Sleep 5s
Type 'gh tofu output'
Enter
Sleep 2s
Type 'gh tofu workspace new dev'
Enter
Sleep 2s
Type 'gh tofu apply -auto-approve'
Enter
Sleep 5s
Type 'gh tofu output'
Enter
Sleep 2s
Type 'gh tofu workspace list'
Enter
Sleep 2s
Type 'gh tofu history list'
Enter
Sleep 4s

Hide
Type 'cleanup; trap - EXIT'
Enter
Sleep 1s
