#!/usr/bin/env bash
# backup-worktrees.sh: save this machine's work folders into a backup folder.
#
#   backup-worktrees.sh WORK_ROOT DEST
#
# For every visible folder directly under WORK_ROOT it writes DEST/<folder>/ with:
#   a git work tree   repo.bundle        all branches and tags, so commits that exist
#                                        only on this machine are saved. Of the
#                                        stashes, only the newest one.
#                     uncommitted.patch  changes to tracked files since the last commit
#                     untracked.tar      new files that git does not ignore
#   any other folder  files.tar          the folder, when it is small enough
#   both              LEFT-OUT.txt       what was left out, when anything was
#
# Left out on purpose: everything git ignores, single files larger than MAX_FILE_MB
# (default 1024) and folders without git history larger than MAX_DIR_MB (default 2048).
# The names in skip_path below (sign-in files, keys, tool profiles) are kept out of the
# tar files. They are not kept out of the bundle or the patch: what is in git is in
# the backup.
#
# DEST holds the latest copy only. For history, use snapshots on the storage side.
# Set REQUIRE_FILE to a file that exists only while the share is mounted, and the
# script refuses to write when the share is missing.
#
# Exit status: 0 when every folder was saved or left out by rule, 1 when a folder
# failed. DEST/last-run holds the result of the last run: the folders that were left
# out or failed, and the counts.
set -euo pipefail

die() { echo "backup-worktrees: $*" >&2; exit 1; }

work_root="${1:-}"
dest="${2:-}"
if [ -z "$work_root" ] || [ -z "$dest" ]; then
  sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
fi
[ -d "$work_root" ] || die "no such folder: $work_root"
if [ -n "${REQUIRE_FILE:-}" ] && [ ! -e "$REQUIRE_FILE" ]; then
  die "the share is not mounted (missing $REQUIRE_FILE)"
fi

max_file_mb="${MAX_FILE_MB:-1024}"
max_dir_mb="${MAX_DIR_MB:-2048}"
max_file_bytes=$((max_file_mb * 1024 * 1024))

made=0
if [ ! -d "$dest" ]; then
  mkdir -p "$dest"
  made=1
fi
work_root="$(cd "$work_root" && pwd -P)"
dest="$(cd "$dest" && pwd -P)"
case "$dest/" in
  "$work_root"/*)
    if [ "$made" -eq 1 ]; then rmdir "$dest"; fi
    die "DEST must not be inside WORK_ROOT"
    ;;
esac
case "$work_root/" in "$dest"/*) die "WORK_ROOT must not be inside DEST" ;; esac

# What is said about whole folders goes to the job log and into DEST/last-run.
log="$dest/.last-run.partial"
: > "$log"
note() {
  echo "$1"
  echo "$1" >> "$log"
}
fail_note() {
  echo "$1" >&2
  echo "$1" >> "$log"
}

# Names that never go into a tar file: sign-in files, keys and the profile folders of
# coding tools. Add your own. This does not apply to the bundle or the patch.
tool_dirs=".aider .claude .codex .continue .copilot .cursor .gemini .windsurf"
skip_path() {
  local p="/$1" d
  case "$p" in
    */.env | */.env.* | *.pem | *.key | *.token | */.netrc | */.npmrc | */.pypirc) return 0 ;;
    */id_rsa* | */id_ed25519* | */id_ecdsa* | *credentials* | */.DS_Store) return 0 ;;
    *.local.hcl | *.local.conf | *.local.plist | *.local.service | *.snap | */privatekey | */wg[0-9]*.conf) return 0 ;;
    */.ssh/* | */.gnupg/* | */.aws/* | */.azure/* | */.kube/* | */.docker/* | */node_modules/*) return 0 ;;
  esac
  for d in $tool_dirs; do
    case "$p" in */"$d"/*) return 0 ;; esac
  done
  return 1
}

if stat -c %s / > /dev/null 2>&1; then
  size_of() { stat -c %s -- "$1"; }
else
  size_of() { stat -f %z -- "$1"; }
fi

# pack FOLDER LIST TARFILE: one tar file from a list of names that end in a null byte.
pack() {
  [ -s "$2" ] || return 0
  (cd "$1" && tar -cf "$3" --null --no-recursion -T "$2")
}

# save_one FOLDER NAME: returns 0 when saved, 3 when left out by rule, 4 when it
# failed and said why. Any other status is a failure too. After a failure the last
# good copy is still in place.
save_one() {
  local dir="$1" name="$2" out="$dest/$2" tmp="$dest/.$2.partial" old="$dest/.$2.old"
  local kind=plain top p t size_mb by_name=0

  if [ -e "$dir/.git" ]; then
    top="$(git -C "$dir" rev-parse --show-toplevel 2>&1)" || {
      fail_note "FAILED $name: git cannot read it: $top"
      return 4
    }
    if [ "$top" != "$dir" ]; then
      fail_note "FAILED $name: git puts its top level at $top"
      return 4
    fi
    # A repository without a first commit is saved like a plain folder.
    if git -C "$dir" rev-parse --verify -q HEAD > /dev/null; then kind=git; fi
  fi

  if [ "$kind" = plain ]; then
    size_mb="$(du -sm "$dir" | cut -f1)"
    if [ "$size_mb" -gt "$max_dir_mb" ]; then
      note "left out, larger than ${max_dir_mb} MiB and without git history: $name"
      return 3
    fi
  fi

  # A run that died between the two renames at the end left the good copy under the
  # old name. Put it back before anything is removed.
  if [ ! -e "$out" ] && [ -e "$old" ]; then mv "$old" "$out"; fi
  rm -rf "${tmp:?}" "${old:?}"
  mkdir "$tmp"
  local names="$tmp/.names" big="$tmp/.big" odd="$tmp/.odd" list="$tmp/.list" left="$tmp/LEFT-OUT.txt"
  : > "$list"

  if [ "$kind" = git ]; then
    git -C "$dir" bundle create -q "$tmp/repo.bundle" --all
    git -C "$dir" diff --binary --no-ext-diff --no-textconv HEAD > "$tmp/uncommitted.patch"
    git -C "$dir" ls-files -z --others --exclude-standard > "$names"
    while IFS= read -r -d '' p; do
      case "$p" in
        */)
          printf 'a repository inside this one, not saved: %s\n' "$p" >> "$left"
          continue
          ;;
      esac
      if skip_path "$p"; then
        by_name=$((by_name + 1))
        continue
      fi
      if [ ! -L "$dir/$p" ] && [ -f "$dir/$p" ] && [ "$(size_of "$dir/$p")" -gt "$max_file_bytes" ]; then
        printf 'larger than %s MiB: %s\n' "$max_file_mb" "$p" >> "$left"
        continue
      fi
      printf './%s\0' "$p" >> "$list"
    done < "$names"
    pack "$dir" "$list" "$tmp/untracked.tar"
  else
    (cd "$dir" && find . -mindepth 1 -type f -size +"${max_file_bytes}"c -print0) > "$big"
    (cd "$dir" && find . -mindepth 1 ! -type f ! -type d ! -type l -print0) > "$odd"
    (cd "$dir" && find . -mindepth 1 \( -type d -o -type l -o \( -type f ! -size +"${max_file_bytes}"c \) \) -print0) > "$names"
    while IFS= read -r -d '' p; do
      printf 'larger than %s MiB: %s\n' "$max_file_mb" "${p#./}" >> "$left"
    done < "$big"
    while IFS= read -r -d '' p; do
      printf 'not a file, a folder or a link: %s\n' "${p#./}" >> "$left"
    done < "$odd"
    while IFS= read -r -d '' p; do
      t="${p#./}"
      if [ -d "$dir/$t" ] && [ ! -L "$dir/$t" ]; then
        if skip_path "$t/."; then continue; fi
      elif skip_path "$t"; then
        by_name=$((by_name + 1))
        continue
      fi
      printf '%s\0' "$p" >> "$list"
    done < "$names"
    pack "$dir" "$list" "$tmp/files.tar"
  fi

  if [ "$by_name" -gt 0 ]; then
    printf 'left out by name (see skip_path in the script): %s files\n' "$by_name" >> "$left"
  fi
  rm -f "$names" "$big" "$odd" "$list"
  if [ -e "$out" ]; then mv "$out" "$old"; fi
  mv "$tmp" "$out"
  rm -rf "${old:?}"
  return 0
}

saved=0
left_out=0
failed=0
for dir in "$work_root"/*/; do
  [ -d "$dir" ] || continue
  dir="${dir%/}"
  name="${dir##*/}"
  case "$name" in
    *$'\n'*)
      note "FAILED: a folder whose name has a line break is not supported"
      failed=$((failed + 1))
      continue
      ;;
    last-run)
      note "left out, the name is taken by the report: $name"
      left_out=$((left_out + 1))
      continue
      ;;
  esac
  if [ -L "$dir" ]; then
    note "left out, it is a link: $name"
    left_out=$((left_out + 1))
    continue
  fi
  # The subshell keeps one bad folder from ending the run. It must not sit inside an
  # "if" or next to "||", because bash switches "set -e" off there.
  set +e
  (
    set -e
    save_one "$dir" "$name"
  )
  rc=$?
  set -e
  case "$rc" in
    0) saved=$((saved + 1)) ;;
    3) left_out=$((left_out + 1)) ;;
    *)
      failed=$((failed + 1))
      if [ "$rc" -ne 4 ]; then fail_note "FAILED $name: see the messages above it in the job log"; fi
      rm -rf "${dest:?}/.${name:?}.partial"
      ;;
  esac
done

summary="$(date -u +%Y-%m-%dT%H:%M:%SZ) saved $saved, left out $left_out, failed $failed"
echo "$summary" >> "$log"
mv "$log" "$dest/last-run"
echo "$summary, into $dest"
[ "$failed" -eq 0 ] || exit 1
