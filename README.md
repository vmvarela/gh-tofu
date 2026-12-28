# gh-tofu

**Remote OpenTofu state, using only GitHub.**

Store your Terraform/OpenTofu infrastructure state in a private GitHub Container
Registry (GHCR) package or a private Git repository. No S3 bucket, database,
dedicated state server or additional cloud storage service to provision.

gh-tofu is an independent distribution of [OpenTofu](https://opentofu.org/), with
two extra state backends. Keep your usual configurations, providers and
`init` / `plan` / `apply` workflow. Use gh-tofu wherever you use one of these
backends: stock Terraform and OpenTofu cannot open them directly.

[Download v1.13.14](https://github.com/vmvarela/gh-tofu/releases/tag/v1.13.14)
· [Usage reference](docs/usage.md) · [Writer model and recovery](docs/writer-model-and-recovery.md)

## Quick start (GHCR)

Authenticate with [GitHub CLI](https://cli.github.com/) first. Your token needs
package read/write access ([authentication details](docs/usage.md#authentication-oras)).
Install the extension:

```sh
gh extension install vmvarela/gh-tofu
```

Create a directory for this example and save the following as `main.tf`.
Replace `OWNER` with your GitHub user or organization. Use a new private package
name; verify its visibility before storing any real state.

```hcl
terraform {
  backend "oras" {
    repository = "ghcr.io/OWNER/gh-tofu-demo-state"
  }
}

resource "terraform_data" "example" {
  input = "Hello, GitHub!"
}

output "message" {
  value = terraform_data.example.output
}
```

```sh
gh tofu init
gh tofu plan
gh tofu apply
gh tofu output -raw message
```

Expected output: `Hello, GitHub!`. The example creates no cloud resources;
the state is stored in GHCR. The first write can create the package if your
credentials and organization settings permit it.

![ORAS backend demo using a disposable local registry](docs/assets/oras.gif)

*Recording uses a local registry to keep the demonstration reproducible; the
example above uses GitHub itself.*

## Choose your backend

| | ORAS (recommended for GitHub Actions) | Git |
| --- | --- | --- |
| Storage | Private GHCR package | Private Git repository |
| Setup | Package access, no state repo to create | Create a state repo first |
| Authentication in CI | `GITHUB_TOKEN` with package write access | Repository-specific write credential |
| History | Optional retained versions; explicit GHCR cleanup | Git commits; retained until history is rewritten |
| Concurrency | Serialize writers per state | Bounded retries on unrelated changes; serialize busy branches |

Both backends support state locking, workspaces and read-only history. Both work
with compatible non-GitHub servers too. [Limits and recovery](docs/writer-model-and-recovery.md).

## Prefer Git?

Create a dedicated private state repository on GitHub (change `OWNER`):

```sh
gh repo create OWNER/gh-tofu-demo-state --private
```

Instead of the ORAS backend block above, use:

```hcl
terraform {
  backend "git" {
    repository = "https://github.com/OWNER/gh-tofu-demo-state.git"
  }
}
```

Run the same `init`, `plan` and `apply` workflow. Your credentials must grant
write access to the state repository. The backend creates its state branch
on the first write.

![Git backend demo with encrypted state and workspace isolation](docs/assets/git.gif)

*Recording uses a disposable local Git repository.*

## Already using Terraform or OpenTofu?

Use `gh tofu init` in an existing root module without a backend to get an
interactive setup prompt. For an existing state, follow the
[migration guide](docs/usage.md#migrate-an-existing-state), including a backup
and a no-change plan. Terraform compatibility follows the pinned OpenTofu release;
do not assume all Terraform versions or encrypted states are interchangeable.

## GitHub Actions and other installation options

Install the binary in a Linux or macOS Actions job:

```yaml
- uses: vmvarela/gh-tofu@cb57165921a95ac99a850f9b15853b3e02d01361 # v1.13.14
  with:
    version: "1.13.14"
```

See the complete [GHCR workflow](docs/writer-model-and-recovery.md#github-actions-ghcr-example),
[Git authentication in CI](docs/usage.md#git-authentication-in-ci), or
[standalone installation](docs/usage.md#install) for Linux, macOS and Windows.

## Protect your state

- Keep the package or repository private; state, plans and history may contain secrets.
- Use [OpenTofu state encryption](https://opentofu.org/docs/language/state/encryption/)
  when appropriate and retain a secure backup of the key.
- Use one active writer per state. ORAS locks are cooperative, not strict
  distributed fencing. Git retries proven unrelated branch advances, but writes can still conflict.
- Deletion is not a purge of historical data. Review the
  [writer model and recovery](docs/writer-model-and-recovery.md) before production use.

## More information

- [Usage reference](docs/usage.md): installation, migration, authentication,
  configuration, history, cleanup and tests.
- [Writer model and recovery](docs/writer-model-and-recovery.md): operational
  guarantees and troubleshooting.
- [Report a problem or suggest an improvement](https://github.com/vmvarela/gh-tofu/issues).

gh-tofu is independent of GitHub and OpenTofu. See [LICENSE](LICENSE).
