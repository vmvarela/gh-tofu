# Installs the gh tofu extension from GitHub and prints its version.
# Prerequisites: gh authenticated (gh auth status); uninstalls any existing
# vmvarela/gh-tofu extension before recording the real install.
# Regenerate with: make demo

Require gh

Set Shell "zsh"
Set Width 1400
Set Height 600
Set FontSize 14
Set Theme "OneHalfDark"
Output "docs/assets/install.gif"

Hide
Type 'PROMPT="demo %# "'
Enter
Type 'gh extension remove tofu >/dev/null 2>&1 || true'
Enter
Sleep 1s
Type 'clear'
Enter
Sleep 300ms
Show

Type 'gh extension install vmvarela/gh-tofu'
Enter
# The extension download takes ~30s here; raise this if your connection is slower
Sleep 38s
Type 'gh tofu version'
Enter
Sleep 4s
