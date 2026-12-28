# One token per lane. A lane can submit, watch and stop jobs in the namespace "default".
# It cannot use the namespace "ops", where the service jobs and their variables are,
# and it cannot change nodes, policies, tokens or scheduler settings.
#
# This limits what a lane can ask of the scheduler. It does not limit what a lane's
# jobs do on the machines. See "What the tokens do not protect" in docs/scheduler.md.

namespace "default" {
  policy       = "read"
  capabilities = ["submit-job", "read-logs"]
}

node {
  policy = "read"
}

node_pool "*" {
  policy = "read"
}
