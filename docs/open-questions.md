# Open questions and limits

The lab is an experiment. This page lists what is unsolved, what is weak and what it costs.

## One large machine or several small ones

I chose one machine with 512 GB of unified memory. The alternative I keep looking at is several smaller nodes on a fast network, for example a group of [NVIDIA DGX Spark](https://www.nvidia.com/en-us/products/workstations/dgx-spark/) units.

Two different things hide in that comparison.

- **One large model spread over several machines.** The model is split, and the machines pass data to each other for every token. The network between them becomes part of the model's speed.
- **Many separate jobs or agents side by side.** Nothing is shared while they run. Several small machines do this well.

512 GB spread over several machines is not the same as 512 GB in one machine. A model that fits in one pool of memory needs no splitting at all.

I have not tested a group of Sparks. I do not know which design is better for my work, and the answer may differ by workload. This stays open.

## What it costs

Owning the machines buys options and is paid for in money and effort.

- **Upkeep.** Updates, failed disks and services that stop after a restart.
- **Power.** The machines draw power whether or not they have work.
- **Space.** The machines have to stand somewhere with power and cooling, and that place costs something too.
- **Network trouble.** A link that drops takes the laptop's view of the lab with it.
- **Idle time.** Hardware that waits for work costs the same as hardware that runs.
- **Orchestration.** The scheduler, the storage rules and the agents need care of their own.

For many kinds of use today, renting is cheaper and easier. This lab does not show otherwise.

## Limits of the setup in this guide

- **One scheduler server.** When it is down, nothing new can be submitted. Nomad is built so that tasks already running continue, which was not tested here.
- **The overlay has a single point too.** With a hub it is the hub. With a mesh VPN it is the account or the coordination server.
- **Memory is reserved, not capped.** One job that uses more than it declared can take down the other jobs on its node.
- **Tasks are not isolated.** A job is a process of a user on the node. It can read what that user can read. That is acceptable for one owner and wrong for strangers.
- **A lane token is a shell on every node.** Access rules limit what a lane can change in the scheduler. They do not limit what its jobs do on the machines.
- **Priority does not order the queue.** With preemption off, the scheduler does not act on a job's priority.
- **The NAS is one box.** Without a second copy, its failure takes the results with it.
- **The laptop holds the keys.** Losing it is the incident to plan for.
- **Failed jobs wait for a person.** Nothing retries them.

## Not measured yet

- How fast the large model runs on the memory node, and how good it is on my own tasks.
- How long it takes to load the model from the NAS and from a local disk.
- How the plan, fan out, check and merge loop holds up over days without supervision.

## Questions I would like answered

- How far does one large pool of memory carry, compared with several smaller nodes?
- What is the smallest setup that still gives the benefit of a scheduler?
- How should lanes be separated when the agents come from different providers?
- When do three scheduler servers pay for themselves in a lab this small? Two are worse than one, because both must be up.
