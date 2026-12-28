# Scheduler server for a small lab. One server is enough to start.
# Replace every value in angle brackets. Explained in docs/scheduler.md.

name       = "<SERVER_NAME>"
datacenter = "lab"
region     = "global"
data_dir   = "<NOMAD_DATA_DIR>"

# Listen on the overlay address only. Nomad listens on its default ports unless a
# "ports" block says otherwise. The Nomad documentation lists them.
bind_addr = "<OVERLAY_ADDR>"

server {
  enabled          = true
  bootstrap_expect = 1

  # Keep finished batch jobs visible for two days.
  job_gc_threshold = "48h"

  # Read once, when the cluster is first bootstrapped.
  # Later changes go through "nomad operator scheduler set-config".
  default_scheduler_config {
    scheduler_algorithm = "spread"

    # A running job is never stopped to make room for another one.
    preemption_config {
      batch_scheduler_enabled    = false
      sysbatch_scheduler_enabled = false
      service_scheduler_enabled  = false
      system_scheduler_enabled   = false
    }
  }
}

acl {
  enabled = true
}

tls {
  http = true
  rpc  = true

  ca_file   = "<TLS_DIR>/nomad-agent-ca.pem"
  cert_file = "<TLS_DIR>/global-server-nomad.pem"
  key_file  = "<TLS_DIR>/global-server-nomad-key.pem"

  verify_server_hostname = true
}
