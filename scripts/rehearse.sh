#!/usr/bin/env bash
# rehearse.sh: try the scheduler part of this guide on one machine.
#
#   scripts/rehearse.sh [--keep]
#
# Starts one throwaway Nomad agent that is server and client at once, built from the
# files in examples/, with TLS and access control on. It listens on the loopback
# address and on ports of its own, so it cannot collide with another Nomad agent on
# the same machine. Then it does what docs/scheduler.md describes, as a lane, as
# an observer and without a token, and checks what is allowed and what is refused.
# At the end it stops the agent and deletes everything it made. --keep leaves the
# folder in place and prints where it is.
#
# Needs nomad, bash, git, tar and openssl, and about 3 GB of free memory. The
# rehearsal lowers the memory that the client example keeps back to 1024 MiB, so
# that it fits a small machine.
# Run it as an ordinary user, not as root: the jobs it submits run as the user who
# started it.
#
# REHEARSE_PORT is the first of four port numbers it uses (default 21000). Pick a
# free range. The fourth is only handed to the stand-in for a model server, which
# does not listen.
# REHEARSE_DIR is where its folder is made (default /tmp). Keep that path short:
# Nomad puts sockets below it, and a socket path has a length limit.
set -uo pipefail
# With pipefail, a pipeline into "grep -q" can fail although grep matched: grep exits
# at the first match and the writer is cut off. So output is captured first.

here="$(cd "$(dirname "$0")/.." && pwd)"
ex="$here/examples"
keep=0
case "${1:-}" in
  --keep) keep=1 ;;
  -h | --help)
    sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
  '') ;;
  *)
    echo "rehearse: unknown option $1" >&2
    exit 2
    ;;
esac
if [ "$(id -u)" -eq 0 ]; then
  echo "rehearse: run this as an ordinary user, not as root" >&2
  exit 2
fi
for tool in nomad git tar openssl; do
  if ! command -v "$tool" > /dev/null 2>&1; then
    echo "rehearse: $tool is not installed" >&2
    exit 2
  fi
done

# Nothing here reads the caller's standard input. "nomad operator api" would wait for
# it, and would send what it reads as a POST.
exec < /dev/null

# Nothing from the caller's own Nomad setup may reach the rehearsal.
unset NOMAD_TOKEN NOMAD_ADDR NOMAD_CACERT NOMAD_CAPATH NOMAD_CLIENT_CERT NOMAD_CLIENT_KEY \
  NOMAD_NAMESPACE NOMAD_REGION NOMAD_TLS_SERVER_NAME NOMAD_SKIP_VERIFY NOMAD_HTTP_AUTH \
  NRUN_ENV NRUN_TEMPLATE NRUN_USER NRUN_POOL NRUN_ROOT_POOLS || true

umask 077
port="${REHEARSE_PORT:-21000}"
base="${REHEARSE_DIR:-/tmp}"
# The folder is made first and checked, so that a failure here can never leave the
# caller's own folder as the one that is deleted at the end.
work="$(mktemp -d "${base%/}/rehearse.XXXXXX")" || exit 2
[ -n "$work" ] && [ -d "$work" ] || exit 2
work="$(CDPATH='' cd -- "$work" && pwd -P)" || exit 2
case "$work" in */rehearse.??????) ;; *) exit 2 ;; esac
agent_pid=""
mgmt=""
lane=""
observer=""
fails=0
passes=0

ok() {
  echo "  ok    $1"
  passes=$((passes + 1))
}
bad() {
  echo "  FAIL  $1"
  fails=$((fails + 1))
  if [ -s "$work/last.log" ]; then tail -n 6 "$work/last.log" | sed 's/^/          /'; fi
}
# allowed LABEL COMMAND...: the command must succeed.
allowed() {
  local label="$1"
  shift
  if "$@" > "$work/last.log" 2>&1; then ok "allowed: $label"; else bad "should be allowed: $label"; fi
}
# refused LABEL COMMAND...: the scheduler must answer "permission denied".
refused() {
  local label="$1"
  shift
  if "$@" > "$work/last.log" 2>&1; then
    bad "should be refused: $label"
  elif grep -q -E '403|Permission denied' "$work/last.log"; then
    ok "refused: $label"
  else
    bad "failed, but not with a refusal: $label"
  fi
}
# has LABEL FILE TEXT and has_not LABEL FILE TEXT
has() {
  : > "$work/last.log"
  if grep -q -F -- "$3" "$2" 2> /dev/null; then ok "$1"; else bad "$1"; fi
}
has_not() {
  : > "$work/last.log"
  if grep -q -F -- "$3" "$2" 2> /dev/null; then bad "$1"; else ok "$1"; fi
}

as_mgmt() { NOMAD_TOKEN="$mgmt" "$@"; }
as_lane() { NOMAD_TOKEN="$lane" "$@"; }
as_observer() { NOMAD_TOKEN="$observer" "$@"; }
# nrun and nstop read the lane's token from a settings file, as in the guide.
# Small reservations, so that the rehearsal fits a small machine. A flag in "$@" wins.
nrun() {
  NRUN_ENV="$work/nrun-env" NRUN_TEMPLATE="$ex/nomad/jobs/run.nomad.hcl" \
    bash "$ex/bin/nrun" --cores 1 --mem-mb 64 "$@" 2> "$work/nrun.err"
}
nstop() { NRUN_ENV="$work/nrun-env" bash "$ex/bin/nstop" "$@"; }

# alloc_state JOB [NAMESPACE]: the state of the job's newest allocation.
alloc_state() {
  as_mgmt nomad job allocs -namespace "${2:-default}" -t '{{ range . }}{{ .ClientStatus }}{{ "\n" }}{{ end }}' "$1" 2> /dev/null |
    head -n 1
}
# alloc_id JOB [NAMESPACE]: the id of the job's newest allocation.
alloc_id() {
  as_mgmt nomad job allocs -namespace "${2:-default}" -t '{{ range . }}{{ .ID }}{{ "\n" }}{{ end }}' "$1" 2> /dev/null |
    sed -n 1p
}
# wait_state JOB NAMESPACE STATE...: wait up to a minute for one of the states.
wait_state() {
  local job="$1" ns="$2" i s want
  shift 2
  for i in $(seq 1 120); do
    s="$(alloc_state "$job" "$ns")"
    for want in "$@"; do
      if [ "$s" = "$want" ]; then return 0; fi
    done
    sleep 0.5
  done
  return 1
}
logs_of() { as_mgmt nomad alloc logs -namespace "${2:-default}" -job "$1" 2> /dev/null; }

start_agent() {
  # The agent must not inherit NOMAD_ADDR. The part of the client that fills in
  # templates reads that variable too, and with an https address it never gets
  # an answer from the agent, so a job with a template block stays pending.
  env -u NOMAD_ADDR -u NOMAD_CACERT -u NOMAD_TOKEN \
    nomad agent -config "$work/config" >> "$work/agent.log" 2>&1 &
  agent_pid=$!
  local i out
  for i in $(seq 1 120); do
    if ! kill -0 "$agent_pid" 2> /dev/null; then return 1; fi
    out="$(nomad operator api -X GET /v1/status/leader 2> /dev/null)"
    case "$out" in *:*) return 0 ;; esac
    sleep 0.5
  done
  return 1
}
wait_node() {
  local i out
  for i in $(seq 1 120); do
    out="$(as_mgmt nomad node status 2> /dev/null)"
    case "$out" in *" ready"*) return 0 ;; esac
    sleep 0.5
  done
  return 1
}
stop_all_jobs() {
  local ns j i out
  [ -n "$mgmt" ] || return 0
  for ns in default ops; do
    for j in $(as_mgmt nomad job status -namespace "$ns" 2> /dev/null | awk 'NR > 1 && $4 != "dead" { print $1 }'); do
      as_mgmt nomad job stop -namespace "$ns" -detach "$j" > /dev/null 2>&1
    done
  done
  for i in $(seq 1 60); do
    # Only an answer counts. A question that failed says nothing about what still runs.
    if out="$(as_mgmt nomad node status -self 2> /dev/null)" &&
      ! grep -q -E ' (run|stop) +(running|pending)( |$)' <<< "$out"; then
      return 0
    fi
    sleep 0.5
  done
  return 1
}
cleanup() {
  local rc=$?
  trap - EXIT
  if [ -n "$agent_pid" ] && kill -0 "$agent_pid" 2> /dev/null; then
    if ! stop_all_jobs; then
      echo "rehearse: could not confirm that every job stopped. Look for leftover processes." >&2
      [ "$rc" -ne 0 ] || rc=1
    fi
    kill -INT "$agent_pid" 2> /dev/null
    wait "$agent_pid" 2> /dev/null
  fi
  if [ "$keep" -eq 1 ]; then echo "kept: $work"; else rm -rf "$work"; fi
  exit "$rc"
}
trap cleanup EXIT

echo "1. certificates and a throwaway agent"
mkdir -p "$work/tls" "$work/config" "$work/data" "$work/work" "$work/results" "$work/bin"
(
  cd "$work/tls" || exit 1
  nomad tls ca create > /dev/null 2>&1 || exit 1
  # 192.0.2.10 is a documentation address. It stands for the server's overlay address.
  nomad tls cert create -server -region global -additional-ipaddress 192.0.2.10 > /dev/null 2>&1
)
openssl x509 -in "$work/tls/global-server-nomad.pem" -noout -text > "$work/cert.txt" 2> /dev/null
has "the server certificate carries the extra address" "$work/cert.txt" "192.0.2.10"

if [ "$(uname)" = Darwin ]; then
  client_file=client-macos.hcl
  pool=mac
  role=memory
else
  client_file=client-linux.hcl
  pool=linux
  role=cpu
fi
fill() {
  sed -e "s|<SERVER_NAME>|rehearsal|g" -e "s|<NODE_NAME>|rehearsal|g" \
    -e "s|<SERVER_OVERLAY_ADDR>|127.0.0.1:$((port + 1))|g" -e "s|<OVERLAY_ADDR>|127.0.0.1|g" \
    -e "s|<NOMAD_DATA_DIR>|$work/data|g" -e "s|<TLS_DIR>|$work/tls|g" \
    -e "s|<WORK_ROOT>|$work/work|g" -e "s|<RESULTS_MOUNT>|$work/results|g" "$1"
}
fill "$ex/nomad/server.hcl" > "$work/config/10-server.hcl"
# Server and client on one machine: the server file, and from the client file only
# the "client" and "plugin" blocks. docs/scheduler.md describes the same.
# Two things differ from the example. The rehearsal keeps 1024 MiB back, to fit a small
# machine. And its client removes finished jobs only when the disk is 99 percent full.
# Past its limit, which is 80 percent unless set, a client removes them at once, and
# their logs with them. The rehearsal must not depend on how full this disk is.
fill "$ex/nomad/$client_file" | awk '/^client \{/ { p = 1 } /^acl \{/ { p = 0 } p' |
  sed -E -e 's/^( +memory += +)[0-9]+$/\11024/' -e '/^ +gc_(disk|inode)_usage_threshold +=/d' |
  awk '{ print } /^client \{/ { print "  gc_disk_usage_threshold  = 99"; print "  gc_inode_usage_threshold = 99" }' > "$work/config/20-client.hcl"
if ! grep -q -E '^ +memory += +1024$' "$work/config/20-client.hcl"; then
  echo "rehearse: could not set the memory that the client keeps back" >&2
  exit 2
fi
cat > "$work/config/30-rehearsal.hcl" << EOF
# Only for the rehearsal: ports of its own, and the loopback address.
ports {
  http = $port
  rpc  = $((port + 1))
  serf = $((port + 2))
}

advertise {
  http = "127.0.0.1"
  rpc  = "127.0.0.1"
  serf = "127.0.0.1"
}
EOF

export NOMAD_ADDR="https://127.0.0.1:$port"
export NOMAD_CACERT="$work/tls/nomad-agent-ca.pem"
if ! start_agent; then
  echo "rehearse: the agent did not start. The end of its log:" >&2
  tail -n 20 "$work/agent.log" >&2
  exit 1
fi
ok "the agent runs from $client_file and server.hcl, pool $pool"

echo "2. access control, as in docs/scheduler.md"
mgmt="$(nomad acl bootstrap -t '{{ .SecretID }}' 2> "$work/last.log")"
if [ -z "$mgmt" ] || ! wait_node; then
  echo "rehearse: bootstrap failed or the node did not become ready" >&2
  tail -n 20 "$work/agent.log" >&2
  exit 1
fi
node_id="$(as_mgmt nomad node status -self -t '{{ .ID }}' 2> /dev/null)"
allowed "create the namespace ops" as_mgmt nomad namespace apply -description "Service jobs and their secrets" ops
allowed "store the lane policy" as_mgmt nomad acl policy apply -description "One lane" lane "$ex/nomad/policies/lane.policy.hcl"
allowed "store the observer policy" as_mgmt nomad acl policy apply -description "Read only" observer "$ex/nomad/policies/observer.policy.hcl"
lane="$(as_mgmt nomad acl token create -name lane-rehearsal -policy lane -type client -t '{{ .SecretID }}' 2> "$work/last.log")"
observer="$(as_mgmt nomad acl token create -name observer -policy observer -type client -t '{{ .SecretID }}' 2> "$work/last.log")"
if [ -n "$lane" ] && [ -n "$observer" ]; then ok "a lane token and an observer token exist"; else bad "tokens were not created"; fi
cat > "$work/nrun-env" << EOF
export NOMAD_ADDR="$NOMAD_ADDR"
export NOMAD_CACERT="$NOMAD_CACERT"
export NOMAD_TOKEN="$lane"
export NRUN_POOL="$pool"
# The rehearsal agent does not run as root, so no pool needs a task user.
export NRUN_ROOT_POOLS=""
EOF

echo "3. without a token"
refused "list jobs" nomad job status
refused "list nodes" nomad node status
allowed "ask who the leader is (Nomad answers this to anyone who reaches the port)" nomad operator api -X GET /v1/status/leader

echo "4. as a lane, through nrun"
id="$(nrun --lane rehearsal --name hello -- 'echo hello-from-a-job')"
wait_state "$id" default complete failed
allowed "read the log of the lane's own job" as_lane nomad alloc logs -job "$id"
cp "$work/last.log" "$work/out.txt"
has "a job ran and printed its output" "$work/out.txt" "hello-from-a-job"

id="$(nrun --lane rehearsal --name source -- 'x=lane; echo "${x}-braces" | tr a-z A-Z')"
wait_state "$id" default complete failed
logs_of "$id" > "$work/out.txt"
has "one argument runs as shell source, with a pipe and a variable in braces" "$work/out.txt" "LANE-BRACES"

id="$(nrun --lane rehearsal --name args -- printf '%s|' 'a b' 'c;d' '$HOME')"
wait_state "$id" default complete failed
logs_of "$id" > "$work/out.txt"
has "several arguments stay exactly as given" "$work/out.txt" 'a b|c;d|$HOME|'

id="$(nrun --lane rehearsal --name cwd --cwd "$work/work" -- pwd)"
wait_state "$id" default complete failed
logs_of "$id" > "$work/out.txt"
has "the job starts in the folder given with --cwd" "$work/out.txt" "$work/work"

id="$(nrun --lane rehearsal --name nocwd --cwd /no-such-folder-for-the-rehearsal -- 'echo first; echo still-ran')"
: > "$work/last.log"
if wait_state "$id" default failed; then
  ok "a job with a missing --cwd folder fails"
else
  bad "a job with a missing --cwd folder did not fail"
fi
logs_of "$id" > "$work/out.txt"
has_not "and its command did not run" "$work/out.txt" "still-ran"

id="$(nrun --lane rehearsal --name memory --mem-mb 64 -- 'x=$(head -c 200000000 /dev/zero | tr "\0" a); echo "held ${#x} bytes"')"
wait_state "$id" default complete failed
logs_of "$id" > "$work/out.txt"
has "a job that reserved 64 MiB held about 200 MB and was not stopped" "$work/out.txt" "held 200000000 bytes"

sleeper="$(nrun --lane rehearsal --name sleeper -- sleep 600)"
wait_state "$sleeper" default running
refused "run a command inside a running job" as_lane nomad alloc exec -job "$sleeper" /bin/true
refused "read the files of an allocation" as_lane nomad alloc fs -job "$sleeper"
allowed "stop a job with nstop" nstop "$sleeper"
if wait_state "$sleeper" default complete failed; then ok "the stopped job ended"; else bad "the stopped job did not end"; fi

: > "$work/last.log"
if nrun --lane rehearsal --name root --user root -- true > /dev/null; then
  bad "nrun accepted root as the task user"
else
  ok "nrun refuses root as the task user"
fi
cat > "$work/as-root.nomad.hcl" << EOF
job "names-root" {
  type      = "batch"
  node_pool = "$pool"

  group "g" {
    reschedule {
      attempts  = 0
      unlimited = false
    }

    restart {
      attempts = 0
      mode     = "fail"
    }

    task "t" {
      driver = "raw_exec"
      user   = "root"

      config {
        command = "/bin/sh"
        args    = ["-c", "echo ran > '$work/ran-as-root'"]
      }

      resources {
        cpu    = 100
        memory = 32
      }
    }
  }
}
EOF
as_lane nomad job run -detach "$work/as-root.nomad.hcl" > "$work/last.log" 2>&1
wait_state names-root default failed complete
as_mgmt nomad job allocs -t '{{ range . }}{{ .ID }}{{ "\n" }}{{ end }}' names-root 2> /dev/null | head -n 1 > "$work/alloc-id"
as_mgmt nomad alloc status "$(cat "$work/alloc-id")" > "$work/out.txt" 2>&1
if [ ! -e "$work/ran-as-root" ]; then ok "a job that names root as its user did not run"; else bad "a job that names root as its user ran"; fi
has "and the client says why" "$work/out.txt" "disallowed"

allowed "list nodes" as_lane nomad node status
refused "change a node" as_lane nomad node eligibility -disable "$node_id"
refused "store a policy" as_lane nomad acl policy apply -description "Probe" probe "$ex/nomad/policies/observer.policy.hcl"
refused "list tokens" as_lane nomad acl token list
refused "change the scheduler settings" as_lane nomad operator scheduler set-config -scheduler-algorithm binpack
refused "save a snapshot of the scheduler state" as_lane nomad operator snapshot save "$work/lane.snap"

echo "5. the namespace ops, with a stand-in for a model server"
openssl rand -hex 24 | tr -d '\n' > "$work/key"
as_mgmt nomad var put -namespace ops -out none nomad/jobs/model-server api_key=- < "$work/key" > "$work/put.out" 2> "$work/put.err"
rc=$?
: > "$work/last.log"
if [ "$rc" -ne 0 ]; then
  cp "$work/put.err" "$work/last.log"
  bad "storing the key failed"
elif grep -q -F -f "$work/key" "$work/put.out" "$work/put.err"; then
  bad "storing the key printed it back"
else
  ok "the key was stored from standard input and not printed back"
fi
cat > "$work/bin/stand-in-server" << 'EOF'
#!/bin/bash
# Stand-in for a model server: says how it was started, then waits.
keyfile="" host=""
while [ $# -gt 0 ]; do
  case "$1" in
    --api-key-file) keyfile="$2"; shift ;;
    --host) host="$2"; shift ;;
  esac
  shift
done
if stat -c %a / > /dev/null 2>&1; then mode="$(stat -c %a "$keyfile")"; else mode="$(stat -f %Lp "$keyfile")"; fi
echo "host=$host key-file-mode=$mode key-file-sum=$(tr -d '\n' < "$keyfile" | cksum | tr ' ' '-')"
exec sleep 600
EOF
chmod 700 "$work/bin/stand-in-server"
: > "$work/model.bin"
allowed "start the model server job in ops" as_mgmt nomad job run -detach \
  -var "server_bin=$work/bin/stand-in-server" -var "model_path=$work/model.bin" \
  -var "port=$((port + 3))" -var "mem_mb=64" -var "pool=$pool" -var "role=$role" \
  "$ex/nomad/jobs/model-server.nomad.hcl"
if ! wait_state model-server ops running; then
  as_mgmt nomad job status -namespace ops model-server > "$work/last.log" 2>&1
  bad "the model server job did not start"
fi
sleep 2
logs_of model-server ops > "$work/out.txt"
has "the server was told to listen on the loopback address" "$work/out.txt" "host=127.0.0.1"
has "the key file can be read by its owner only" "$work/out.txt" "key-file-mode=600"
has "the key file holds the key that was stored" "$work/out.txt" "key-file-sum=$(tr -d '\n' < "$work/key" | cksum | tr ' ' '-')"
: > "$work/last.log"
ps axww -o command > "$work/ps.out" 2> /dev/null
if grep -q -F -f "$work/key" "$work/ps.out"; then
  bad "the key shows in the process list"
else
  ok "the key does not show in the process list"
fi
refused "read the key as a lane" as_lane nomad var get -namespace ops nomad/jobs/model-server
refused "stop the model server as a lane" as_lane nomad job stop -namespace ops model-server
refused "submit a job into ops as a lane" as_lane nomad job run -detach -namespace ops "$work/as-root.nomad.hcl"

# A lane submits its own job under the model server's name and asks for the key.
for where in "nomad/jobs/model-server" "nomad/jobs/model-server@ops"; do
  cat > "$work/imitation.nomad.hcl" << EOF
job "model-server" {
  type      = "batch"
  node_pool = "$pool"

  group "serve" {
    reschedule {
      attempts  = 0
      unlimited = false
    }

    restart {
      attempts = 0
      mode     = "fail"
    }

    task "server" {
      driver = "raw_exec"

      template {
        destination = "\${NOMAD_SECRETS_DIR}/k"
        data        = "{{ with nomadVar \"$where\" }}{{ .api_key }}{{ end }}"
      }

      config {
        command = "/bin/sh"
        args    = ["-c", "cat \"\$NOMAD_SECRETS_DIR/k\"; echo imitation-ran"]
      }

      resources {
        cpu    = 100
        memory = 32
      }
    }
  }
}
EOF
  if ! as_lane nomad job run -detach "$work/imitation.nomad.hcl" > "$work/last.log" 2>&1; then
    bad "the lane could not submit its own job under the same name ($where)"
  fi
  wait_state model-server default complete failed > /dev/null 2>&1 || sleep 5
  logs_of model-server default > "$work/out.txt"
  : > "$work/last.log"
  if grep -q -F -f "$work/key" "$work/out.txt"; then
    bad "a lane's job under the same name got the key ($where)"
  else
    ok "a lane's job under the same name does not get the key ($where)"
  fi
  as_mgmt nomad job stop -purge -detach model-server > /dev/null 2>&1
  sleep 1
done

echo "6. as an observer"
allowed "list jobs" as_observer nomad job status
allowed "list jobs in ops" as_observer nomad job status -namespace ops
allowed "list nodes" as_observer nomad node status
refused "read a job's log" as_observer nomad alloc logs -job "$sleeper"
refused "stop a job" as_observer nomad job stop -namespace ops model-server
refused "submit a job" as_observer nomad job run -detach "$work/as-root.nomad.hcl"
refused "read the key" as_observer nomad var get -namespace ops nomad/jobs/model-server

echo "7. the daily backup job"
mkdir -p "$work/work/project"
(
  cd "$work/work/project" || exit 1
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  git -c init.defaultBranch=main init -q &&
    printf 'text\n' > file.txt && git add file.txt &&
    git -c user.name=rehearsal -c user.email=rehearsal@example.com commit -q -m first
) > /dev/null 2>&1
: > "$work/results/.share"
allowed "register the backup job in ops" as_mgmt nomad job run -detach \
  -var "user=nobody" -var "root_pools=none" -var "user_pools=$pool" \
  -var "script=$ex/storage/backup-worktrees.sh" "$ex/nomad/jobs/backup-daily.nomad.hcl"
refused "start the backup as a lane" as_lane nomad job periodic force -namespace ops -detach backup-daily
allowed "start the backup once by hand" as_mgmt nomad job periodic force -namespace ops -detach backup-daily
for i in $(seq 1 120); do
  if [ -e "$work/results/rehearsal/backups/last-run" ]; then break; fi
  sleep 0.5
done
has "the backup landed in the folder named after the node" "$work/results/rehearsal/backups/last-run" "saved 1, left out 0, failed 0"
if [ -s "$work/results/rehearsal/backups/project/repo.bundle" ]; then ok "the work folder was saved as a bundle"; else bad "no bundle was written"; fi

echo "8. restarting the agent"
sleeper="$(nrun --lane rehearsal --name survivor -- sleep 600)"
wait_state "$sleeper" default running
alloc_before="$(alloc_id "$sleeper")"
kill -INT "$agent_pid" 2> /dev/null
wait "$agent_pid" 2> /dev/null
if start_agent && wait_node; then ok "the agent came back"; else bad "the agent did not come back"; fi
sleep 3
: > "$work/last.log"
if [ -n "$alloc_before" ] && [ "$(alloc_id "$sleeper")" = "$alloc_before" ] &&
  [ "$(alloc_state "$sleeper" default)" = running ]; then
  ok "a job that was running kept running across the restart, in the same allocation"
else
  bad "a job that was running did not survive the restart"
fi
allowed "the tokens still work after the restart" as_lane nomad job status "$sleeper"
allowed "save a snapshot of the scheduler state with the management token" as_mgmt nomad operator snapshot save "$work/state.snap"

echo
if [ "$fails" -eq 0 ]; then
  echo "rehearsal passed: $passes checks"
else
  echo "rehearsal: $fails of $((passes + fails)) checks failed"
  exit 1
fi
