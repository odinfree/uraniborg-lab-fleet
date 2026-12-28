# A local model server as a long-running service job on the memory node.
# The scheduler then counts that memory as taken. See docs/local-models.md.
#
# The flags are those of llama.cpp's llama-server. Another server takes other flags:
# change the "start" line.
#
# The job belongs to the namespace "ops", which lane tokens cannot use, and reads its
# API key from a Nomad variable in that namespace. Store the key once, the way
# docs/local-models.md shows. This command reads the key from standard input:
#   nomad var put -namespace ops -out none nomad/jobs/model-server api_key=-

variable "server_bin" {
  type        = string
  description = "Absolute path of the model server binary on the memory node."
}

variable "model_path" {
  type        = string
  description = "Absolute path of the model file on the memory node."
}

variable "port" {
  type        = number
  description = "Local port. The server listens on the loopback address only."
}

variable "cores" {
  type        = number
  default     = 4
  description = "Cores of budget to reserve. 1000 MHz counts as one core."
}

variable "mem_mb" {
  type        = number
  description = "Memory to reserve for the model and its context cache, in MiB."
}

variable "pool" {
  type        = string
  default     = "mac"
  description = "Node pool of the memory node."
}

variable "role" {
  type        = string
  default     = "memory"
  description = "Value of meta.role on the memory node."
}

locals {
  # The paths reach the shell as environment variables, so nothing is pasted into shell
  # source. The shell variables have no braces here: the Nomad client reads a dollar
  # sign followed by an opening brace as its own syntax.
  start = "[ -r \"$MODEL_PATH\" ] || { echo \"model file is not readable yet: $MODEL_PATH\" >&2; exit 1; }; exec \"$SERVER_BIN\" --model \"$MODEL_PATH\" --host 127.0.0.1 --port \"$PORT\" --api-key-file \"$NOMAD_SECRETS_DIR/api_keys\""
}

job "model-server" {
  namespace = "ops"
  type      = "service"
  node_pool = var.pool

  constraint {
    attribute = "${meta.role}"
    value     = var.role
  }

  group "serve" {
    count = 1

    # Keep trying. After a power failure the weights may not be readable yet.
    restart {
      attempts = 3
      interval = "30m"
      delay    = "1m"
      mode     = "delay"
    }

    task "server" {
      driver       = "raw_exec"
      kill_timeout = "30s"

      # The API key comes from a Nomad variable and is written to a file. The task
      # stays pending until the variable exists.
      template {
        destination          = "${NOMAD_SECRETS_DIR}/api_keys"
        perms                = "600"
        error_on_missing_key = true
        data                 = <<-EOT
          {{ with nomadVar "nomad/jobs/model-server" }}{{ .api_key }}{{ end }}
        EOT
      }

      env {
        SERVER_BIN = var.server_bin
        MODEL_PATH = var.model_path
        PORT       = format("%d", var.port)
      }

      config {
        command = "/bin/bash"
        args    = ["-c", local.start]
      }

      resources {
        cpu    = var.cores * 1000
        memory = var.mem_mb
      }
    }
  }
}
