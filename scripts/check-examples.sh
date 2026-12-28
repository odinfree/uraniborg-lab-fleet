#!/usr/bin/env bash
# check-examples.sh: check the examples with the Nomad command line tool.
#
#   scripts/check-examples.sh
#
# Needs "nomad" on the PATH. No scheduler is contacted: the address below points at a
# closed port on purpose. Placeholders are replaced by harmless test values in a
# temporary copy. The examples themselves are not changed.
#
# This checks that the files parse. scripts/rehearse.sh goes further and runs them.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
ex="$here/examples"
tmpdir="${TMPDIR:-/tmp}"
work="$(mktemp -d "${tmpdir%/}/check-examples.XXXXXX")"
trap 'rm -rf "${work:?}"' EXIT

export NOMAD_ADDR="http://127.0.0.1:9"
unset NOMAD_TOKEN NOMAD_CACERT NOMAD_NAMESPACE NOMAD_REGION || true
unset NRUN_USER NRUN_POOL NRUN_ROOT_POOLS NRUN_ENV NRUN_TEMPLATE || true

fill() {
  sed -e "s|<SERVER_NAME>|check-server|g" -e "s|<NODE_NAME>|check-node|g" \
    -e "s|<SERVER_OVERLAY_ADDR>|127.0.0.1|g" -e "s|<OVERLAY_ADDR>|127.0.0.1|g" \
    -e "s|<NOMAD_DATA_DIR>|$work/data|g" -e "s|<TLS_DIR>|$work/tls|g" \
    -e "s|<NOMAD_PLUGIN_DIR>|$work/plugins|g" -e "s|<WORK_ROOT>|$work/work|g" \
    -e "s|<RESULTS_MOUNT>|$work/results|g" "$1"
}

nrun_dry() {
  NRUN_ENV=/dev/null NRUN_TEMPLATE="$ex/nomad/jobs/run.nomad.hcl" bash "$ex/bin/nrun" --dry-run "$@"
}

echo "1. format of every HCL file"
nomad fmt -check -recursive "$ex/nomad"

echo "2. throwaway certificates, made the way docs/scheduler.md describes"
mkdir -p "$work/tls"
(
  cd "$work/tls"
  nomad tls ca create > /dev/null
  # 192.0.2.10 is a documentation address. It stands for the server's overlay address.
  nomad tls cert create -server -region global -additional-ipaddress 192.0.2.10 > /dev/null
  nomad tls cert create -client > /dev/null
)

echo "3. agent configs"
for f in server client-linux client-macos client-gpu; do
  fill "$ex/nomad/$f.hcl" > "$work/$f.hcl"
  if grep -q -E '<[A-Z_]+>' "$work/$f.hcl"; then
    echo "placeholder without a test value in $f.hcl" >&2
    exit 1
  fi
  nomad config validate "$work/$f.hcl" > /dev/null
  echo "   $f.hcl"
done

echo "4. job files (parsed, not submitted)"
nrun_dry --lane check --name dry --gpu --user worker --cwd /srv/tree -- 'echo ${X} %{y}' > "$work/source.json"
# The client reads the command once more, so both markers must arrive doubled.
grep -q -F '"cmd": "echo $${X} %%{y}"' "$work/source.json"
nrun_dry --lane check --name dry --pool mac -- printf '%s\n' 'a b' > "$work/args.json"
# Several arguments stay separate: the space inside the last one arrives quoted.
grep -q -F '"cmd": "printf %s\\\\n a\\ b"' "$work/args.json"
echo "   run.nomad.hcl through nrun --dry-run"
if nrun_dry --lane check --name dry --pool linux -- true > /dev/null 2>&1; then
  echo "nrun accepted a job without a task user for a pool whose agents run as root" >&2
  exit 1
fi
if nrun_dry --lane check --name dry --pool linux --user root -- true > /dev/null 2>&1; then
  echo "nrun accepted root as the task user" >&2
  exit 1
fi
echo "   nrun refuses a job that would run as root"
nomad job run -output -var "server_bin=/opt/server" -var "model_path=/opt/model" \
  -var "port=1" -var "mem_mb=1024" "$ex/nomad/jobs/model-server.nomad.hcl" > /dev/null
echo "   model-server.nomad.hcl"
nomad job run -output -var "user=worker" "$ex/nomad/jobs/backup-daily.nomad.hcl" > /dev/null
if nomad job run -output -var "user=root" "$ex/nomad/jobs/backup-daily.nomad.hcl" > /dev/null 2>&1; then
  echo "backup-daily.nomad.hcl accepted root as the backup user" >&2
  exit 1
fi
echo "   backup-daily.nomad.hcl"

echo "5. shell syntax"
for f in "$ex/bin/nrun" "$ex/bin/nstop" "$ex/storage/backup-worktrees.sh" "$here"/scripts/*.sh; do
  bash -n "$f"
  echo "   ${f#"$here"/}"
done

if command -v plutil > /dev/null 2>&1; then
  echo "6. launchd file"
  plutil -lint "$ex/services/lab.nomad.agent.plist" > /dev/null
  echo "   lab.nomad.agent.plist"
fi

echo "all checks passed"
