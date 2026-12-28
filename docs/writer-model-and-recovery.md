# Writer model and recovery — `oras` and `git`

At gh-tofu v1.13.14 (`oras` on oras-state v0.7.1), use
**at most one active writer per workspace state** (`apply`, `state push/mv/rm`,
workspace delete publish state). `plan` locks by default (do not use `-lock=false`
as a general workaround); `state pull` and `history *` are read-only and do not lock.
Different workspaces have independent locks. Git retries proven unrelated state-ref
advances, but shared refs can still conflict; serialize busy branches. Never use different workspaces to manage the
same resources independently. Commands below use `gh-tofu` (or `gh tofu`).

|                | `oras`                                          | `git`                                              |
| -------------- | ----------------------------------------------- | -------------------------------------------------- |
| Stores         | OCI manifests/tags in a registry                | `<state>/<ws>.tfstate` files on branch `<ref>`     |
| Lock           | lock manifest tag, generation counter, TTL lease | commit on `locks/…` branch; `.lock` file ⇔ held    |
| Write safety   | lock re-verified before write; tags last-writer-wins; fail closed | lock checked + blob MD5 comparison + fast-forward push; no atomic fencing |
| History        | version tags, `max_versions` (GHCR never prunes) | commits on `<ref>`; never pruned; delete ≠ purge   |
| Serial/lineage | both expose state serial/lineage; `state push` checks incompatible snapshots unless `-force`; remote backend migration can create a new lineage | same |

```mermaid
flowchart LR
    L["Lock"] --> R["Read state"] --> A["Plan / Apply / Push"] --> V{"Verify lock"}
    V -->|"mine"| W["Write state"] --> U["Unlock"]
    V -->|"lost"| E["errored.tfstate<br/>reconcile - do not re-run"]
    P["state pull / history"] -.->|"no lock"| R
```

## ORAS

```
OCI repository (e.g. ghcr.io/<owner>/<repo>-tfstate)
  current-state tag ──► latest snapshot          (mutable: last writer wins)
  version tags ───────► retained history         (max_versions; GHCR: unbounded)
  lock tag ───────────► holder manifest + generation (+ unlocked- marker)
```

No CAS on tags exists upstream ([oras-state#11](https://github.com/vmvarela/oras-state/issues/11)):
the backend narrows races and fails closed — mitigations, not fencing.
Ambiguous registry reply ⇒ error, never blind retry.

```mermaid
sequenceDiagram
    participant A as "Writer A"
    participant R as Registry
    participant B as "Writer B"
    A->>R: publish lock, generation n
    B->>R: publish lock, generation n+1
    A->>R: re-read tag after stability window
    Note over A,B: both may believe they won
    A->>R: verify holder is still A
    Note over A,R: gap - takeover possible between verify and publish
    A->>R: publish state
```

A process that lost its lock refuses to write: `refusing to write state`.

| `lock_ttl` (`TF_BACKEND_ORAS_LOCK_TTL`) | meaning |
| --------------- | ------- |
| `0` (default)   | never expires; cleared only by release or `force-unlock` |
| `> 0`           | expiry stored at acquisition, never renewed; a later `Lock` **by a writer also configured with `lock_ttl > 0`** after expiry may clear + take over; compared to the reader's clock (skew unmodeled) |

Choose a TTL longer than your worst apply: expiry mid-apply ⇒ lock lost.

### External serialization (the lock detects, it does not schedule)

- One active pipeline per state; several pipelines sharing it ⇒ serialize externally across all of them.
- GitHub Actions `concurrency` is repository-scoped (never sees other repos, forks or local runs): key the group by state repo + workspace, `cancel-in-progress: false` for applies; a newly queued run supersedes the pending one, and cancelling an apply mid-run can split it between the infra change and the state write.
- Local writers are invisible to CI: CI-only or announce-and-lock (`-lock-timeout` waits to acquire, it does not fence the holder). Before changing `max_versions`, stop old runners and let retention finish.

### Recovery

| Error string | First step |
| ------------ | ---------- |
| `state is locked` (+ holder info) | confirm idle → `force-unlock <ID>` |
| `refusing to write state: this process no longer holds the state lock` | recover from `errored.tfstate`; do not re-run |
| `mutable OCI tag moved or ambiguous` | inspect remote state first |
| `state published under "…", but publishing version tag "…" failed` | state was published (may since be superseded); audit history |
| `Failed to save state` + `errored.tfstate` | keep a secured copy of remote; verify snapshot, push only if still newest |
| `may remain locked under tag` | inspect lock tag holder ID before force-unlock |
| `… is also tagged` / `ErrForeignAlias` ("alias manifests this operation cannot remove") | nothing was deleted; re-point that tag deliberately, re-run |

```mermaid
flowchart TD
    S["Something failed"] --> Q0{"May remain locked<br/>under tag?"}
    Q0 -->|"yes"| A0["Inspect holder ID first<br/>confirm idle → force-unlock"]
    Q0 -->|"no"| Q1{"Locked by<br/>another writer?"}
    Q1 -->|"yes"| A1["Confirm idle<br/>force-unlock the ID"]
    Q1 -->|"no"| Q2{"Write refused or<br/>save failed?"}
    Q2 -->|"yes"| A2["errored.tfstate: reconcile<br/>remote + real infra first<br/>newest? push : winner's state wins<br/>Never -force over it, never re-run"]
    Q2 -->|"no"| Q3{"Outcome unknown?<br/>(ambiguous tag)"}
    Q3 -->|"yes"| A3["Inspect remote state<br/>No retry, no rollback"]
    Q3 -->|"no"| Q4{"State published but<br/>history copy failed?"}
    Q4 -->|"yes"| A4["history list / pull the version<br/>No re-apply to republish"]
    Q4 -->|"no"| Q5{"Foreign alias tag<br/>blocks a delete?"}
    Q5 -->|"yes"| A5["Re-point the tag deliberately<br/>Never delete by digest"]
    Q5 -->|"no"| A6["Nothing published: inspect real infra,<br/>import missing, then re-run"]
```

Notes the diagram cannot carry: `force-unlock` checks nothing else (GHCR
retags the lock to `unlocked-`); pre-v0.3.1 non-canonical `unlocked-` markers
are repaired by `force-unlock` on oras-state ≥ v0.5.1 (symptom: `unlocked marker tag "…" does not hold a valid unlock marker`) — upgrade, re-run once.
Never force-unlock under a live writer. Keep `errored.tfstate` secured (it is
state), never commit it, delete it after recovery. Partial history: the next write continues
version numbering; missing history stays missing.

### GitHub Actions (GHCR) example

Synthetic only (`terraform_data`); replace `OWNER`, copy the workflow to
`.github/workflows/`, and keep the action SHA and `version:` in sync. Change the
`main` guard if your default branch differs. Explicit `confirm_apply` input
required before apply.

```hcl
terraform {
  backend "oras" {
    repository   = "ghcr.io/OWNER/infra-state"
    max_versions = 0
  }
}
resource "terraform_data" "example" { input = "synthetic-state-only" }
```

```yaml
on:
  workflow_dispatch:
    inputs: { confirm_apply: { type: boolean, required: true, default: false } }
jobs:
  example:
    runs-on: ubuntu-latest
    if: ${{ inputs.confirm_apply && github.ref == 'refs/heads/main' }}
    permissions: { contents: read, packages: write }
    concurrency: { group: ghcr.io-OWNER-infra-state-default, cancel-in-progress: false }
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7
        with:
          persist-credentials: false
      - uses: vmvarela/gh-tofu@cb57165921a95ac99a850f9b15853b3e02d01361 # v1.13.14
        with:
          version: "1.13.14"
      - run: gh-tofu init
        env: { GH_TOKEN: "${{ secrets.GITHUB_TOKEN }}" }
      - run: gh-tofu plan -out=tfplan
        env: { GH_TOKEN: "${{ secrets.GITHUB_TOKEN }}" }
      - run: gh-tofu apply tfplan
        env: { GH_TOKEN: "${{ secrets.GITHUB_TOKEN }}" }
```

- Package **private** (visibility ≠ repo visibility; verify after first publication). Existing package: **Package settings → Manage Actions access** → add workflow repo, grant write — a repo link alone is not enough; if first write cannot create it, bootstrap with an authorized publisher, grant access, re-run.
- Least privilege: token permission *and* package access must both allow writing. Never upload state/plan/history as artifacts — they can contain secrets.
- The example never deletes state; purging needs permission to delete package versions (classic PAT `delete:packages`) and package-admin access; keep it out of routine workflows. `max_versions = 0` disables tagged history here, not untagged old copies; GHCR does not prune either automatically.

## Git

Adapted from [terraform-backend-git](https://github.com/plumber-cd/terraform-backend-git)
(Apache-2.0); write semantics are gh-tofu's own.

```
repository (must already exist)
  <ref> (default main):            <state>/<ws>.tfstate
  locks/<state>/<ws>.tfstate:      <state>/<ws>.tfstate.lock (JSON lock info;
                                   present ⇔ lock held · branch never deleted)
```

Plumbing-only go-git (no worktree/`HEAD`/force), shallow `Depth: 1`; shared
in-memory store, not goroutine-safe — the CLI is sequential.

```mermaid
flowchart TD
    T["Lock attempt: FF commit"] --> TIP{"Refetched lock tip contains:"}
    TIP -->|"my ID"| G["Get: record blob MD5"]
    TIP -->|"other ID"| LE["LockError with holder info"]
    TIP -->|"unchanged"| PE["Original push error"]
    G --> P{"Put: refetch"}
    P -->|"lock not mine"| X1["Refuse to write"]
    P -->|"blob changed"| X2["Refuse: stale view"]
    P -->|"blob same"| C["Commit + push"]
    C -->|"ok"| U["Unlock: commit removes .lock"]
    C -->|"ambiguous"| Q{"Intended bytes<br/>present after refetch?"}
    Q -->|"yes"| U
    Q -->|"no"| X3["Original error"]
```

Contention is decided by refetching and reading the lock file — never by error
text. The lock branch is **never deleted** (a delete carries no CAS and could
remove a retaken lock; cost ≈2 tiny commits per cycle, one retained ref per
workspace). No TTL. Never force-unlock under a live holder: the lock ref and state ref are
separate. A writer may have checked its lock just before it is lost. The blob
comparison and non-fast-forward rejection reduce stale writes, but cannot fence
a live process atomically. Different workspaces share a state ref and may race
on the push even if each holds its lock. A state write can make up to eight
push attempts, rebuilding on the latest ref only when the bounded linear
history proves its workspace blob is unchanged and the writer still owns its
lock. No repeat apply, force push or delete retry. Missing ancestry, a changed
blob (even if restored), a lost lock or exhausted attempts fail closed.
An exact byte match after a failed push still confirms the intended state.
Serialize busy refs to avoid unnecessary contention. If using
separate state refs in the same repository, also use distinct state prefixes
because the lock branch names do not include the state ref.

- One unsigned commit per write/delete. History remains unless rewritten
  (`max_state_size` defaults to 256 MiB; GitHub rejects files over
  [100 MiB](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-large-files-on-github)).
  Set a lower state size limit on GitHub, allowing for encryption overhead.
  Deleting a workspace removes the current file only: **delete is not a purge**.
- History versions: first-parent walk, one per commit where the blob exists and changed. `Digest` = commit hash (stable); `Version` = positional ordinal (1 = oldest), renumbers on rewrite. Listing fetches full history (`Depth: 0`) — costly on large repos.

| Symptom | Action |
| ------- | ------ |
| lock held by a dead process | ID from error, or `git show origin/locks/<state>/<ws>.tfstate:<state>/<ws>.tfstate.lock` → `gh-tofu force-unlock <LOCK_ID>` (pushes release commit; no branch surgery) |
| stale write rejected (or non-fast-forward/ambiguous push) | stop; secure any `errored.tfstate`, inspect remote state and reconcile actual infrastructure before retrying. Do not infer publication or infrastructure changes from the error alone. |
| lock lost during `apply` | keep `errored.tfstate` secured → reconcile vs remote + real infra → push only if still newest (`state push` rejects incompatible serial/lineage unless `-force`; if superseded, the current state wins — never `-force` over it); do not just re-run |
| empty repo / missing ref | reads = empty state; first write bootstraps orphan root commits |
| corrupt/hand-edited state | preserve the current state and commits, inspect history and reconcile actual infrastructure. Use a reviewed recovery via the CLI with serial/lineage checks; `git revert` alone can restore stale state and bypass those checks. `history show` only reads. |
| lock branch left after workspace delete | harmless (no `.lock` file); reused next lock |

Operating requirements:

- Repo first: `gh repo create <owner>/<name>-tfstate --private` (GitHub does not create it on push).
- Rules on `<ref>` and `locks/*` must allow direct unsigned fast-forward pushes.
  Do not require PRs, signed commits or checks that block those pushes. Where
  supported, block force pushes and branch deletions without disabling unrelated
  protections ([GitHub rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)).
- Identity: `GIT_AUTHOR_NAME`/`GIT_AUTHOR_EMAIL` → OS user → `gh-tofu <gh-tofu@localhost>`; set env vars in CI.
- Use a separate private state repository, few writers and a protected automation
  identity. Write access may permit history changes if force pushes are allowed.
  See [Git authentication in CI](usage.md#git-authentication-in-ci).

For changing backends with an existing state, see the [migration guide](usage.md#migrate-an-existing-state).

### Migrating from the terraform-backend-git daemon

```
daemon --state path/to/state.tfstate ──► state = "path/to", select workspace "state" (no rename)
any other layout ──► git mv <old> <state>/<workspace>.tfstate  (once, in a normal commit on <ref>, then push)
daemon sops/AES ──✗── nothing carries over: use OpenTofu's native encryption block
```

Do not mix daemon-side encryption and the native block on the same file;
migrate with a decrypted state or re-encrypt from scratch.
