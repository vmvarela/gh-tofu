# Writer model and recovery — `oras` and `git`

gh-tofu 1.13.x (`oras` on oras-state v0.6.3). One rule for both backends:
**at most one active writer per workspace state.** A writer is any operation
that publishes state (`apply`, `state push/mv/rm`, workspace delete).
`plan` locks by default; `state pull` and `history list|show|pull` never lock.
Different workspaces hold independent locks and may run in parallel.

Examples use `tofu`; substitute `gh tofu` or the `tofu` symlink.

|                | `oras`                                          | `git`                                              |
| -------------- | ----------------------------------------------- | -------------------------------------------------- |
| Stores         | OCI manifests/tags in a registry                | `<state>/<ws>.tfstate` files on branch `<ref>`     |
| Lock           | lock manifest tag, generation counter, TTL lease | commit on `locks/…` branch; `.lock` file ⇔ held    |
| Write safety   | lock re-verified before write; tags last-writer-wins; fail closed | lock verified + compare-and-swap on blob MD5; refuse to write |
| History        | version tags, `max_versions` (GHCR never prunes) | commits on `<ref>`; never pruned; delete ≠ purge   |
| Serial/lineage | both expose `Migrator`: real serial/lineage preserved and checked; `state push` rejects incompatible snapshots unless `-force` | same |

```
common flow
  Lock ─► Read state ─► Plan/Apply ─► Verify lock ─► Write ─► Unlock
  state pull / history ────────────── no lock
  save fails after infra changed ────► errored.tfstate (local, secured) ─► reconcile ─► push
```

## ORAS

```
OCI repository (e.g. ghcr.io/<owner>/<repo>-tfstate)
  current-state tag ──► latest snapshot          (mutable: last writer wins)
  version tags ───────► retained history         (max_versions; GHCR: unbounded)
  lock tag ───────────► holder manifest + generation (+ unlocked- marker)
```

- No CAS on tags exists upstream ([oras-state#11](https://github.com/vmvarela/oras-state/issues/11));
  the backend narrows races and fails closed, it cannot fence.
- Lock acquisition: publish manifest → generation++ → re-read after a stability
  window (detects some races; two simultaneous acquirers may both think they won).
- Immediately before publishing state the holder ID is re-verified — a process
  that lost its lock refuses: `refusing to write state`.
- Ambiguous registry reply ⇒ error, never blind retry (a retry could overwrite
  whoever wrote last).

| `lock_ttl`      | meaning |
| --------------- | ------- |
| `0` (default)   | never expires; cleared only by release or `force-unlock` |
| `> 0`           | expiry stored at acquisition, never renewed; a later `Lock` after expiry may clear + take over; compared to the reader's clock (skew unmodeled) |

Choose a TTL longer than your worst apply: expiry mid-apply ⇒ lock lost (below).

### External serialization (the lock detects, it does not schedule)

| Setup | Rule |
| ----- | ---- |
| One pipeline | run applies from a single workflow |
| Several pipelines, same state repo | serialize externally across all of them |
| GitHub Actions `concurrency` | repository-scoped only — never sees other repos, forks or local runs; key group by state repo + workspace, `cancel-in-progress: false` for applies |
| Local writers | announce-and-lock or CI-only; second writer gets `state is locked`; `-lock-timeout` waits to acquire, it does not fence the holder |
| Retention changes | stop older runners and let background retention finish before changing `max_versions` |

### Recovery

| Symptom | Means | First step |
| ------- | ----- | ---------- |
| `state is locked` + holder info | another writer holds it | confirm idle → `force-unlock` |
| `refusing to write state: this process no longer holds the state lock` | lock vanished/expired before write | recover from `errored.tfstate`; do not re-run |
| `mutable OCI tag moved or ambiguous` | write outcome unknown | inspect remote state first |
| `state published under "…", but publishing version tag "…" failed` | state live, history copy failed | read current state, audit history |
| `Failed to save state` + `errored.tfstate` | local snapshot kept | verify, then push if newest |
| `may remain locked under tag` | lock tag published but unverifiable, cleanup failed | inspect lock tag holder ID before force-unlock |
| `… is also tagged` / `ErrForeignAlias` (delete, retention, purge) | another tag points at a manifest slated for deletion; nothing deleted | re-point/remove that tag deliberately, re-run; never delete by digest by hand |

**Stuck lock** — read holder (who/op/created) from the error → confirm no CI run
or credential sharer is active → `tofu force-unlock <LOCK_ID>` (GHCR: retags to
`unlocked-`; checks nothing else). With `lock_ttl > 0` the next `Lock` also
clears an expired lock itself. Pre-v0.3.1 non-canonical `unlocked-` markers are
repaired by `force-unlock` on oras-state ≥ v0.5.1: upgrade and re-run once.
Never force-unlock under a live writer: you turn a clean refusal into recovery.

**Lock lost mid-operation** — infra may have changed; remote state does not show
it. `apply` leaves the intended end state in `errored.tfstate` (secured, never
committed, delete after recovery):

```
errored.tfstate + remote state (state pull) + real infra
        │
        ├─ another writer superseded you ─► its state wins;
        │     import/reconcile your unrecorded resources first
        └─ you are the only writer ────────► verified errored snapshot
              (compare all three) ─► state push ─► plan
```

Never just re-run `apply`: it plans from the older remote state and forks.

**Ambiguous publication** (`mutable OCI tag moved or ambiguous`) — no rollback,
no retry from the same process: secured `state pull` → already contains the
result? done, confirm with `plan` → else acquire lock, compare remote vs
`errored.tfstate` vs real infra, restore verified snapshot or import missing
resources, re-run only when nothing real is missing from state.

**Partial history** — current state *is* published (verified ours at that
moment); only the retention copy failed; may already be superseded. Inspect via
`tofu history list`, pull with `tofu history pull --output recovery.tfstate <N>`.
No re-apply to republish; next write continues numbering; missing history stays
missing (GHCR never prunes anyway).

**Never published** (network/size/lock refusal before acceptance) — remote state
unchanged, but `apply` may have changed infra: keep `errored.tfstate`, inspect
remote + real resources, import/reconcile, re-run only when clear.

### GitHub Actions (GHCR) example

Synthetic only (`terraform_data`, no cloud resources); copy config to the root
of your configuration repo, workflow to `.github/workflows/`, replace `OWNER`.
Explicit `confirm_apply` input required before anything applies.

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
    if: ${{ inputs.confirm_apply && github.ref == 'refs/heads/main' }}
    permissions: { contents: read, packages: write }
    concurrency: { group: ghcr.io-OWNER-infra-state-default, cancel-in-progress: false }
    steps:
      - uses: actions/checkout@v7        # persist-credentials: false
      - uses: vmvarela/gh-tofu@<pinned>  # installs CLI only
      - run: gh-tofu init                # env: GH_TOKEN
      - run: gh-tofu plan -out=tfplan
      - run: gh-tofu apply tfplan
```

- Package `ghcr.io/OWNER/infra-state` **private** (visibility ≠ repo visibility;
  GHCR creates it on first publication — verify after). Existing package:
  **Package settings → Manage Actions access** → add the workflow repo, grant
  write; repo link alone is not enough. First write failing ⇒ bootstrap with an
  authorized publisher, grant access, re-run.
- Token permission *and* package Actions access must both allow writing; the
  job is least-privilege (`contents: read`, `packages: write`).
- Never upload state/plan/history files as artifacts — they can contain secrets.
- The example never deletes state; purging needs package-admin
  (`delete:packages`) — keep that out of routine workflows. `max_versions = 0`
  here leaves history disabled; GHCR would not prune it if enabled.

## Git

Adapted from [terraform-backend-git](https://github.com/plumber-cd/terraform-backend-git)
(Apache-2.0); write semantics are gh-tofu's own.

```
repository (must already exist)
  <ref> (default main)                 tfstate/<ws>.tfstate
  locks/<state>/<ws>.tfstate           └─ file <state>/<ws>.tfstate.lock (JSON lock info)
                                          present ⇔ lock held · branch never deleted
```

Plumbing-only go-git session (no worktree/`HEAD`/checkout/force): explicit
tree/commit objects, shallow refetch (`Depth: 1`), push by refspec. The
in-memory store is shared per backend instance and not goroutine-safe — the
CLI drives one operation at a time.

```
Lock    FF commit adding .lock (orphan root if branch new)
Get     record MD5(blob read)
Put     refetch ─► lock still mine? ─► blob MD5 == read? ─► commit + push
        push failed ─► refetch ─► intended bytes present? landed ✓ : original error
Unlock  commit removing .lock onto observed tip — branch retained (≈2 tiny commits/cycle)
```

| Lock branch tip after acquire attempt | verdict |
| ------------------------------------- | ------- |
| contains my lock ID | acquired (also covers lost push response) |
| contains another ID | `LockError` with that holder's info |
| unchanged | original push error |

Contention is decided by refetching and reading the lock file — never by
parsing push error text. A fast-forward push cannot steal a taken lock, and
unlock never deletes the branch (a delete carries no CAS and could remove a
retaken lock). No TTL, no takeover: if a lock is force-unlocked under a live
holder the blob CAS turns a silent serial regression into a loud refusal.

- One commit per write/delete; unsigned. History is forever: oversized blobs
  stay (`max_state_size`, default 256 MiB, only stops accidents); deleting a
  workspace removes the current file only — **delete is not a purge**.
- History versions: first-parent walk from tip, one per commit where the blob
  exists and changed. `Digest` = commit hash (stable); `Version` = positional
  ordinal, `1` = oldest, renumbers on rewrite. Listing fetches full history
  (`Depth: 0`) — noticeable cost on large state repos.

| Symptom | Action |
| ------- | ------ |
| lock held by a dead process | ID from error, or `git show origin/locks/<state>/<ws>.tfstate:<state>/<ws>.tfstate.lock` → `tofu force-unlock <LOCK_ID>` (pushes release commit; no branch surgery) |
| stale write rejected | re-run; nothing was published |
| lock lost during `apply` | keep `errored.tfstate` secured → reconcile vs remote + real infra → push verified snapshot; do not just re-run |
| empty repo / missing ref | reads = empty state; first write bootstraps orphan root commits |
| corrupt/hand-edited state | fix in a normal commit (tip blob is the state); roll back with `git revert` — no `history restore`; `history show` only reads |
| lock branch left after workspace delete | harmless (no `.lock` file); reused next lock |

Operating requirements:

- Repo must exist first: `gh repo create <owner>/<name>-tfstate --private`
  (GitHub does not create it on push).
- No branch protection, required checks, or signed-commit requirements on
  `<ref>` or `locks/*` — backend pushes directly, commits unsigned.
- Commit identity: `GIT_AUTHOR_NAME`/`GIT_AUTHOR_EMAIL` → OS user →
  `gh-tofu <gh-tofu@localhost>`; set env vars in CI/containers.
- Anyone with write access can rewrite state history: private repo, few
  writers, protected identity.

### Migrating from the terraform-backend-git daemon

```
daemon --state path/to/state.tfstate ──► state = "path/to", workspace "state" (no rename)
any other layout ──► git mv <old> <state>/<workspace>.tfstate  (once, normal commit)
daemon sops/AES ──✗── nothing carries over: use OpenTofu's native encryption block
```

Do not mix daemon-side encryption and the native block on the same file;
migrate with a decrypted state or re-encrypt from scratch.
