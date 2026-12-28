# Job template for nrun: one command as one batch job.
# nrun fills in __JOBNAME__ and passes the variables. See docs/scheduler.md.

variable "lane" {
  type        = string
  description = "Who submitted the job: a lane, an agent or a person. A label, not a check."
}

variable "cmd" {
  type        = string
  description = "Bash source. Runs on the node after the task user's profile is loaded."
}

variable "cwd" {
  type        = string
  default     = ""
  description = "Working directory on the target node. Empty means the allocation directory."
}

variable "pool" {
  type        = string
  default     = "linux"
  description = "Node pool: mac, linux or gpu."
}

variable "host" {
  type        = string
  default     = ""
  description = "Pin the job to one node by name. Empty means any node in the pool."
}

variable "cores" {
  type        = number
  default     = 2
  description = "Cores of budget to reserve. 1000 MHz counts as one core. Nothing is pinned."
}

variable "mem_mb" {
  type        = number
  default     = 4096
  description = "Memory to reserve, in MiB. A reservation, not a cap."
}

variable "gpu" {
  type        = bool
  default     = false
  description = "Ask for one NVIDIA GPU, so that the scheduler counts it as taken."
}

variable "priority" {
  type        = number
  default     = 50
  description = "1 to 100. A label and a hint. It does not promise an order among waiting jobs."
}

variable "user" {
  type        = string
  default     = ""
  description = "OS user for the task. Empty means the agent's own user, which is root where the agent runs as root."
}

locals {
  # Behave like a login shell for the task user. An agent started by a service manager
  # has no HOME, and a task that runs as another user would read the agent user's profile.
  # Keep a dollar sign followed by an opening brace out of these strings: the client
  # reads that as a Nomad variable when the task starts.
  login = "export HOME=$(eval echo ~$(id -un)); [ -f /etc/profile ] && . /etc/profile; for f in \"$HOME/.bash_profile\" \"$HOME/.bash_login\" \"$HOME/.profile\"; do if [ -f \"$f\" ]; then . \"$f\"; break; fi; done"

  # A folder that is missing on the node ends the job before the command runs.
  enter = var.cwd != "" ? "cd '${var.cwd}' || exit 1" : "true"

  shell = "${local.login}\n${local.enter}\n${var.cmd}"
}

job "__JOBNAME__" {
  type      = "batch"
  node_pool = var.pool
  priority  = var.priority

  meta {
    lane = var.lane
    cmd  = var.cmd
    cwd  = var.cwd
  }

  dynamic "constraint" {
    for_each = var.host != "" ? [var.host] : []
    content {
      attribute = "${node.unique.name}"
      value     = constraint.value
    }
  }

  group "run" {
    count = 1

    # A command that fails stays failed. It is not started again, here or on another node.
    reschedule {
      attempts  = 0
      unlimited = false
    }

    restart {
      attempts = 0
      mode     = "fail"
    }

    task "cmd" {
      driver       = "raw_exec"
      user         = var.user
      kill_timeout = "30s"

      config {
        command = "/bin/bash"
        args    = ["-c", local.shell]
      }

      env {
        LANE = var.lane
      }

      resources {
        cpu    = var.cores * 1000
        memory = var.mem_mb

        # With raw_exec this is a count for the scheduler. It does not keep other
        # jobs on the node away from the GPU.
        dynamic "device" {
          for_each = var.gpu ? [1] : []
          labels   = ["nvidia/gpu"]
          content {
            count = 1
          }
        }
      }

      logs {
        max_files     = 3
        max_file_size = 50
      }
    }
  }
}
