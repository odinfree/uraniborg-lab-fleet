# Storage

A NAS helps when several machines need the same files. It is slow for many small files, and it is one box that can fail. The whole storage design comes down to the rule of what goes where.

This page describes the setup that this guide builds. It is not an inventory of my own machines, and [OPSEC](opsec.md) explains why.

## Three shares

| Share | Use it for | Do not use it for |
|---|---|---|
| `models` | Model weights and runtimes that several machines need. Download once, use everywhere. | Anything that changes often |
| `results` | Finished outputs worth keeping, such as reports, checkpoints and logs of finished runs, under `results/<machine>/` | Build folders, caches |
| `notes` | Small shared notes and hand-offs between people and agents | Large files, build output, backups |

Keep `notes` small. If you sync it to other devices, every file in it travels to all of them.

## What stays on local disks

Repositories you work in, build folders, databases, caches and scratch space stay on the local disk of the machine that uses them. Jobs run in local folders and copy what is worth keeping to `results` at the end.

## Never on the NAS

Sign-in files, keys, tokens and agent profiles never go on the NAS. Whoever can read a share can read every secret on it.

## Accounts and mounting

Give every machine its own account on the NAS, and give each account the least it needs. Most machines only read `models`. A machine writes `results` and `notes` only if its jobs do.

**Linux.** Mount the shares with [`fstab.example`](../examples/storage/fstab.example). The password sits in a file that only root can read. The lines ask for encryption on the wire. This file is a template that was not run here.

**macOS.** Mount each share once in Finder and add it to the login items, so it comes back after a restart. The first job that reads a share makes macOS show a permission prompt. [Scheduler](scheduler.md) has the note.

A job that starts before the share is mounted would write to the empty mount folder on the local disk. To catch that, keep an empty file named `.share` at the top of each share, and let jobs look for it before they write. The backup job does this for the results share and refuses to write when the file is missing.

## Daily backup

Work lives on local disks, so every node needs a backup. The example is a periodic system job. Once a day the scheduler starts it on every node, and each node saves its own work folders to `results/<node name>/backups/`.

Use [`backup-daily.nomad.hcl`](../examples/nomad/jobs/backup-daily.nomad.hcl) with [`backup-worktrees.sh`](../examples/storage/backup-worktrees.sh). Install the script as the task user on every node, at the path the job file expects. Then register the job once with the management token.

```bash
mkdir -p ~/.local/bin
install -m 755 examples/storage/backup-worktrees.sh ~/.local/bin/backup-worktrees.sh
```

```bash
nomad job run -var "user=<WORK_USER>" examples/nomad/jobs/backup-daily.nomad.hcl
```

The job belongs to the namespace `ops`, which lane tokens cannot use. Each node says in its client config where its work folders and its mount of the results share are.

For every folder directly under the work root, the script writes one backup folder.

| The folder is | The backup holds |
|---|---|
| A git work tree | `repo.bundle` with all branches and tags, so commits that exist only on this machine are saved. `uncommitted.patch` with the changes to tracked files. `untracked.tar` with new files that git does not ignore. |
| Any other folder | `files.tar`, when the folder is small enough |
| Either | `LEFT-OUT.txt`, when anything was left out |

What the script leaves out on purpose.

- In a git work tree, everything git ignores. A folder without git has no ignore rules.
- Single files larger than 1 GiB among the files that go into a tar file, and folders without git history larger than 2 GiB. Both limits are settings. The bundle and the patch have no size limit.
- A work folder named `last-run`, because that name belongs to the report.
- Sign-in files, keys and tool profiles, by name. This rule covers the tar files only. A secret that is committed to git is in the bundle. Keep secrets out of git.

What else to know.

- The backup holds the latest copy only. For history, use snapshots on the storage side, if yours has them.
- `last-run` in the backup folder names what was left out or failed, with the counts. Read it now and then. The job fails when a folder failed.
- Of the stashes, only the newest one is saved.
- A repository inside another repository is not saved. `LEFT-OUT.txt` names it. Give it a folder of its own under the work root.
- Hidden folders directly under the work root are not covered.
- The backup is as sensitive as the repositories themselves. Protect the `results` share accordingly.
- A file that must survive and that the script leaves out is your job. Copy it to `results/<machine>/` yourself.

### Restore drill

A backup that was never restored is a guess. Restore one repository into an empty folder and compare it. Use absolute paths, because the steps change folders.

```bash
git clone <BACKUP>/repo.bundle restored
cd restored
git apply <BACKUP>/uncommitted.patch
tar -xf <BACKUP>/untracked.tar
```

Skip a step when its file is missing or empty. Changes that were staged come back unstaged. A folder without git history comes back with `tar -xf <BACKUP>/files.tar` in an empty folder.

`scripts/test-backup.sh` runs this drill on made-up folders and compares the result. It passed on macOS. It was not run on Linux here.

File names with accented letters can come back from a macOS restore in a different Unicode form. The content is the same.

## The NAS is one box

A NAS survives a disk failure only if its disks are set up with redundancy and the array is healthy. It does not survive fire, theft or a deleted folder. Turn on snapshots if the NAS has them. Keep a second copy somewhere else of everything you cannot make again.
