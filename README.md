# Uraniborg Lab fleet

A small local compute cluster that I steer from a laptop. This repository describes its parts and shows how to build one like it.

Uraniborg Lab is a personal experiment and it is not finished. Read this as a working notebook with examples, and expect it to change.

## What is in the lab

| Part | What it does |
|---|---|
| Memory node | One machine with 512 GB of unified memory. A large open-weight model fits in it in one piece. |
| Linux workers | Machines with many CPU cores. They take the jobs that can run side by side. |
| GPU node | Takes the work that suits a GPU. |
| NAS | Holds the files all machines share, such as model weights and finished results. |
| Scheduler | [Nomad](https://developer.hashicorp.com/nomad/docs) decides which machine gets which job. |
| Agent terminals | [Herdr](https://github.com/herdrdev/herdr-core) keeps coding agents running and lets them hand work to each other. |
| Laptop | Steers all of it. Because the laptop does the steering, the machines can live somewhere else, like a storage unit. |

The table lists roles. It is not an inventory. The diagram below shows the setup that this guide builds.

```mermaid
flowchart TB
    laptop["Laptop<br/>steers everything"]
    subgraph lab["Lab machines"]
        sched["Scheduler (Nomad)<br/>hands out the jobs"]
        agents["Agent terminals (Herdr)<br/>agents plan and hand off work"]
        mem["Memory node<br/>512 GB unified memory"]
        cpu["Linux workers<br/>many CPU cores"]
        gpu["GPU node"]
        nas[("NAS<br/>shared files")]
    end
    laptop -- "private overlay network" --> sched
    laptop -- "private overlay network" --> agents
    agents -- "submit jobs" --> sched
    sched --> mem
    sched --> cpu
    sched --> gpu
    mem --- nas
    cpu --- nas
    gpu --- nas
```

## Why I built it

Hosted models are rented, and the provider decides what a rented model will do. That can change. I still rent the best models, because the models anyone can download trail them in a lot of demanding work. I want to choose what I rent and what I run myself.

Local AI is one part of this lab. The larger part is local compute, meaning machines I control that build, run experiments and check results, including what a model tells me.

Owning the machines is not cheaper or easier than the cloud by default. They need power, upkeep and attention. [Open questions and limits](docs/open-questions.md) says where this setup still falls short.

## Read it in this order

1. [Architecture](docs/architecture.md): the roles, and how a job moves through them.
2. [Hardware](docs/hardware.md): what each role needs, and how to start with two machines.
3. [Network](docs/network.md): a private overlay network with the laptop as the control point.
4. [Scheduler](docs/scheduler.md): Nomad, access rules, and `nrun`, which submits one command as one job.
5. [Storage](docs/storage.md): what goes on the NAS, what stays local, and daily backups.
6. [Local models](docs/local-models.md): serving a large model on the memory node.
7. [Agents](docs/agents.md): lanes, the routing rule, and where Herdr fits.
8. [Operations](docs/operations.md): running it day to day.
9. [OPSEC](docs/opsec.md): what stays out of a public repository, and the leak checker.
10. [Open questions and limits](docs/open-questions.md): what is unsolved, and one large machine against several small ones.

The files you copy are in [examples](examples/README.md).

## Try the scheduler part on one machine

You need no cluster to see how the scheduler part behaves. With Nomad installed, this starts a throwaway scheduler on the loopback address, runs jobs through it the way the guide describes, checks what each kind of token may do, and deletes everything again. It needs about 3 GB of free memory.

```bash
scripts/rehearse.sh
```

## What is left out on purpose

- Names, addresses and locations of machines, and how many there are. The 512 GB figure is the only number about the lab's hardware in this repository.
- Private projects, data and results.
- Anything that would help someone attack the lab. Where a choice is security-relevant, the guide shows a common option, and that option is not necessarily the one running here. [OPSEC](docs/opsec.md) explains the rule.

## What was checked

Three scripts check the examples. None of them touches a real cluster.

| Script | What it does |
|---|---|
| `scripts/check-examples.sh` | Checks the format of the Nomad files, validates the agent configs, and tries what `nrun` accepts and refuses. It starts nothing. |
| `scripts/test-backup.sh` | Runs the backup script on made-up work folders, restores them and compares. |
| `scripts/rehearse.sh` | Starts one throwaway scheduler on one machine and runs the scheduler part of the guide against it. |

All three ran on macOS, and they run on a GitHub-hosted Ubuntu runner on every push. On that runner the rehearsal's agent runs without root. The network, systemd, NVIDIA and NAS mount files are templates that were not run. The launchd file was checked for syntax and not loaded. A Linux agent that runs as root, the way the service file sets it up, was not run. No model was loaded and nothing was measured. [examples/README.md](examples/README.md) lists the state of every file.

These checks say what one throwaway machine could show. They say nothing about what runs in the lab.

## License

MIT. See [LICENSE](LICENSE).
