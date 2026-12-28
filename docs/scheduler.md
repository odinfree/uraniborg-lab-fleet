# Scheduler

[Nomad](https://developer.hashicorp.com/nomad/docs) is one program that runs on every machine. One machine runs it as the server and decides where jobs go. The others run it as clients and do the work. This page sets it up with encryption and access rules from the first minute. Then it adds `nrun`, a small wrapper that turns one shell command into one job.

This page describes the setup that this guide builds. It is not an inventory of my own machines, and [OPSEC](opsec.md) explains why.

`scripts/rehearse.sh` runs the parts of this page that one machine can show, against a throwaway scheduler. Where the page says "seen in the rehearsal", that script checks it. Run it yourself before you set up real machines.

## 1. Install Nomad on every machine

Follow the [install page](https://developer.hashicorp.com/nomad/install). Use the same release on all machines.

Nomad listens on three ports. The [requirements page](https://developer.hashicorp.com/nomad/docs/deploy/production/requirements) lists them. Allow them on the overlay network only.

## 2. Create certificates

Nomad encrypts and authenticates its own traffic with TLS. Create a certificate authority once, on the laptop, in an empty folder.

```bash
nomad tls ca create
nomad tls cert create -server -region global -additional-ipaddress <SERVER_OVERLAY_ADDR>
nomad tls cert create -client
```

This writes the CA file `nomad-agent-ca.pem`, a server pair (`global-server-nomad.pem` and its key) and a client pair (`global-client-nomad.pem` and its key).

- The server certificate must carry the address you connect to. Without `-additional-ipaddress`, the command line tool refuses the server when you reach it by its overlay address.
- Make one client pair per machine. The command does not overwrite a pair, so move each pair into a folder for its machine before you make the next one. Nomad does not check a revocation list. A stolen pair stays valid until it expires, or until you replace the authority and every certificate ([Operations](operations.md)).
- Copy the CA file and the server pair to the server. Copy the CA file and one client pair to each client.
- Keep `nomad-agent-ca-key.pem` off the lab machines. Whoever holds it can make a certificate that the cluster trusts.
- Never commit any of these files.

A server certificate lets its holder act as a server, so it does not belong on machines that are only clients. A machine that is both server and client uses the server pair.

The examples do not ask people who use the command line for a certificate of their own. A token decides what a request may do. The [TLS guide](https://developer.hashicorp.com/nomad/docs/secure/traffic/tls) has more, including a gossip key that a cluster with several servers needs.

## 3. Start the server

Fill in [`server.hcl`](../examples/nomad/server.hcl) and start the agent with it. The service files in step 5 keep it running.

```bash
nomad agent -config <NOMAD_CONFIG_DIR>
```

Two settings in that file shape how the cluster behaves.

- `scheduler_algorithm = "spread"` prefers the emptiest node.
- The `preemption_config` block turns preemption off, so a running job is never stopped to make room.

The server reads the `default_scheduler_config` block only when the cluster starts for the first time. Later changes go through `nomad operator scheduler set-config`.

To make one machine server and client at once, put the server file into the config folder together with the `client` and `plugin` blocks of a client file, and use the server certificate pair. The rehearsal builds its scheduler this way.

## 4. Turn on access control

With `acl { enabled = true }` every request needs a token. Create the first token from the laptop.

```bash
export NOMAD_ADDR=https://<SERVER_OVERLAY_ADDR>:<NOMAD_HTTP_PORT>
export NOMAD_CACERT=<TLS_DIR>/nomad-agent-ca.pem
nomad acl bootstrap
```

`<NOMAD_HTTP_PORT>` is the port of Nomad's HTTP API from the requirements page.

The command prints the management token once. `Secret ID` is the token. `Accessor ID` is the handle you use later to delete it. The management token can do everything. Store it in a password manager and keep it off the lab machines.

Give it to this shell without showing it. The command waits for you to paste the token and press enter.

```bash
read -rs NOMAD_TOKEN && export NOMAD_TOKEN
```

Create a namespace for the service jobs, such as the model server and the backup. Lanes get no access to it.

```bash
nomad namespace apply -description "Service jobs" ops
```

Create narrow tokens for daily work, one per lane.

```bash
nomad acl policy apply -description "Lane: submit, watch and stop jobs" lane examples/nomad/policies/lane.policy.hcl
nomad acl token create -name "lane-<LANE>" -policy lane -type client
```

A read-only token is enough for anyone who only watches.

```bash
nomad acl policy apply -description "Read-only view" observer examples/nomad/policies/observer.policy.hcl
nomad acl token create -name "observer" -policy observer -type client
```

When you are done, take the management token out of the shell again.

```bash
unset NOMAD_TOKEN
```

| Token | Can | Cannot |
|---|---|---|
| Lane | Submit jobs in `default`, read their logs, stop them, see nodes | Use the namespace `ops`. Read variables. Run a command inside a running job or read its files. Change nodes, policies, tokens or scheduler settings. Save a snapshot. |
| Observer | See jobs in every namespace, see nodes | Submit or stop jobs. Read logs or variables. |
| No token | Get a few status answers, such as who the leader is | Everything else |

The rehearsal tries at least one request for every entry in this table.

The lanes share one namespace, so one lane can stop another lane's job. Give each lane its own namespace when that is not acceptable.

The [access control guide](https://developer.hashicorp.com/nomad/docs/secure/acl) has more. Nomad can also demand an introduction token before a new node may join, with [`nomad node intro create`](https://developer.hashicorp.com/nomad/commands/node/intro/create). That was not tried for this guide.

### What the tokens do not protect

A job is a command. The examples use the `raw_exec` driver, which Nomad's documentation describes as running a task without any isolation. So a lane token is as powerful as a shell on every client, as the user its tasks run as. Guard it like an SSH key.

- A task can read whatever its user can read on that node. That includes the files of other tasks of the same user, and the secrets the scheduler wrote for them.
- On a machine that is server and client at once, a task that runs as the agent's user can read the server's data folder and its certificate keys.
- The token rules limit what a lane can ask of the scheduler. They do not limit what a lane's jobs do on the machines.

The tokens keep honest lanes from stepping on each other and on the service jobs. They do not hold back a lane that turns hostile. This setup fits one owner who trusts every lane. It is wrong for strangers.

## 5. Add the clients

Pick the example that fits the machine, fill it in and start the agent.

| Machine | Example | Pool |
|---|---|---|
| Linux worker | [`client-linux.hcl`](../examples/nomad/client-linux.hcl) | `linux` |
| macOS node | [`client-macos.hcl`](../examples/nomad/client-macos.hcl) | `mac` |
| Linux node with an NVIDIA GPU | [`client-gpu.hcl`](../examples/nomad/client-gpu.hcl) | `gpu` |

- **Pools.** A node pool is created when its first node registers. Before that, a job for the pool is refused with the message that the pool does not exist.
- **Budgets.** `cpu_total_compute` sets the convention that 1000 MHz is one core. `reserved` is what the scheduler leaves alone, for the operating system and for you. The rest is the node's budget. Cores and memory are bookkeeping here. With `raw_exec`, nothing held a task to what it declared in the rehearsal. A root agent on Linux may hold a task to its memory figure through cgroups, so check that on your own nodes.
- **Meta.** `role` lets a job ask for a kind of machine. `work_root` and `results` tell the backup job where this node keeps its work folders and where the results share is mounted.
- **GPU.** The GPU example needs the [NVIDIA device plugin](https://developer.hashicorp.com/nomad/plugins/devices/nvidia). Nomad's documentation says that keeping a device to one task needs a container driver. With `raw_exec` the request is a count. The scheduler places one job per GPU among the jobs that ask for one, and nothing keeps a job that did not ask away from the GPU. This example was checked for syntax only.

Keep the agent running with the service manager of the operating system.

**Linux.** Use [`nomad.service`](../examples/services/nomad.service). It is a template that was not run here.

```bash
sudo systemctl enable --now nomad
```

**macOS.** Use [`lab.nomad.agent.plist`](../examples/services/lab.nomad.agent.plist). Create the folder for its log file first. A LaunchAgent runs only while its user is logged in, and the file does not make the overlay or the shares start before the agent. The file passed a syntax check and was not loaded here.

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/lab.nomad.agent.plist
```

Then check that the nodes arrived. Listing nodes needs a token, so load the observer token first.

```bash
read -rs NOMAD_TOKEN && export NOMAD_TOKEN
nomad node status
```

### Who a task runs as

With `raw_exec`, a task starts as the user of the agent unless the job names another user.

- **macOS.** The agent runs as your user once you are logged in, and so does every task.
- **Linux, as in the service file.** The agent runs as root, which Nomad's documentation asks for on clients. Every task must then name an unprivileged user, because a task that names none runs as root. Three things help. `nrun` refuses to submit a job for these pools without a task user, and refuses root. The client examples refuse a task that names root, which was seen in the rehearsal. And the backup job refuses root as its user. None of them stops a job file written by hand that names no user.
- **Linux, the stricter choice.** Add `User=<WORK_USER>` to the service file, and give that user the agent's data folder and its certificate files. The agent and every task then run as that user, and no job can run as root. A task must then name no user. Set `NRUN_ROOT_POOLS=""` in the `nrun` settings, and register the backup job with `-var "root_pools=none" -var "user_pools=linux,gpu,mac"`. Nomad's documentation calls an agent without root unsupported. The rehearsal runs this way on a GitHub-hosted Ubuntu runner and passes there. At start Nomad warned that reserved cores and NUMA-aware placement do not work without root. Try it on your own nodes before you depend on it.

## 6. Install nrun

`nrun` submits one shell command as one batch job. Copy these files to every machine that submits jobs.

```bash
mkdir -p ~/.local/bin ~/.config/nrun
install -m 755 examples/bin/nrun examples/bin/nstop ~/.local/bin/
cp examples/nomad/jobs/run.nomad.hcl ~/.config/nrun/run.nomad.hcl
```

Make sure `~/.local/bin` is on your `PATH`. Then tell it where the scheduler is. Create the file `~/.config/nrun/env` with these lines and make it readable by you only (`chmod 600`).

```bash
export NOMAD_ADDR=https://<SERVER_OVERLAY_ADDR>:<NOMAD_HTTP_PORT>
export NOMAD_CACERT=<TLS_DIR>/nomad-agent-ca.pem
export NOMAD_TOKEN=<LANE_TOKEN>
export NRUN_USER=<WORK_USER>
```

Submit a job.

```bash
nrun --lane docs --name build --cores 4 --mem-mb 8192 --cwd /srv/work/docs -- make all
```

Watch it, read its output, or stop it. The `nomad` commands need the same settings, so load the file first.

```bash
. ~/.config/nrun/env
nomad job status <JOB_ID>
nomad alloc logs -f -job <JOB_ID>
nstop <JOB_ID>
```

What `nrun` does.

- The job id is the lane, the name, the UTC time and a short random part. The list of jobs then shows who runs what.
- One argument after `--` is run as bash source, so quote a pipeline: `-- 'make clean && make all'`. Several arguments are run as one command with exactly those arguments.
- The command runs in bash, after the profile of the task user is loaded, in the folder given by `--cwd`. If that folder is missing, the job ends before the command runs.
- `--cwd` is a path on the target node. Nothing is copied. Pin the job with `--host` when the folder exists on one node only.
- The defaults are the pool `linux`, 2 cores, 4096 MiB and priority 50. `NRUN_POOL` changes the default pool.
- A job for a pool whose agents run as root needs a task user, from `--user` or from `NRUN_USER` in the settings. `NRUN_ROOT_POOLS` names those pools and defaults to `linux gpu`. For other pools `NRUN_USER` is not used.
- `--gpu` asks for one GPU and selects the `gpu` pool.
- `--dry-run` prints the job as JSON and submits nothing.
- Shell text such as `${VAR}` reaches the command unchanged. `nrun` protects it, because the Nomad client would otherwise read it as its own syntax. In a job file you write by hand, write `$${VAR}`.

## 7. Priority is a label

`--priority` sets Nomad's job priority, from 1 to 100. Nomad's [job documentation](https://developer.hashicorp.com/nomad/docs/job-specification/job) says that priority has an effect only when preemption is on, and that it does not decide which of several waiting jobs runs first. Preemption is off in this guide. So the number tells people what the owner wants first, and the scheduler does not act on it.

## 8. What to expect

These were seen in the rehearsal.

- **Memory is a reservation, not a cap.** A job that reserved 64 MiB and held about 200 MB was not stopped, on macOS and on Linux under an agent without root. The scheduler refuses to place more declared memory than a node has, and it does nothing more. A job that uses more than it declared takes it from the other jobs on the node.
- **A missing work folder ends the job early.** The command does not run somewhere else by accident.
- **Restarting an agent keeps its running tasks.** A job that was running kept running, and the tokens still worked afterwards.

This one came up while the rehearsal script was written.

- **An agent must not inherit `NOMAD_ADDR`.** Start the agent from its service file, or from a shell where that variable is not set. The part of the client that fills in templates reads the variable too. With an `https` address in it, a job that has a `template` block stays pending.

These are easy to miss. They were not tested for this guide.

- **A job that cannot be placed waits and says why.** `nomad job status` shows the reason, for example that memory is exhausted or that a constraint filtered out every node.
- **macOS asks once before jobs may read a network volume.** The first job that touches a mounted share makes macOS show a permission prompt on the screen. Until someone allows it, file access from jobs hangs. Allow it once on each machine under Privacy & Security, Files and Folders, for `nomad`.
- **Finished jobs can vanish at once when a disk is nearly full.** Past 80 percent in use, a client deletes finished allocations and their logs immediately, and `nomad alloc logs` then answers that the allocation was not found. This happened to the rehearsal on a runner whose disk was 82 percent full. `gc_disk_usage_threshold` in the client config raises the limit. The macOS example sets it, because the system volume of a Mac can report more than 80 percent in use.
- **A machine that sleeps loses its jobs.** Do not make a laptop a client.
- **Restarting the machine ends its tasks.** Batch jobs that were running have to be submitted again.

## 9. Remove it again

1. Stop the jobs. Then check on each machine that their processes have ended, because stopping an agent leaves its tasks running.
2. Save a snapshot if you may want the state back, and copy the logs you still need.
3. Stop and disable the agent on every machine.
4. Remove the service file, the config folder and the data folder once you are sure that you need nothing from them.
5. Delete the tokens and certificates you made for it.
