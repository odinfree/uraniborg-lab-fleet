## Heavy jobs go through the scheduler

Do not start heavy work by hand on a machine. Heavy means more than a few GB of memory
or more than a few minutes of CPU: builds, test suites, long checks, batch experiments.
Submit it with `nrun` and let the scheduler place it:

    nrun --lane <your-lane> --name <task> --cores N --mem-mb M \
        [--pool mac|linux|gpu] [--host <node>] [--gpu] [--user <os-user>] \
        [--cwd /absolute/path/on/that/node] -- <command>

- `nrun` prints the job id. Then `nomad job status ID`, `nomad alloc logs -f -job ID`
  and `nstop ID`. The `nomad` commands need `. ~/.config/nrun/env` first when
  `NOMAD_ADDR` is not set.
- One argument after `--` is run as shell source, so quote a pipeline: `-- 'a | b'`.
  Several arguments are run as one command with exactly those arguments.
- Declare what the job needs. `--cores` and `--mem-mb` are reserved on the node. Nothing
  stops a job that uses more, so a job that uses more than it declared takes it from
  everyone else.
- `--cwd` is an absolute path on the target node. Nothing is copied. Pin the job with
  `--host` when the tree exists on one machine only.
- GPU work: `--gpu`. The scheduler counts a GPU as taken by the job that asked for it,
  and the next job that asks waits. Never use a GPU from a job that did not ask.
- A failed job is not run again. Read its log, fix the cause and submit it again.
- Never put a secret in a command, a job name or a lane name. Every token holder can read
  them.
