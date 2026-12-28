# Operations

Running a cluster like this is mostly looking and occasionally fixing. This page lists the routines. The commands are from Nomad's own help. Most of them were not rehearsed on a full cluster for this guide, so try each one before you need it.

This page describes the setup that this guide builds. It is not an inventory of my own machines, and [OPSEC](opsec.md) explains why.

## Look

```bash
nomad node status
nomad job status
nomad job status <JOB_ID>
nomad alloc logs -f -job <JOB_ID>
```

Nodes should be `ready`. A job that is `pending` says why in its status.

## Take a node out for maintenance

Stop new jobs from landing on it.

```bash
nomad node eligibility -disable <NODE_ID>
```

Wait for its jobs to finish. That is the safe way.

A drain goes further. Nomad's [guide to moving workloads](https://developer.hashicorp.com/nomad/docs/manage/migrate-workloads) says that a drain leaves batch jobs alone until its deadline, which is one hour unless you set another. Its command reference adds that batch work still running at the deadline is stopped and not started somewhere else. With no deadline, the drain waits for the jobs to finish.

```bash
nomad node drain -enable -no-deadline -yes <NODE_ID>
```

Bring the node back.

```bash
nomad node drain -disable -yes <NODE_ID>
nomad node eligibility -enable <NODE_ID>
```

These need a token that may change nodes. A lane token may not, which was seen in the rehearsal. The drain itself was not tried for this guide.

## Update Nomad

Read the [upgrade guide](https://developer.hashicorp.com/nomad/docs/upgrade) for the release first. It says to update the servers before the clients. Update one machine at a time.

Restarting an agent keeps its running tasks, so an update does not have to wait for an empty cluster. That was seen in the rehearsal, on one machine and with the same release before and after. A client that stays away longer than the server's heartbeat grace is treated as lost, so keep the restart short.

## Back up the scheduler

The server keeps jobs, policies, tokens and variables in its data folder. Save a snapshot now and then, and keep it off the server.

```bash
nomad operator snapshot save <FILE>
```

The command needs the management token, or a token whose policy allows writing operator settings or saving snapshots. A lane token is refused, which was seen in the rehearsal.

The snapshot contains the access tokens and the keys that protect the variables. Store it like a secret.

## Rotate tokens, keys and certificates

Replace a lane token when its lane ends, and at once when a machine that held it is lost.

```bash
nomad acl token list
nomad acl token delete <ACCESSOR_ID>
```

To replace a machine's overlay key, make a new key pair on the machine and swap its public key on the hub.

To replace the model server's API key, store a new one the same way as the first ([Local models](local-models.md)) and restart the job.

Certificates from `nomad tls cert create` are valid for one year by default, and the authority for five. Put the renewal date in a calendar. Once a certificate has expired, the agents stop trusting each other.

## When the laptop is lost

1. Remove its peer from the overlay hub.
2. Delete every scheduler token it held.
3. Remove its SSH key from every machine.
4. Replace the model server's API key, if the laptop held it.
5. If the management token or the certificate authority key was on it, treat both as stolen. Make a new management token and delete the old one. Make a new authority, give every machine new certificates, and remove the old authority file from every machine.

6. Look over the lab machines for anything that was added while the laptop was out of your hands.

The list stays short when the laptop holds keys and no work.

## After a power failure

Find out what comes back without help, before it happens. First shut a machine down in an orderly way and start it again. Cutting the power on purpose is the harsher test. Try it only with a backup that you have restored once, and with nothing running that you would miss.

- Does each machine start when power returns? That is a firmware setting.
- Does an encrypted disk wait for a passphrase?
- On macOS, is the agent's user logged in again? The agent starts only after that.
- Does the overlay come up before the scheduler agent?
- Do the shares mount before a job needs them?
- Does the model server start again?

Batch jobs that were running are gone. Check what the scheduler did with them before you submit them again.

## Machines you cannot walk up to

Machines you cannot walk up to need a second way in.

- A way to cycle power from afar, such as a switched power strip or a management port on the board.
- A way to see the screen before the operating system is up, if a disk waits for a passphrase.
- A way to use the screen after the operating system is up, for the prompts that only a click answers.
- An alert when a node stops answering. A scheduled script that reads `nomad node status` and sends a message is enough.

Reach each of these only through a machine on the overlay. A management port on an open network is a larger hole than the one it fills.

## Heavy work outside the scheduler

Work started by hand takes cores that the scheduler has promised to a job. Look for it when timings turn noisy.

```bash
ps -eo pid,user,pcpu,pmem,comm --sort=-pcpu | head
```

That is the Linux form. On macOS, `top -o cpu` shows the same. Lower the priority of what you find with `renice`, then move it into the scheduler.

## Disks fill up

- Scratch folders on the workers grow without limit. Clear them on a schedule.
- The logs of finished jobs stay in each client's data folder until garbage collection removes them. `nomad system gc` asks for it now, for the whole cluster. It also removes the records of finished jobs earlier than usual, so save the logs you still need first. It needs the management token.
- The results share needs someone who deletes what is no longer worth keeping.
