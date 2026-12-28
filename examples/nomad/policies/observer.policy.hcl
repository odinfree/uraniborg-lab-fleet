# Read-only token for looking at the cluster: jobs in every namespace, and nodes.
# It reads no logs and no variables. Give it to whoever only needs to watch.

namespace "*" {
  policy = "read"
}

node {
  policy = "read"
}

node_pool "*" {
  policy = "read"
}
