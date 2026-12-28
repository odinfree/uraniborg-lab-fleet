# Architecture

The lab is a set of machines with different strengths. Each machine has a role, and one scheduler hands out the work. This page describes the roles and follows one job from the laptop to a result.

This page describes the setup that this guide builds. It is not an inventory of my own machines, and [OPSEC](opsec.md) explains why.

## Roles

| Role | Runs on | What it does |
|---|---|---|
| Control point | The laptop | Submits jobs, attaches to agent terminals, holds the keys. |
| Scheduler server | A lab machine that is always on | Knows every node, takes job requests, decides where each job runs. |
| Memory node | macOS, 512 GB of unified memory | Is there to serve one large local model. Takes other jobs only with the memory that is left. |
| CPU workers | Linux | Builds, test suites, long checks, batch experiments. |
| GPU node | A Linux node with a GPU | GPU work. |
| NAS | A storage box on the lab's wired network | Model weights, finished results, small shared notes. |
| Agent host | A lab machine | Keeps coding agents alive in terminals, so they keep working when the laptop sleeps. |

The table lists roles. It is not an inventory, and one machine can hold several roles.

Keep the scheduler server apart from the machines that run jobs when you can. A job can read whatever its user can read on that machine, and on the server that includes the scheduler's own data.

## Rules the design follows

**Roles before machines.** The cluster is useful because the machines differ. A big pool of memory, many CPU cores and a GPU each fit different work, and the scheduler sends each job to the kind of machine it needs.

**One door for heavy work.** Anything that needs more than a few GB of memory or more than a few minutes of CPU goes through the scheduler. Every job says how many cores and how much memory it needs. That is how the scheduler keeps machines from being overbooked.

**Nothing is copied.** A job runs in a folder that already exists on the target machine. Code and build folders live on local disks. The NAS holds what several machines share.

**A running job is never stopped to make room.** Preemption is off. A job that does not fit waits until one that runs has finished.

**A failed job stays failed.** The job template asks for no second try. You read the log and decide.

**The lab does not need the control point to stay on.** The laptop can sleep or disconnect. Jobs and agents on the lab machines keep running.

## One job, start to finish

1. On the laptop, or in an agent terminal in the lab, someone runs this.

   ```bash
   nrun --lane docs --name build --cores 4 --mem-mb 8192 --user <WORK_USER> --cwd /srv/work/docs -- make all
   ```

2. `nrun` wraps the command into a Nomad batch job and sends it to the scheduler server over the overlay network.
3. The scheduler looks for a node of the pool that has 4 cores and 8192 MiB of its budget free, and prefers the emptiest one. If no node has that much free, the job waits.
4. The node runs the command in `/srv/work/docs`, in a shell that has read the task user's profile files.
5. The command itself writes what is worth keeping to the results share on the NAS. `nrun` copies nothing.
6. `nomad job status` shows the state to any token. `nomad alloc logs` shows the output to a lane token or the management token.

## Example: plan, fan out, check, merge

The lab is built for this pattern. It is an example, and it makes no claim that the whole loop runs unattended.

1. An agent writes a plan that splits into pieces that do not depend on each other.
2. Each piece goes out as its own job with `nrun`, so several workers run at once.
3. The results land on the results share.
4. A different agent, or a plain script, checks each result.
5. Checked results are merged.

A model writes the plan. The cluster does the work.

## Two kinds of parallel work

Running many separate jobs at once is what this design is for. Splitting one large model across several machines is a different problem, and this guide does not cover it. [Open questions and limits](open-questions.md) says more.
