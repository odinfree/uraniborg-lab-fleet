# Hardware

This page says what each role needs. It names no models and no prices, because both go out of date. The sizes are rules of thumb. Measure your own jobs before you buy.

## What each role needs

**Memory node.** Unified memory, as much as you can afford. The model, its context cache and the operating system must fit together, so plan with room to spare. On most unified-memory machines the memory cannot be added to later, which makes the size the decision. The lab's memory node has 512 GB.

**CPU workers.** Many cores, and enough memory per core for your jobs. Linux, because most build and test tools are tested there first. Any machine with many cores is a good first worker.

**GPU node.** A GPU that fits the work you have. Buy it when a workload needs it.

**NAS.** Enough space for model weights, plus results and backups. One large model can take hundreds of gigabytes. Put the NAS on a wired network.

**Network.** Wired links between the lab machines. The link between the NAS and the machine that loads model weights carries the largest transfers, so give that one the fastest ports you have.

**Laptop.** Any laptop. Steering needs little compute.

**A place for the machines.** They need power, cooling and a wired network. They do not need to be where you are. Check what the place allows before you run equipment there unattended.

## Start with two machines

You do not need the whole lab to use the idea. Before you set up anything, `scripts/rehearse.sh` shows the scheduler part on one machine.

1. **Two machines.** Take the laptop and any second computer that can stay on. Put both on an overlay network ([Network](network.md)). Run the scheduler server and a client on the second machine ([Scheduler](scheduler.md)). Install `nrun` on the laptop. From then on you submit jobs on the laptop and they run on the other machine. Set `NRUN_POOL` in the settings file to the pool of that one client, because `nrun` asks for the pool `linux` unless told otherwise.
2. **Shared storage.** Add a NAS, or share one folder from the machine that stays on, and adopt the three shares ([Storage](storage.md)).
3. **A CPU worker.** Add a Linux machine with many cores as a second client. Jobs now spread over two nodes.
4. **A GPU node.** Add it when you have GPU work.
5. **A memory node.** Add it when you want to run large models yourself. It is the most expensive part, so it comes last.

Each step works without the next one.
