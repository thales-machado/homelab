resource "vault_policy" "admin" {
  name   = "admin"
  policy = file("${path.module}/policies/admin.hcl")
}

resource "vault_policy" "raft_snapshot" {
  name   = "raft-snapshot"
  policy = file("${path.module}/policies/raft-snapshot.hcl")
}
