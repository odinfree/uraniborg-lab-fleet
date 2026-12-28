#!/usr/bin/env bash
# test-backup.sh: run examples/storage/backup-worktrees.sh on made-up work folders,
# restore from the backup and compare with the originals.
#
#   scripts/test-backup.sh
#
# Needs bash, git, tar and diff. Everything happens in a temporary folder that is
# deleted afterwards.
set -uo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
script="$here/examples/storage/backup-worktrees.sh"
tmpdir="${TMPDIR:-/tmp}"
# The folder is made first and checked, so that a failure here can never leave the
# caller's own folder as the one that is deleted at the end.
t="$(mktemp -d "${tmpdir%/}/test-backup.XXXXXX")" || exit 2
[ -n "$t" ] && [ -d "$t" ] || exit 2
t="$(CDPATH='' cd -- "$t" && pwd -P)" || exit 2
case "$t" in */test-backup.??????) ;; *) exit 2 ;; esac
trap 'chmod -R u+rwX "$t" 2> /dev/null; rm -rf "$t"' EXIT

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
g() { git -c init.defaultBranch=main -c advice.detachedHead=false "$@"; }

fails=0
ok() { echo "  ok    $1"; }
bad() {
  echo "  FAIL  $1"
  fails=$((fails + 1))
}
# check LABEL COMMAND...: passes when the command succeeds.
check() {
  local label="$1"
  shift
  if "$@" > /dev/null 2>&1; then ok "$label"; else bad "$label"; fi
}
# check_not LABEL COMMAND...: passes when the command fails.
check_not() {
  local label="$1"
  shift
  if "$@" > /dev/null 2>&1; then bad "$label"; else ok "$label"; fi
}
run_backup() { MAX_FILE_MB=1 MAX_DIR_MB=3 bash "$script" "$t/work" "$t/dest" > "$t/out.log" 2>&1; }
sum() { cksum < "$1"; }

echo "1. made-up work folders"
w="$t/work"
mkdir -p "$w" "$t/dest" "$t/restore"

# A repository with two branches, a tag, two stashes and every kind of change.
mkdir -p "$w/repo/sub"
(
  cd "$w/repo" || exit 1
  g init -q
  printf 'one\n' > a.txt
  printf 'b\n' > sub/b.txt
  printf 'gone\n' > del.txt
  head -c 3000 /dev/urandom > bin.dat
  printf 'ignored.log\n' > .gitignore
  g add -A && g commit -q -m first && g tag v1
  g checkout -q -b feature && printf 'f\n' > f.txt && g add f.txt && g commit -q -m feature
  g checkout -q main
  printf 's1\n' >> a.txt && g stash -q
  printf 's2\n' >> a.txt && g stash -q
  printf 'two\n' >> a.txt
  head -c 3000 /dev/urandom > bin.dat
  rm del.txt
  printf 'st\n' > staged.txt && g add staged.txt
  printf 'n\n' > "new file.txt"
  printf 'q\n' > 'quote "q".txt'
  printf 'd\n' > ./-dash.txt
  printf 'l\n' > "line
break.txt"
  ln -s a.txt link
  printf 'SECRET\n' > .env
  head -c 2097152 /dev/zero > big.bin
  printf 'x\n' > ignored.log
  mkdir -p .aider nested
  printf '{}\n' > .aider/settings.json
  (cd nested && g init -q && printf 'n\n' > n.txt && g add -A && g commit -q -m nested)
) > /dev/null 2>&1
# Bytes outside ASCII in a name. macOS stores such a name in another form, so the
# comparison below would not be exact there.
if [ "$(uname)" != Darwin ]; then printf 'u\n' > "$w/repo/$(printf 'na\303\257ve.txt')"; fi

# A repository without a first commit, a plain folder, a folder that is too large,
# a repository that git cannot read, and a link.
mkdir -p "$w/fresh" "$w/plain/sub dir" "$w/plain/empty" "$w/plain/.ssh" "$w/large" "$w/broken"
(cd "$w/fresh" && g init -q && printf 's\n' > s.txt && g add s.txt && printf 'u\n' > u.txt) > /dev/null 2>&1
printf 'c\n' > "$w/plain/c.txt"
printf 'd\n' > "$w/plain/sub dir/d e.txt"
ln -s c.txt "$w/plain/link"
printf 'K\n' > "$w/plain/.ssh/id_test"
printf 'P\n' > "$w/plain/secret.pem"
head -c 2097152 /dev/zero > "$w/plain/big.bin"
head -c 4194304 /dev/zero > "$w/large/blob"
printf 'gitdir: /nonexistent/x\n' > "$w/broken/.git"
ln -s repo "$w/alias"

echo "2. first run"
run_backup
rc=$?
check "exit status 1, because one folder cannot be read" test "$rc" -eq 1
check "the counts are right" grep -q 'saved 3, left out 2, failed 1' "$t/dest/last-run"
check "the large folder is named as left out" grep -q '^left out, larger than .*: large$' "$t/dest/last-run"
check "the unreadable repository is named as failed" grep -q '^FAILED broken: ' "$t/dest/last-run"
check_not "nothing was written for the unreadable repository" test -e "$t/dest/broken"
check "the bundle is a valid bundle" git -C "$w/repo" bundle verify "$t/dest/repo/repo.bundle"
tar -tf "$t/dest/repo/untracked.tar" > "$t/untracked.list" 2> /dev/null
check_not "the .env file is not in the tar file" grep -q '\.env' "$t/untracked.list"
check_not "the tool profile folder is not in the tar file" grep -q '\.aider' "$t/untracked.list"
check "the file above the size limit is named" grep -q 'larger than 1 MiB: big.bin' "$t/dest/repo/LEFT-OUT.txt"
check "the repository inside the repository is named" grep -q 'repository inside this one, not saved: nested/' "$t/dest/repo/LEFT-OUT.txt"
tar -tf "$t/dest/plain/files.tar" > "$t/plain.list" 2> /dev/null
check_not "the key files of the plain folder are not in the tar file" grep -q -E 'id_test|secret\.pem' "$t/plain.list"

echo "3. restore, the way docs/storage.md says"
bk="$t/dest/repo"
(
  cd "$t/restore" || exit 1
  g clone -q "$bk/repo.bundle" repo || exit 1
  cd repo || exit 1
  if [ -s "$bk/uncommitted.patch" ]; then git apply "$bk/uncommitted.patch" || exit 1; fi
  if [ -f "$bk/untracked.tar" ]; then tar -xf "$bk/untracked.tar" || exit 1; fi
) > "$t/restore.log" 2>&1
check "the restore commands ran" test $? -eq 0
# What the backup leaves out on purpose is removed from a copy of the original.
cp -R "$w/repo" "$t/expected"
rm -rf "$t/expected/.git" "$t/expected/.env" "$t/expected/big.bin" "$t/expected/ignored.log" \
  "$t/expected/.aider" "$t/expected/nested"
check "the restored work tree equals the original, minus what is left out on purpose" \
  diff -r --exclude=.git "$t/expected" "$t/restore/repo"
check "both branches came back" git -C "$t/restore/repo" rev-parse -q --verify origin/feature
check "the tag came back" git -C "$t/restore/repo" rev-parse -q --verify v1
check "the newest stash is in the bundle" sh -c "git bundle list-heads '$bk/repo.bundle' | grep -q refs/stash"
mkdir "$t/restore/plain" && (cd "$t/restore/plain" && tar -xf "$t/dest/plain/files.tar")
cp -R "$w/plain" "$t/expected-plain"
rm -rf "$t/expected-plain/.ssh" "$t/expected-plain/secret.pem" "$t/expected-plain/big.bin"
check "the plain folder equals the original, minus what is left out on purpose" \
  diff -r "$t/expected-plain" "$t/restore/plain"

echo "4. a failed run keeps the last good copy"
before="$(sum "$t/dest/repo/untracked.tar")"
if [ "$(id -u)" -ne 0 ]; then
  chmod 000 "$w/repo/new file.txt"
  run_backup
  check "the run reports the failure" grep -q 'failed 2' "$t/dest/last-run"
  check "the last good copy is unchanged" test "$(sum "$t/dest/repo/untracked.tar")" = "$before"
  # A run that died between the two renames leaves the good copy under another name.
  mv "$t/dest/repo" "$t/dest/.repo.old"
  run_backup
  check "a copy stranded by an interrupted run is put back" test "$(sum "$t/dest/repo/untracked.tar")" = "$before"
  chmod 644 "$w/repo/new file.txt"
else
  echo "  skip  (running as root, which can read every file)"
fi
run_backup
check_not "no half-written folders are left behind" sh -c "ls -A '$t/dest' | grep -q -E '\.(partial|old)$'"

echo "5. guards"
mkdir -p "$t/guard-work/project" "$t/guard-work/last-run"
echo note > "$t/guard-work/project/note.txt"
echo note > "$t/guard-work/last-run/note.txt"
REQUIRE_FILE="$t/no-such-marker" bash "$script" "$t/guard-work" "$t/guard-dest" > "$t/guard.log" 2>&1
rc=$?
check "refuses to write when the share marker is missing" test "$rc" -eq 1
check "and says that the share is not mounted" grep -q 'share is not mounted' "$t/guard.log"
check_not "and makes no backup folder" test -e "$t/guard-dest"
bash "$script" "$t/guard-work" "$t/guard-dest" > "$t/guard.log" 2>&1
check "a work folder named last-run is left out, the name is the report's" grep -q 'saved 1, left out 1, failed 0' "$t/guard-dest/last-run"
bash "$script" "$t/work" "$t/work/repo/inside" > /dev/null 2>&1
check "refuses a backup folder inside the work folders" test $? -eq 1
check_not "and leaves no folder behind there" test -e "$t/work/repo/inside"

if [ "$fails" -eq 0 ]; then
  echo "backup test passed"
else
  echo "backup test: $fails check(s) failed. Output of the last run:"
  sed 's/^/    /' "$t/out.log"
  exit 1
fi
