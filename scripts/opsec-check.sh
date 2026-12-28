#!/usr/bin/env bash
# opsec-check.sh: look for things that should not be in this repository.
#
#   scripts/opsec-check.sh [--show] [PATH]
#
# Looks in file contents and in file names for generic patterns: network and hardware
# addresses, personal folders, email addresses, keys, tokens and certificates, private
# host names, time zones, and words that say where machines are.
#
# This is a net with holes. It finds these patterns and nothing else. A name, a number
# or a habit that gives you away matches none of them, so "nothing found" is not proof.
# Read the repository yourself the way a stranger would.
#
# Your own names (hosts, users, domains, projects, networks, accounts) belong in a
# file of their own, one extended regular expression per line. Name that file in
# OPSEC_DENYLIST and keep it outside the repository: a list of your private names is
# itself private. Without OPSEC_DENYLIST the checker reads .opsec-denylist at the top
# of the repository, which git ignores here. Lines that start with # are comments.
#
# Only the place of a match is printed (file and line), so that the log of an
# automated run does not repeat what leaked. --show prints the lines too.
#
# Exit status: 0 nothing found, 1 something found, 2 the check could not finish.
set -u

show=0
root="."
while [ $# -gt 0 ]; do
  case "$1" in
    --show) show=1 ;;
    -h | --help)
      sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    -*)
      echo "opsec-check: unknown option $1" >&2
      exit 2
      ;;
    *) root="$1" ;;
  esac
  shift
done
if [ ! -e "$root" ]; then
  echo "opsec-check: no such path: $root" >&2
  exit 2
fi

top="$(cd "$(dirname "$0")/.." && pwd)"
deny="${OPSEC_DENYLIST:-$top/.opsec-denylist}"
tmpdir="${TMPDIR:-/tmp}"
tmp="$(mktemp -d "${tmpdir%/}/opsec-check.XXXXXX")" || exit 2
trap 'rm -rf "$tmp"' EXIT
found=0
broken=0

# File and folder names are checked as well as contents.
if [ -d "$root" ]; then
  (cd "$root" && find . -name .git -prune -o -print) > "$tmp/names"
else
  printf '%s\n' "$root" > "$tmp/names"
fi

# show_hits FILE: lines are "file:line:text" or "(file name):number:name".
show_hits() {
  if [ "$show" -eq 1 ]; then
    cat "$1"
  else
    cut -d: -f1,2 "$1" | sed 's/^(file name):.*/(a file name)/' | uniq
  fi
}

# scan LABEL REGEX [ALLOW_REGEX] [GREP_FLAG]
# With ALLOW_REGEX, a line is passed over only when every value matched on it is allowed.
scan() {
  local label="$1" regex="$2" allow="${3:-}" flag="${4:-}" rc line text
  # shellcheck disable=SC2086
  grep -r -n -H -I -E $flag --exclude-dir=.git --exclude=opsec-check.sh --exclude=.opsec-denylist \
    -- "$regex" "$root" > "$tmp/raw" 2> "$tmp/err"
  rc=$?
  if [ "$rc" -gt 1 ]; then
    echo "== $label: the search failed"
    cat "$tmp/err"
    broken=1
  fi
  # shellcheck disable=SC2086
  grep -n -E $flag -- "$regex" "$tmp/names" | sed 's/^/(file name):/' >> "$tmp/raw"
  : > "$tmp/hits"
  while IFS= read -r line; do
    if [ -n "$allow" ]; then
      text="${line#*:}"
      text="${text#*:}"
      # shellcheck disable=SC2086
      if ! printf '%s\n' "$text" | grep -o -E $flag -- "$regex" | grep -v -q -x -E -- "$allow"; then
        continue
      fi
    fi
    printf '%s\n' "$line" >> "$tmp/hits"
  done < "$tmp/raw"
  [ -s "$tmp/hits" ] || return 0
  found=1
  echo "== $label"
  show_hits "$tmp/hits"
}

# IPv4. Loopback, the unspecified address and the documentation ranges are fine.
scan "network address (IPv4)" \
  '([0-9]{1,3}\.){3}[0-9]{1,3}' \
  '127\.0\.0\.1|0\.0\.0\.0|192\.0\.2\.[0-9]+|198\.51\.100\.[0-9]+|203\.0\.113\.[0-9]+'

# IPv6: the full form, or any form with a double colon. Loopback and the documentation
# range are fine.
scan "network address (IPv6)" \
  '([0-9A-Fa-f]{1,4}:){7}[0-9A-Fa-f]{1,4}|(^|[^A-Za-z0-9:])(([0-9A-Fa-f]{1,4}:){1,6}:([0-9A-Fa-f]{1,4}(:[0-9A-Fa-f]{1,4}){0,5})?|::[0-9A-Fa-f]{1,4}(:[0-9A-Fa-f]{1,4}){0,5})' \
  '.?::1|.?2001:0?[dD][bB]8:.*'

scan "hardware address" '([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}'

# Personal folders give away user names.
scan "personal folder" \
  '/(users|home)/[A-Za-z0-9._-]+|[A-Za-z]:\\(users|documents and settings)\\[^\\ ]+' '' -i

# Email addresses. Unit names such as name@instance.service are fine.
scan "email address" \
  '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' \
  '.*@[A-Za-z0-9.-]+\.service|.*@example\.(com|org|net)|.*@users\.noreply\.github\.com'

# Host names that only resolve inside a private network.
scan "private host name" \
  '[A-Za-z0-9-]+\.(local|lan|internal|intranet|corp|localdomain|home\.arpa)([^A-Za-z0-9.-]|$)' '' -i

# Keys, certificates and tokens.
scan "private key" 'BEGIN [A-Z ]*PRIVATE KEY'
scan "certificate" 'BEGIN CERTIFICATE'
scan "SSH public key" '(ssh-(rsa|dss|ed25519)|ecdsa-sha2-nistp[0-9]+) AAAA[A-Za-z0-9+/]+'
scan "token (UUID form)" '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
scan "key (base64, 44 characters)" '(^|[^A-Za-z0-9+/])[A-Za-z0-9+/]{43}=([^A-Za-z0-9+/=]|$)'
# A commit id of 40 characters right after an at sign pins an action or a dependency
# to one commit, and is fine.
scan "long hexadecimal string" '(^|[^0-9A-Fa-f])[0-9A-Fa-f]{32,}([^0-9A-Fa-f]|$)' \
  '@[0-9a-f]{40}[^0-9A-Fa-f]?'
scan "token (a known shape)" \
  '(gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9_-]{20,}|hf_[A-Za-z0-9]{30,}|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.)'
scan "secret written out" \
  '(token|secret|password|passwd|api[_-]?key)[A-Za-z_]*["'"'"' ]*[:=]["'"'"' ]*[A-Za-z0-9+/_-]{12,}' '' -i

# A time zone names a region.
scan "time zone" \
  '(Africa|America|Antarctica|Asia|Atlantic|Australia|Europe|Indian|Pacific)/[A-Z][A-Za-z_-]+'

# Words that tie the machines to a place. Alphabetical, and not complete.
scan "location" \
  '(my|our|the) (attic|basement|bedroom|cage|closet|colo|data ?center|garage|hall|living room|office|rack|server room|shed|shop|storage unit|warehouse|workshop)([^a-z]|$)|(^|[^a-z])at (the office|work)([^a-z]|$)|(at|in) my (apartment|house|office|place|shop)([^a-z]|$)|(^|[^a-z])(at|from) home([^a-z]|$)|home ?lab|my home' '' -i

# Your own private names. Neither the expression nor the matching line is ever printed.
if [ -f "$deny" ]; then
  n=0
  while IFS= read -r pat || [ -n "$pat" ]; do
    n=$((n + 1))
    pat="${pat%$'\r'}"
    case "$pat" in '' | '#'*) continue ;; esac
    grep -r -n -H -I -i -E --exclude-dir=.git --exclude=.opsec-denylist \
      -- "$pat" "$root" > "$tmp/raw" 2> /dev/null
    if [ $? -gt 1 ]; then
      echo "== line $n of the private list could not be searched for"
      broken=1
      continue
    fi
    grep -n -i -E -- "$pat" "$tmp/names" 2> /dev/null | sed 's/^/(file name):/' >> "$tmp/raw"
    if [ -s "$tmp/raw" ]; then
      found=1
      echo "== private name (line $n of the private list)"
      cut -d: -f1,2 "$tmp/raw" | sed 's/^(file name):.*/(a file name)/' | uniq
    fi
  done < "$deny"
else
  echo "note: no private list, so only the generic patterns were checked"
fi

# Files that grep does not read. They fail the check until someone has looked at them.
grep -r -L -I --exclude-dir=.git -e '' "$root" > "$tmp/unread" 2> /dev/null
if [ -s "$tmp/unread" ]; then
  echo "== not read, because binary or empty. Look at these yourself. A picture can"
  echo "   carry a place, a device name and a date. Then run with OPSEC_ALLOW_UNREAD=1:"
  sed 's/^/      /' "$tmp/unread"
  if [ "${OPSEC_ALLOW_UNREAD:-0}" != 1 ]; then found=1; fi
fi

if [ "$broken" -ne 0 ]; then
  echo "opsec-check: could not finish, see above"
  exit 2
fi
if [ "$found" -ne 0 ]; then
  echo "opsec-check: review the places above (--show prints the lines)"
  exit 1
fi
echo "opsec-check: these patterns found nothing. That is not proof. Read it as a stranger would."
