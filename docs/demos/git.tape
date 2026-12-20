# Applies encrypted state to a disposable local git repository and shows
# workspace isolation with the git backend.
# Prerequisites: git. The tape installs the pinned vmvarela/gh-tofu
# v1.13.12-rc.1 gh extension to record (stable v1.13.12 lacks the git backend;
# remove the pin once a stable release includes it).
# The passphrase is synthetic and demo-only; a real setup exports its own
# TF_VAR_passphrase. Regenerate with: make demo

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
# Pin to the rc because stable v1.13.12 lacks the git backend; drop --pin when a
# stable release includes it.
Type 'gh extension remove tofu >/dev/null 2>&1 || true'
Enter
Type 'gh extension install vmvarela/gh-tofu --pin v1.13.12-rc.1 >/dev/null 2>&1'
Enter
Sleep 90s
Type 'export CHECKPOINT_DISABLE=1'
Enter
Type 'DEMO=$(mktemp -d)'
Enter
Type 'mkdir -p "$DEMO/work"'
Enter
Type 'git init -q --bare "$DEMO/state.git"'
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
Type 'rm -rf "$DEMO"'
Enter
Sleep 1s
