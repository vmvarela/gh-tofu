# Usage reference

[Back to gh-tofu](../README.md). For the quick start, start with the README.
This page collects the full configuration and installation reference.

## Forms

- **GitHub CLI extension**: `gh tofu`.
- **Standalone executable**: `gh-tofu`, from the release assets.
- **Optional `tofu` command**: a symlink to `gh-tofu`, created by you.

## Install

### GitHub CLI extension

```sh
gh extension install vmvarela/gh-tofu
```

The extension uses the release asset for your platform, including Windows.

### Installer script (Linux and macOS, amd64 and arm64)

```sh
curl -sSfL https://raw.githubusercontent.com/vmvarela/gh-tofu/master/scripts/install.sh | sh
```

- Installs only `gh-tofu` into `INSTALL_DIR` (default `/usr/local/bin`). Use a writable
  directory if you do not have root access.
- Installs the latest stable release by default. Set `VERSION` to pin a version, for example `VERSION=1.13.14`.
- Verifies the download against `sha256sums.txt` before installing.

```sh
curl -sSfL https://raw.githubusercontent.com/vmvarela/gh-tofu/master/scripts/install.sh | INSTALL_DIR="$HOME/.local/bin" sh
```

### Standalone binary

Download `gh-tofu-<os>-<arch>` (or `gh-tofu-windows-amd64.exe`) from
[Releases](https://github.com/vmvarela/gh-tofu/releases) and check it against `sha256sums.txt`. Then make it executable and put it on your `PATH`.

Verify the downloaded release asset's provenance attestation with GitHub CLI:

```sh
gh attestation verify <asset> --repo vmvarela/gh-tofu
```

This requires GitHub CLI v2.67.0 or newer.

Optional `tofu` command:

```sh
ln -s gh-tofu tofu
```

### GitHub Action (Linux and macOS runners)

The composite action installs `gh-tofu` and adds it to `PATH`. It does not run OpenTofu,
configure state, or handle credentials.

```yaml
- uses: vmvarela/gh-tofu@cb57165921a95ac99a850f9b15853b3e02d01361 # v1.13.14
  with:
    version: "1.13.14"        # optional; empty installs the latest stable release
    install-dir: ""          # optional; empty uses $RUNNER_TEMP/gh-tofu-bin, which later steps in the job reuse
```

Pin the action to the commit corresponding to the selected release and keep `version` in sync.

## First run

`gh tofu init` in an interactive terminal offers to set up a state backend when the
root module has no `backend` or `cloud` block:

1. It asks whether to set up the backend. The default is no, and declining writes no file.
2. It asks which backend to use — `oras` or `git`; the default is `oras`.
3. It asks for the repository, pre-filled with a suggestion when `origin` is a
   `github.com` HTTPS or SSH URL. For ORAS the suggestion is
   `ghcr.io/<owner>/<repo>-tfstate`, plus the module's subdirectory inside the
   repository. For git it preserves the origin's form:
   `https://github.com/<owner>/<repo>-tfstate(.git)` or
   `git@github.com:<owner>/<repo>-tfstate.git`; in a submodule it puts the module prefix in the
   generated `state` attribute. Edit it before accepting. Other hosts, host aliases
   and GitHub Enterprise URLs produce no suggestion.
4. It writes `backend.tf` in the working directory, or `backend.gh-tofu.tf`,
   `backend.gh-tofu-2.tf` and so on when that name is taken. Existing files are never
   overwritten. An invalid location fails immediately without writing a file.

OpenTofu then runs its normal backend migration and confirmation prompts. gh-tofu does
not inspect, copy, delete or change state itself. If init or migration fails, the
generated file is kept so you can fix the error and run `gh tofu init` again.

The assistant is skipped when a `backend` or `cloud` block already exists, and in
non-interactive use: no terminal, `-input=false`, `TF_INPUT=0`, `-backend=false`,
`-json`, `-backend-config`, or `-force-copy`. CI must configure the backend explicitly.

> A directory configured with either backend requires gh-tofu. Stock Terraform and
> OpenTofu do not include these backends.

## Migrate an existing state

gh-tofu uses a pinned OpenTofu release. It does not add a backend to the stock
Terraform binary. If you are switching from Terraform, first follow the
[OpenTofu migration guide](https://opentofu.org/docs/intro/migration/) for your
version, keeping the existing providers and backend until the initial plan is
understood. Encrypted OpenTofu state and newer Terraform versions are not
universally interchangeable.

1. Stop other writers. Back up the current state (including each workspace)
   and the configuration securely; `state pull` can expose plaintext secrets.
2. With the new backend configured and credentials available, run
   `gh-tofu init -migrate-state` from the already-initialized root module and
   review its prompts. Do not use `-reconfigure` as a migration substitute.
3. Check all migrated workspaces, resource identities, outputs and a no-change
   plan against the actual infrastructure before applying again. Keep the old
   backend and backups until the migration is verified. Record the new state
   lineage and serial: a copy to a new remote backend can create a new lineage
   and restart the serial. Do not mix the old and new state histories.
4. To migrate back, use the same procedure with gh-tofu while it can still
   read the custom backend. Only then return to the stock CLI, if the state
   and configuration are compatible. Never just replace the current state
   with an older snapshot after changes to infrastructure.

With v1.13.14, the local ⇄ Git/ORAS migration was exercised on disposable Git
and OCI fixtures: resource identities and outputs were preserved and plans had
no changes in both directions. Copying to either remote destination created a
new lineage, as did the built-in HTTP backend in the same test. Test your own
backend and workspaces before migrating.

For native encryption, use the
[OpenTofu encryption guide](https://opentofu.org/docs/language/state/encryption/).
Enable encryption before writing sensitive state when possible. Back up keys
separately, and do not assume enabling encryption removes older plaintext snapshots.

## Configure the ORAS backend

The state repository is required. It must be a plain string literal in the HCL backend
block, in the form `<registry>/<repository>`, without a tag or digest. Variables, locals,
functions, and `null` are rejected, and so are values from environment variables such as
`TF_VAR_*`. `-backend-config` cannot set or override it: `init` fails if the block omits
it, or if `-backend-config` supplies it, whether as an argument or in a file. Other options
may still come from `-backend-config`.
In `.tf.json` files, a repository value that contains a `${` or `%{` template sequence is
rejected too, including escaped forms such as `$${`. A plain JSON string is accepted.

```hcl
terraform {
  backend "oras" {
    repository = "ghcr.io/my-org/infra-state"
  }
}
```

Then run the usual workflow:

```sh
gh tofu init
gh tofu plan
gh tofu apply
```


## Authentication (ORAS)

The assistant never asks for or stores a registry token; it only writes the
repository location. For local GHCR use, supply a GitHub token with
`read:packages` / `write:packages` and access to the package (for example a
personal access token (classic), authorized for SSO when required).
See [GitHub's GHCR authentication guide](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry).
Set `GH_TOKEN` securely in the environment or use your authenticated GH CLI
when its token has the required access. Never put tokens in HCL or commits.
In Actions, use the job's `GITHUB_TOKEN` with package write access when possible.

For `ghcr.io`, gh-tofu tries these sources in order and uses the first token it finds:

1. `GH_TOKEN`
2. `GITHUB_TOKEN`
3. `gh auth token --hostname github.com`, run non-interactively with a 10-second limit.
4. OCI/Docker credentials: the registry credentials configured for OpenTofu, Docker-style
   `config.json`, and Docker credential helpers.

If no GitHub token is found, or the `gh` call fails, gh-tofu logs a warning and falls
back to step 4. A rejected token is not retried with other credentials.

For `ghcr.io`, credentials go only over HTTPS to the `ghcr.io` token endpoint and registry
API. During explicit tag deletion they also go to the GitHub Packages API calls that list
and delete that package's versions on `api.github.com`. No other host or path receives them.
Other registries use step 4 only. Their token requests go over HTTPS. With `insecure`,
credentials go only to the registry host.

## GitHub Actions and GHCR example

> State and retained history can contain secrets. Keep the GHCR package
> private; never upload state/plan files as workflow artifacts.

Copyable synthetic example (config + manual workflow, no cloud resources):
[GitHub Actions (GHCR) example](writer-model-and-recovery.md#github-actions-ghcr-example).
Explicit confirmation before apply; permissions `contents: read` +
`packages: write`; package private + Actions access granted on the package
settings. The example never deletes state. Purging needs package-admin access and
permission to delete package versions. GitHub Actions `concurrency` is still scoped to one
repository; see [writer and recovery limits](writer-model-and-recovery.md#oras).

## ORAS backend options

| Option | Default | Meaning |
| --- | --- | --- |
| `repository` | required | OCI repository that holds the state, set only in the HCL backend block. No tag or digest. `-backend-config` and environment variables cannot set it. |
| `compression` | `none` | `none` or `gzip`. |
| `lock_ttl` | `0` | Lock lease in seconds. `0` disables automatic stale-lock clearing. |
| `max_versions` | `0` | Number of tagged state versions to retain. `0` disables tagged history, not every old copy. GHCR does not automatically prune untagged versions or excess tagged history. |
| `max_state_size` | `0` | Maximum state size in bytes. `0` uses the 256 MiB default. |
| `ca_file` | unset | PEM CA bundle to trust for the registry. |
| `insecure` | `false` | Plain HTTP and skipped TLS verification. Use only for local test registries. Rejected for `ghcr.io`. With `insecure`, credentials go only to the registry host. |
| `retry_max`, `retry_wait_min`, `retry_wait_max` | `2`, `1`, `30` | Retries for transient registry errors. These settings do not control lock acquisition: oras-state retries individual steps, and gh-tofu does not retry the whole acquisition. Waits are in seconds. |
| `rate_limit`, `rate_limit_burst` | `0`, `0` | Registry requests per second. `0` disables rate limiting. |

## Git backend

gh-tofu also ships a native `git` backend that stores state as files in a Git
repository, one commit per write. It is a port of the storage and locking core of
[terraform-backend-git](https://github.com/plumber-cd/terraform-backend-git)
(Apache-2.0), without its HTTP daemon: there is no server to run, and state
encryption is left to OpenTofu's native `encryption` block. State history is
the commit history of the state ref: `tofu history list` / `tofu history show`
work through the same generic `statemgr.History` interface as ORAS.

```hcl
terraform {
  backend "git" {
    repository = "https://github.com/my-org/tf-state.git"
    ref        = "main"      # optional, default "main"
    state      = "tfstate"   # optional prefix, default "tfstate"
  }
}
```


`repository` is read from the backend block or `-backend-config`; embedded
credentials in https/file URLs, a query and a fragment are rejected. (The literal-only and
`-backend-config` restrictions described under *Configure the ORAS backend* apply
to ORAS.)
Supported endpoints are `https://`, `ssh://`, scp-like `git@host:path` and
`file://` (or a local path, mainly for tests and air-gapped use). The state
file for workspace `<name>` is `<state>/<name>.tfstate` on branch `<ref>`; an
empty repository or missing ref reads as empty state, and the first write
creates the branch as an orphan root commit.

| Option | Default | Meaning |
| --- | --- | --- |
| `repository` | required | Git repository URL (backend block or `-backend-config`). |
| `ref` | `main` | Branch holding the state files. |
| `state` | `tfstate` | Path prefix inside the repository; one `<workspace>.tfstate` file per workspace. |
| `max_state_size` | `0` | Maximum state size in bytes (`TF_BACKEND_GIT_MAX_STATE_SIZE`). `0` uses the 256 MiB backend default, not a GitHub limit. GitHub blocks files over 100 MiB; choose a lower bound allowing for encryption overhead. |
| `insecure_host_key` | `false` | SSH only: skip `known_hosts` verification. Off is the default. |

Authentication is picked by endpoint scheme on every operation. For HTTPS it
tries `GIT_USERNAME` with `GIT_PASSWORD`/`GIT_PASSWORD_FILE`, then — for
`github.com` only — `GITHUB_TOKEN`/`GITHUB_TOKEN_FILE`, `GH_TOKEN` and
`gh auth token`; tokens are
never sent to other hosts. For SSH it uses ssh-agent when `SSH_AUTH_SOCK` is
set and the agent holds at least one identity; an unreachable or empty agent
falls back to the `SSH_PRIVATE_KEY` path (default `~/.ssh/id_rsa`). A key with
a passphrase needs an agent. `file://` never authenticates, and host keys are
verified against `known_hosts` by default.

Locks live on branches `locks/<state>/<workspace>.tfstate` and are never
deleted; there is no lock TTL — an orphaned lock is cleared with
`tofu force-unlock <LOCK_ID>`. Writes refuse to proceed if the lock was lost.
Commits are unsigned and the backend pushes directly. Rules on the state ref
and `locks/*` must allow direct unsigned fast-forward pushes; do not require
pull requests, signatures or checks that prevent those pushes. Where supported,
keep force-push and branch deletion blocked. Use a dedicated private repository
rather than weakening protections on your code repository. See the
[git section](writer-model-and-recovery.md#git) of *Writer model and
recovery*, including migrating state from the terraform-backend-git daemon.

The first-run `init` assistant offers a choice between the ORAS and git
backends. For a `github.com` origin it suggests the origin's form
(`https://github.com/<owner>/<repo>-tfstate(.git)` or
`git@github.com:<owner>/<repo>-tfstate.git`) and, in a submodule, puts the
module prefix in the generated `state`
attribute. The state repository must already exist — unlike GHCR, GitHub does
not create it on first push; the prompt includes the
`gh repo create <owner>/<name>-tfstate --private` hint.

### Git authentication in CI

A workflow's default `GITHUB_TOKEN` is scoped to its own repository
([GitHub documentation](https://docs.github.com/en/actions/concepts/security/github_token)).
If the state is in a separate private repository, use a GitHub App installation
token scoped to that state repository with Contents read/write, or a suitably
restricted fine-grained PAT. Pass it to gh-tofu as `GITHUB_TOKEN`; it takes
precedence over `GH_TOKEN` for this backend. Keep the workflow's own token
read-only for the source checkout. Do not save an access token in backend HCL.
SSH is also supported with a repository-specific write key and verified host keys.

Different workspaces can take separate locks. For writes sharing a Git state ref,
gh-tofu retries a failed state push only if bounded ancestry proves the workspace
file never changed and the lock is still held. It never retries the apply or
force-pushes. Exhausted retries, changed state or unverified history still
require recovery. Serialize busy branches; use separate repos or distinct refs
**and** state prefixes (lock branch names do not include the ref).
See [writer model and recovery](writer-model-and-recovery.md#git).

GitHub's [file size limit](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-large-files-on-github)
is 100 MiB per file, independent of the backend's limit. State and lock
history also increase repository size over time. Do not use Git LFS as a state
backend workaround.

A git history version is a commit on the state ref where the workspace's
state file exists and changed (walked first-parent from the tip). In
`tofu history` output, `Digest` is the stable commit hash, while `Version`
is a positional ordinal (1 = oldest) that renumbers if history is rewritten.
Listing history fetches the full ref history (Depth 0), which is noticeable
on large state repositories. Deleting a workspace removes its state file but
does not purge history: old blobs stay reachable in `git log` until the
repository history is rewritten.

## State history

For git, history is always the ref's commit history (see *Git backend* above).
For ORAS, with `max_versions` greater than `0`, the backend publishes retained
state versions. You can inspect them without knowing the OCI tag layout:

```sh
gh tofu history list
gh tofu history list --json
gh tofu history show 3
gh tofu history show --json 3
gh tofu history pull --output recovery.tfstate 3
```

- `history list` shows metadata only, never state contents.
- `history show` prints one retained state.
- `history pull` writes one version to a new file with mode `0600`. It never overwrites
  an existing file.

Backends without this capability return a clear error. History is read-only; `history show`
and `history pull` can expose decrypted state. Restore and per-version deletion are not
provided; follow the [recovery guide](writer-model-and-recovery.md) before restoring a snapshot.

## Purging unused GHCR package versions

`ghcr.io` rejects OCI manifest deletion, so `max_versions` cannot prune anything there:
every state write, lock and unlock leaves the previous package version untagged.
`gh tofu oras purge` deletes those leftovers in place. The repository keeps its name, so
there is no HCL change and no `init -reconfigure`.

```sh
gh tofu oras purge          # dry run: lists what would be deleted
gh tofu oras purge -apply   # deletes the listed versions
```

Candidates are versions with no tags and older than ten minutes, plus retained history
beyond `max_versions`. The command refuses to run while a lock is live, always keeps at
least one tagged version (GHCR rejects deleting the last one), re-reads the live tag set
right before deleting, and verifies the surviving state, marker and history manifests
afterwards.

It only works on `ghcr.io` and needs permission to delete package versions
(for a classic PAT, `delete:packages`) plus admin access to the package.
A routine `plan`/`apply` token normally has less access, so purge is explicit.
Lock detection is cooperative: drain the writers before `-apply`.

## Data safety and limits (ORAS)

Follow the [writer model and recovery](writer-model-and-recovery.md#oras)
for the supported writer model, lock expiry, ambiguous writes, and recovery.
Retention is best-effort on other OCI registries; on GHCR it is not automatic.

Do not retry an entire state/workspace delete blindly: another process may have
published state in the meantime. On GHCR, oras-state can retry deletion of the
**same package version ID**, up to three attempts on HTTP 404. Inspect the
registry before retrying an operation that reported an error.

## Tests and recordings

Normal CI runs a synthetic lifecycle against a local Zot registry and a local
bare Git repository. The tests use the CLI, not an external cloud provider.
Run them locally with `make e2e-oras` (Docker) and `make e2e-git` (Git).
The ORAS and Git VHS recordings use disposable local storage; see
[ORAS tape](demos/oras.tape) and [Git tape](demos/git.tape).
Regenerate with `make demo` using an already installed gh-tofu extension (v1.13.14),
VHS, Git, and a running Podman machine where needed. The tapes do not install,
upgrade or remove your extension; they use disposable fixtures only.

### Live GHCR CLI lifecycle test

The normal `verify` workflow uses a disposable local registry. To test the CLI against GHCR, run the `GHCR CLI lifecycle` workflow manually from `master` and set `run_ghcr_e2e` to `true`. It rejects other repositories and refs, and gives package-write permission only to this job.

Before the first run, configure the test package `ghcr.io/vmvarela/gh-tofu-e2e` for this repository and create a separate `gh-tofu-e2e-anchor` workspace. The workflow must have package-admin access to delete package versions; `packages: write` alone is not enough. Keep the anchor intact. The test uses synthetic state in a unique run-and-attempt workspace; never point it at a real state repository.

Cleanup removes only the run's tagged workspace; it does not delete the package. GHCR may retain untagged package versions and does not prune this history. The job fails and reports the package, workspace and run IDs if it cannot confirm workspace deletion. Do not delete the whole package to clean up a run.

Record the Actions URL and confirmed cleanup outcome in a private operational note or a suitable issue. Do not include state contents or credentials.
