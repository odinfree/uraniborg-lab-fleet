# Daily backup of every node's work folders to the results share.
# A periodic sysbatch job starts once a day on every node. See docs/storage.md.
#
#   nomad job run -var "user=<WORK_USER>" backup-daily.nomad.hcl
#
# The job has one group per kind of node, because the task user differs. Where the
# agent runs as root, the task names the unprivileged user that owns the work folders.
# Where the agent runs as that user already, the task names no user.
#
# Each node says in its client config where its work folders and its mount of the
# results share are (meta "work_root" and "results"). The backup goes to the folder
# named after the node, results/<node name>/backups. The script is expected at the
# same place under the task user's own folder on every node (variable "script").
#
# The job belongs to the namespace "ops", which lane tokens cannot use.

variable "user" {
  type        = string
  description = "Unprivileged OS user that owns the work folders, on nodes whose agent runs as root."

  validation {
    condition     = var.user != "" && var.user != "root"
    error_message = "Name an unprivileged user. The backup must not run as root."
  }
}

variable "root_pools" {
  type        = string
  default     = "linux,gpu"
  description = "Pools whose agents run as root, separated by commas."
}

variable "user_pools" {
  type        = string
  default     = "mac"
  description = "Pools whose agents run as the work user, separated by commas."
}

variable "script" {
  type        = string
  default     = "$HOME/.local/bin/backup-worktrees.sh"
  description = "Where backup-worktrees.sh is on the nodes. The shell on the node expands $HOME."
}

locals {
  run = "export HOME=$(eval echo ~$(id -un)); exec \"${var.script}\" \"$WORK_ROOT\" \"$RESULTS/$NODE/backups\""
}

job "backup-daily" {
  namespace = "ops"
  type      = "sysbatch"
  node_pool = "all"
  priority  = 40

  periodic {
    crons            = ["@daily"]
    time_zone        = "UTC"
    prohibit_overlap = true
  }

  # Nodes whose agent runs as root: run the backup as the work user.
  group "as-work-user" {
    constraint {
      attribute = "${node.pool}"
      operator  = "set_contains_any"
      value     = var.root_pools
    }

    task "run" {
      driver = "raw_exec"
      user   = var.user

      config {
        command = "/bin/bash"
        args    = ["-c", local.run]
      }

      # REQUIRE_FILE makes the script refuse to write when the share is not mounted.
      # Create the file ".share" once at the top of the results share.
      env {
        WORK_ROOT    = "${meta.work_root}"
        RESULTS      = "${meta.results}"
        NODE         = "${node.unique.name}"
        REQUIRE_FILE = "${meta.results}/.share"
      }

      resources {
        cpu    = 1000
        memory = 1024
      }
    }
  }

  # Nodes whose agent runs as the work user already: name no user.
  group "as-agent" {
    constraint {
      attribute = "${node.pool}"
      operator  = "set_contains_any"
      value     = var.user_pools
    }

    task "run" {
      driver = "raw_exec"

      config {
        command = "/bin/bash"
        args    = ["-c", local.run]
      }

      env {
        WORK_ROOT    = "${meta.work_root}"
        RESULTS      = "${meta.results}"
        NODE         = "${node.unique.name}"
        REQUIRE_FILE = "${meta.results}/.share"
      }

      resources {
        cpu    = 1000
        memory = 1024
      }
    }
  }
}
