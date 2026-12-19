# Git backend: writer model and recovery

The `git` backend stores each workspace as `<state>/<workspace>.tfstate` on
branch `<ref>` (defaults: `tfstate/`, `main`). Locks live on branch
`locks/<state>/<workspace>.tfstate` and contain a single file,
`<state>/<workspace>.tfstate.lock`, holding the standard JSON lock info. The
layout is adapted from
[terraform-backend-git](https://github.com/plumber-cd/terraform-backend-git)
(Apache-2.0); the write semantics below are gh-tofu's own.

## Writer model

Storage is plumbing-only: the backend keeps one in-memory go-git session per
instance, fetches refs shallowly, builds tree/commit objects explicitly and
pushes by refspec. It never uses a worktree, `HEAD`, checkout or force fetch.
The in-memory store is shared by a backend instance's workspace clients and
is not yet safe for concurrent goroutine use; the CLI drives one operation at
a time.

- **Refuse to write without the lock.** Before persisting, the backend
  re-reads the lock branch and requires the active lock ID to be its own. If
  the lock was force-unlocked and retaken, the write fails instead of
  publishing on top of a newer writer.
- **Compare-and-swap on the state blob.** `Get` records the MD5 of the blob it
  read. `Put` refetches the ref and rejects the write if the current blob
  differs from what was read — a human push to the same branch that does not
  touch the state file is fine (the new commit reparents onto the fresh tip),
  but a changed state blob means someone else wrote newer state and this
  process's view is stale. A `Put` with no prior `Get` in the process refuses
  to overwrite an existing state blob.
- **Ambiguous pushes resolve by content.** If a push fails, the backend
  refetches and compares blobs: the intended bytes present means the push
  actually landed (lost response) and counts as success; anything else
  returns the original error. No error-text matching is involved.
- **One commit per write, history is forever.** Every `Put` and `Delete` is a
  commit on `<ref>`; lock acquire/release are commits on the lock branch.
  There is no history pruning: `git log` is the audit trail, and oversized
  states stay in the repository. `max_state_size` (default 256 MiB) exists to
  stop accidents. Commits are unsigned. Deleting a workspace removes the
  current file only — older blobs stay in history, so delete is not a purge
  of secrets.
- **History versions are commits.** `tofu history list` walks first-parent
  from the tip and counts one version per commit where the workspace blob
  exists and changed. `Digest` is the stable commit hash; `Version` is a
  positional ordinal (1 = oldest) that renumbers if history is rewritten.
  Listing fetches the full ref history (Depth 0), which costs noticeable
  memory/time on large state repositories.
- **Snapshot metadata is preserved and checked.** Like ORAS, this backend
  exposes OpenTofu's `Migrator` interface (delegated to the underlying remote
  state manager): `state pull` exports the real serial/lineage, `state push`
  enforces the usual serial/lineage compatibility check unless `-force` is
  passed, and migrations preserve lineage/serial.

## Locks

Acquiring a lock pushes a fast-forward commit on
`locks/<state>/<workspace>.tfstate` whose tree adds the `.lock` file — an
orphan root commit if the branch does not exist yet. Releasing (and
`tofu force-unlock <LOCK_ID>`) pushes a child commit of the observed tip that
removes the `.lock` file. **The lock branch is never deleted**: deleting a ref
carries no compare-and-swap in go-git, so a delete could remove a lock retaken
in between. The cost is one retained ref per workspace and about two small
commits per lock cycle.

Contention is decided by refetching and reading the lock file, never by
parsing push error text:

- tip contains this process's lock ID → acquired (covers a push whose
  response was lost);
- tip contains another ID → `LockError` carrying that lock's info;
- tip unchanged → the original push error.

There is no lock TTL and no automatic takeover. Writers are still
last-writer-wins if a lock is force-unlocked under a live holder — the CAS on
the state blob is what turns that into a loud error instead of a silent
serial regression.

## Recovery

- **Lost or orphaned lock** (`tofu plan` reports it held by a dead process):
  read the lock ID from the error or from
  `git show origin/locks/<state>/<workspace>.tfstate:<state>/<workspace>.tfstate.lock`,
  then `tofu force-unlock <LOCK_ID>`. This pushes the release commit; no
  manual branch surgery is needed or safe.
- **Stale write rejected**: re-run the command; it re-reads current state.
  Nothing was published.
- **Lock lost during apply**: keep any `errored.tfstate` secured, reconcile it
  against remote state and real infrastructure, then push the verified
  snapshot; do not just re-run.
- **Empty repository or missing ref**: reads return empty state and the first
  write bootstraps `<ref>` (and the lock branch) as orphan root commits.
- **Corrupt or hand-edited state file**: fix it in a normal commit; the tip
  blob is the state. To roll back, `git revert` the bad commit (or check out
  an older `<workspace>.tfstate` blob into a new commit) — there is no
  `history restore` command for this backend; `tofu history show` only reads.
- **Lock branch left behind after workspace deletion**: harmless; it contains
  no `.lock` file and is reused by the next lock.

## Operating requirements

- The state repository must exist before first use (GitHub does not create it
  on push): `gh repo create <owner>/<name>-tfstate --private`.
- Do not enable branch protection or required-status rules on `<ref>` or
  `locks/*`, and do not require signed commits there: the backend pushes
  directly and commits are unsigned. Commit identity comes from
  `GIT_AUTHOR_NAME`/`GIT_AUTHOR_EMAIL`, then the OS user, then a deliberate
  `gh-tofu <gh-tofu@localhost>` fallback — set the env vars in CI/containers
  so history shows who wrote.
- Anyone with write access to the repository can rewrite state history.
  Treat it like the state itself: private, few writers, protected identity.

## Migrating from the terraform-backend-git daemon

The daemon stored one explicit file path (`--state path/to/state.tfstate`) on
a ref. In this backend the path key is `<state>/<workspace>.tfstate`, so a
daemon state at `path/to/state.tfstate` already matches with
`state = "path/to"` and workspace `state` — no rename needed. For any other
layout, rename once:

```sh
git checkout <ref>
git mv <old-path> <state>/<workspace>.tfstate
git commit -m "gh-tofu git backend: adopt state file"
git push
```

Daemon-side sops/AES encryption does not carry over: the daemon encrypted
server-side, this backend stores exactly the bytes OpenTofu's native
`encryption` block produces. Migrate with a decrypted state or re-encrypt
under an OpenTofu `encryption` block from scratch; do not mix the two on the
same file.
