# Applies a synthetic state to a disposable local Zot registry with the ORAS backend.
# Prerequisites: podman running with a working local machine; dist/gh-tofu built
# by `make build`. Never uses real registry credentials or remote state.
# Regenerate with: make demo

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
Type 'export CHECKPOINT_DISABLE=1'
Enter
Type 'DEMO=$(mktemp -d)'
Enter
Type 'mkdir -p "$DEMO/bin" && ln -s "$PWD/dist/gh-tofu" "$DEMO/bin/tofu" && export PATH="$DEMO/bin:$PATH"'
Enter
# Empty auth file: this disposable local registry needs no credentials, and the
# demo must not read any local credential store.
Type 'printf "{\"auths\":{}}\n" > "$DEMO/auth.json" && export REGISTRY_AUTH_FILE="$DEMO/auth.json"'
Enter
Type 'podman rm -f gh-tofu-zot >/dev/null 2>&1 || true'
Enter
Type 'podman run -d --rm --name gh-tofu-zot -p 127.0.0.1::5000 ghcr.io/project-zot/zot:v2.1.21 >/dev/null'
Enter
Type 'PORT=$(podman port gh-tofu-zot 5000/tcp | head -n1); PORT=${PORT##*:}'
Enter
Type 'for i in {1..30}; do curl -fsS "http://127.0.0.1:$PORT/v2/" >/dev/null 2>&1 && break; sleep 1; done'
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
Type 'tofu init'
Enter
Sleep 6s
Type 'tofu apply -auto-approve'
Enter
Sleep 8s
Type 'tofu output'
Enter
Sleep 3s
Type 'tofu history list'
Enter
Sleep 6s

Hide
Type 'podman rm -f gh-tofu-zot >/dev/null 2>&1 || true'
Enter
Type 'rm -rf "$DEMO"'
Enter
Sleep 1s
