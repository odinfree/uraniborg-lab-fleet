# Examples

These are the files the guide refers to. Copy what you need and replace every value in angle brackets.

Never commit a filled-in copy. Several of these files hold keys or point at them once they are filled in. The `.gitignore` at the top of this repository ignores the usual names of such files. That is a second line of defense, and it does not replace looking at what you commit.

## Files

| File | For | State |
|---|---|---|
| [`nomad/server.hcl`](nomad/server.hcl) | Scheduler server | Validated. The rehearsal runs its scheduler from this file. |
| [`nomad/client-linux.hcl`](nomad/client-linux.hcl) | Linux worker | Validated. The rehearsal used it on a GitHub-hosted Ubuntu runner, under an agent without root. |
| [`nomad/client-macos.hcl`](nomad/client-macos.hcl) | macOS node | Validated. The rehearsal used it on macOS. |
| [`nomad/client-gpu.hcl`](nomad/client-gpu.hcl) | GPU node | Validated for syntax. The NVIDIA plugin was not loaded. |
| [`nomad/policies/lane.policy.hcl`](nomad/policies/lane.policy.hcl) | Token for a lane | Applied in the rehearsal. Allowed and refused requests were tried. |
| [`nomad/policies/observer.policy.hcl`](nomad/policies/observer.policy.hcl) | Read-only token | Applied in the rehearsal. Allowed and refused requests were tried. |
| [`nomad/jobs/run.nomad.hcl`](nomad/jobs/run.nomad.hcl) | Job template behind `nrun` | Run in the rehearsal on macOS and on the Ubuntu runner. The GPU request and the task user on a root agent were parsed, not run. |
| [`nomad/jobs/model-server.nomad.hcl`](nomad/jobs/model-server.nomad.hcl) | Model server as a service | Run in the rehearsal with a stand-in for the server program. No model was loaded. |
| [`nomad/jobs/backup-daily.nomad.hcl`](nomad/jobs/backup-daily.nomad.hcl) | Daily backup on every node | Registered and started once by hand in the rehearsal. The daily schedule was not waited for. |
| [`bin/nrun`](bin/nrun) | Submit one command as one job | Run in the rehearsal, under bash 3.2 on macOS and under the Ubuntu runner's bash. |
| [`bin/nstop`](bin/nstop) | Stop jobs | Run in the rehearsal. |
| [`storage/backup-worktrees.sh`](storage/backup-worktrees.sh) | Back up work folders | Run by `scripts/test-backup.sh` on macOS and on the Ubuntu runner, with a full restore afterwards. |
| [`storage/fstab.example`](storage/fstab.example) | Mount the shares on Linux | Template. Not run. |
| [`services/lab.nomad.agent.plist`](services/lab.nomad.agent.plist) | Keep the agent running on macOS | Checked with `plutil -lint`. Not loaded. |
| [`services/nomad.service`](services/nomad.service) | Keep the agent running on Linux | Template. Not run. |
| [`network/wg-hub.conf`](network/wg-hub.conf) | WireGuard hub | Template. Not run. |
| [`network/wg-node.conf`](network/wg-node.conf) | WireGuard on every other machine | Template. Not run. |
| [`agents/routing-rule.md`](agents/routing-rule.md) | Rule for agent instruction files | Text. |

"The rehearsal" is `scripts/rehearse.sh`. It starts one throwaway agent that is server and client on one machine, with TLS and access control on, listening on the loopback address, and deletes it afterwards. A cluster of several machines was not part of any check.

The state column says what one throwaway machine could show. It says nothing about what runs in the lab.

## Check them again after a change

```bash
scripts/check-examples.sh
scripts/test-backup.sh
scripts/rehearse.sh
```

All three need bash. The second and the third need git and tar. The first and the third need the Nomad command line tool, and the third also needs openssl. The first talks to no scheduler. The third starts its own and stops it again.

## Placeholders

| Placeholder | Meaning |
|---|---|
| `<OVERLAY_ADDR>` | This machine's address on the overlay network |
| `<SERVER_OVERLAY_ADDR>` | The scheduler server's address on the overlay network |
| `<MEMORY_NODE_OVERLAY_ADDR>` | The memory node's address on the overlay network |
| `<HUB_OVERLAY_ADDR>`, `<NODE_OVERLAY_ADDR>` | Overlay addresses of the hub and of a node |
| `<OVERLAY_CIDR>`, `<OVERLAY_PREFIX_LENGTH>` | The address range of the overlay network, and the length of its prefix |
| `<PEER_PUBLIC_KEY>`, `<PEER_WIRED_ADDR>`, `<PEER_LISTEN_PORT>`, `<PEER_OVERLAY_ADDR>` | The other machine of an optional direct WireGuard peer: its public key, its address on the wired network, its listen port and its overlay address |
| `<HUB_PUBLIC_HOST>`, `<WG_PORT>` | Where the hub can be reached from outside |
| `<HUB_PRIVATE_KEY>`, `<HUB_PUBLIC_KEY>`, `<NODE_PRIVATE_KEY>`, `<NODE_PUBLIC_KEY>` | WireGuard keys |
| `<SERVER_NAME>`, `<NODE_NAME>` | Names you give the machines |
| `<NODE_ID>`, `<JOB_ID>`, `<ACCESSOR_ID>` | Ids that Nomad prints |
| `<NOMAD_BIN>`, `<NOMAD_CONFIG_DIR>`, `<NOMAD_DATA_DIR>`, `<NOMAD_PLUGIN_DIR>` | Where Nomad, its config, its data and its plugins are |
| `<NOMAD_LOG_FILE>`, `<USER_FOLDER>` | In the launchd file, the agent's log file and the user's own folder |
| `<NOMAD_HTTP_PORT>` | The port of Nomad's HTTP API, from Nomad's documentation or from your `ports` block |
| `<TLS_DIR>` | The folder with the certificate files |
| `<LANE>`, `<LANE_TOKEN>` | A lane's name and its token |
| `<USER>` | Your account on the machine you connect to |
| `<WORK_USER>`, `<WORK_GROUP>` | The unprivileged account that owns the work folders |
| `<WORK_ROOT>` | The folder that holds this node's work folders |
| `<NAS_HOST>`, `<NAS_ACCOUNT>`, `<NAS_PASSWORD>` | The NAS and this machine's account on it |
| `<MOUNT_ROOT>`, `<RESULTS_MOUNT>` | Where the shares are mounted |
| `<BACKUP>` | The backup folder of one work folder |
| `<SERVER_BIN>`, `<MODEL_PATH>`, `<MEMORY_MIB>` | The model server program, the model file and the memory to reserve |
| `<PORT>`, `<LOCAL_PORT>` | The model server's port, and the port of your tunnel |
| `<FILE>` | A file name you choose |
