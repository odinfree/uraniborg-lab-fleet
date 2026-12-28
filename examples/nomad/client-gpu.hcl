# Linux node with an NVIDIA GPU. Replace every value in angle brackets.
# Explained in docs/scheduler.md. Template: checked for syntax only, because the rest
# needs a GPU and the device plugin.

name       = "<NODE_NAME>"
datacenter = "lab"
region     = "global"
data_dir   = "<NOMAD_DATA_DIR>"
bind_addr  = "<OVERLAY_ADDR>"

# Folder that holds the nomad-device-nvidia plugin binary.
plugin_dir = "<NOMAD_PLUGIN_DIR>"

client {
  enabled   = true
  servers   = ["<SERVER_OVERLAY_ADDR>"]
  node_pool = "gpu"

  # Convention in this guide: 1000 MHz is one core. Set this to the number of cores times 1000.
  cpu_total_compute = 10000

  # What the scheduler must leave alone, for the operating system and for you.
  reserved {
    cpu    = 1000
    memory = 4096
  }

  # Refuse a raw_exec task that names root as its user. This does not cover a task
  # that names no user: such a task runs as the user of this agent.
  options = {
    "user.checked_drivers" = "exec,raw_exec"
    "user.denylist"        = "root"
  }

  meta {
    role      = "gpu"
    work_root = "<WORK_ROOT>"
    results   = "<RESULTS_MOUNT>"
  }
}

plugin "raw_exec" {
  config {
    enabled = true
  }
}

# Lets the scheduler see the GPUs and count them. With raw_exec that is bookkeeping:
# a job that asked for a GPU gets one counted as taken, and nothing keeps a job that
# did not ask away from it.
plugin "nomad-device-nvidia" {
  config {
    enabled            = true
    fingerprint_period = "1m"
  }
}

acl {
  enabled = true
}

tls {
  http = true
  rpc  = true

  ca_file   = "<TLS_DIR>/nomad-agent-ca.pem"
  cert_file = "<TLS_DIR>/global-client-nomad.pem"
  key_file  = "<TLS_DIR>/global-client-nomad-key.pem"

  verify_server_hostname = true
}
