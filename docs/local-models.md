# Local models

The memory node exists for one purpose. A large open-weight model fits in its memory in one piece. This page shows how to serve such a model so that the rest of the lab can use it.

This page describes the setup that this guide builds. It is not an inventory of my own machines, and [OPSEC](opsec.md) explains why. No model was loaded for this guide, and no speed or quality was measured.

## Size it first

Three things must fit in the memory together.

- The model file itself. A file of 400 GB needs about 400 GB of memory.
- The context cache, which grows with the context length and with the number of requests the server handles at once.
- The operating system and everything else that runs on the machine.

Plan with room to spare. A model that almost fits makes the machine swap, and a swapping machine is too slow to use.

## Pick a server

Use a server that speaks the OpenAI-compatible HTTP API, so that most tools can talk to it.

The example uses the flags of `llama-server` from [llama.cpp](https://github.com/ggml-org/llama.cpp/tree/master/tools/server). Any server that speaks that API fits the same job file. Adapt the start line to the server you use.

## Run it as a job

Run the server through the scheduler. The scheduler then counts the memory as taken and places no other job on top of it.

Use [`model-server.nomad.hcl`](../examples/nomad/jobs/model-server.nomad.hcl). It is a service job in the namespace `ops`, pinned to the node whose `role` is `memory`.

1. Make a long random key in your password manager. Then store it for the server, with the management token loaded. Paste the key at the prompt. It never appears on a command line or in the shell history.

   ```bash
   read -rs MODEL_API_KEY && printf '%s' "$MODEL_API_KEY" | nomad var put -namespace ops -out none nomad/jobs/model-server api_key=-; unset MODEL_API_KEY
   ```

2. Start the job with the management token.

   ```bash
   nomad job run \
     -var "server_bin=<SERVER_BIN>" \
     -var "model_path=<MODEL_PATH>" \
     -var "port=<PORT>" \
     -var "mem_mb=<MEMORY_MIB>" \
     examples/nomad/jobs/model-server.nomad.hcl
   ```

Set `mem_mb` to the size of the model plus its cache. That is the reservation which keeps other jobs off the memory.

How the key is kept.

- The variable lives in the namespace that lane tokens cannot use. A lane cannot read it, and a lane job that takes the same name does not get it. Both were seen in the rehearsal.
- The scheduler writes the key into a file that only the task user can read, and the server reads the file.
- Other jobs that run as the same user on that node can still read the file. [Scheduler](scheduler.md) explains why.

The rehearsal ran this job with a stand-in for the server program. It did not run a model server.

## Reach it from the laptop

The example binds the server to the loopback address. It then answers only on the memory node itself. There are two ways to reach it from another machine.

- **An SSH tunnel.** Nothing new listens on the network.

  ```bash
  ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:<LOCAL_PORT>:127.0.0.1:<PORT> <USER>@<MEMORY_NODE_OVERLAY_ADDR>
  ```

  Then point your tools at `http://127.0.0.1:<LOCAL_PORT>/v1`.
- **A reverse proxy** on the memory node that listens on the overlay address, speaks TLS and passes requests on. Use it when several machines need the model at once.

Either way, the client sends the key as a bearer token. Take the key from your password manager. To put it into a shell variable without showing it, paste it after this command.

```bash
read -rs MODEL_API_KEY && export MODEL_API_KEY
```

## Weights

Keep the weights on the `models` share, so that every machine that needs them reads the same files. The server loads them once at start.

If loading from the share is too slow, copy the file to the local disk of the memory node and point `model_path` at the copy.

Download weights on purpose and from the publisher. Check the license of every model before you use it for work.

## After a restart

The job template retries until the model file is readable. That covers a share that mounts late. On macOS the agent starts only after its user has logged in. [Operations](operations.md) covers that.

## What this page does not claim

- Nothing here was measured. Tokens per second, load time and answer quality depend on the model, the server and the settings.
- A large model in memory is slower than a small one. The bet behind the memory node is that a more capable model is worth the wait on hard tasks. That is a bet.
- One model across several machines is a different setup. [Open questions and limits](open-questions.md) says more.
