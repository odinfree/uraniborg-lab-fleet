# macOS node, for example the memory node. Replace every value in angle brackets.
# Explained in docs/scheduler.md. What was run and what was not: examples/README.md.

name       = "<NODE_NAME>"
datacenter = "lab"
region     = "global"
data_dir   = "<NOMAD_DATA_DIR>"
bind_addr  = "<OVERLAY_ADDR>"

client {
  enabled   = true
  servers   = ["<SERVER_OVERLAY_ADDR>"]
  node_pool = "mac"

  # Convention in this guide: 1000 MHz is one core. Set this to the number of cores times 1000.
  cpu_total_compute = 10000

  # What the scheduler must leave alone, for the operating system and for you.
  reserved {
    cpu    = 2000
    memory = 16384
  }

  # The system volume of a Mac can report more than the default 80 percent in use.
  # Nomad then deletes finished allocations and their logs at once. Raise the limit.
  gc_disk_usage_threshold = 90

  # Refuse a raw_exec task that names root as its user. This does not cover a task
  # that names no user: such a task runs as the user of this agent.
  options = {
    "user.checked_drivers" = "exec,raw_exec"
    "user.denylist"        = "root"
  }

  meta {
    role      = "memory"
    work_root = "<WORK_ROOT>"
    results   = "<RESULTS_MOUNT>"
  }
}

plugin "raw_exec" {
  config {
    enabled = true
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
