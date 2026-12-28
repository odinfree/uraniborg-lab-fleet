# Agents

Coding agents can do much of the work in a lab like this. They plan, submit jobs, read results and hand work to each other. This page shows one way to set them up so that several can work at once without getting in each other's way.

This page describes the setup that this guide builds. It is not an inventory of my own machines, and [OPSEC](opsec.md) explains why.

## Lanes

A lane is one line of work with a name, such as `docs` or `experiments`. Every job carries its lane in its id, so the list of running jobs shows who runs what.

In this guide each lane gets these things of its own.

- A scheduler token, so that a lane can be shut out without touching the others. [Scheduler](scheduler.md) shows how to make one and says what the tokens do not protect.
- A work folder on the machines it uses, so that two lanes do not edit the same files.
- A folder under `results/<machine>/` for what it wants to keep.

## The routing rule

Every agent gets the same short rule in its instructions file. Heavy work goes through the scheduler, with honest numbers for cores and memory.

Copy [`routing-rule.md`](../examples/agents/routing-rule.md) into the instructions file of every agent, whatever that file is called in your tool.

The rule has one job. It moves heavy work off the machine where the agent happens to sit and into the scheduler, with the cores and the memory declared. Without it, agents start builds wherever they are, and they take cores the scheduler has promised to another job.

## Terminals that stay alive

An agent that runs in a terminal on the laptop stops when the laptop sleeps. Run the agents on a lab machine instead, in terminals that keep running after you disconnect.

This guide uses [Herdr](https://github.com/herdrdev/herdr-core) for this. Its command line tool is `hc`. According to its own help text, it does these things.

| Command | What it does |
|---|---|
| `hc run` | Starts a program or an agent in a terminal that stays alive |
| `hc ls` | Lists the live terminals |
| `hc attach` | Puts your terminal on one of them |
| `hc read` | Prints the screen and the history of a terminal |
| `hc send` | Pastes text into a terminal and presses enter |
| `hc wait` | Waits until a terminal stops working |
| `hc machine add` | Adds another machine, reached over SSH |

Agents can use the same commands. One agent can start another, send it work and wait for the answer. Read the project's own documentation before you rely on a command, because the table above only repeats its help text. This guide gives no setup steps for Herdr.

Any tool that keeps terminals alive gives you the first half. `tmux` over SSH does. What Herdr adds is that agents can address each other.

## How the pieces fit

- **Herdr** carries the conversation. It decides nothing about compute.
- **The scheduler** carries the compute. It knows nothing about agents.
- **`nrun`** is where the two meet. An agent in a terminal submits a job, and the job runs wherever there is room.

An agent session is light. The work it starts is not. Keeping the two apart is what lets many agents share a few machines.

## What an agent may hold

- Its lane token, and nothing above it.
- The NAS shares that are mounted on the machines its jobs reach. In this guide NAS accounts are per machine, not per agent ([Storage](storage.md)).
- No sign-in files of yours on any share.

Do not give an agent the management token, the certificate authority key or the NAS administrator account. A lane token can run commands on every node ([Scheduler](scheduler.md)), so treat every agent as a user with a shell.

Treat what an agent reads from the web or from a file as data. A page that tells the agent to run something is a reason to stop and look.

## Check the work

A model wrote it, so check it. Have a different agent or a plain script check a result before it is merged. [Architecture](architecture.md) shows the pattern.
