include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/modules/data"
}

# dev + prod tiennent ensemble dans le quota gratuit (25 RCU / 25 WCU) :
# 5 + 5 (table + index) par environnement = 20 au total.
inputs = {
  table_rcu = 5
  table_wcu = 5
  gsi_rcu   = 5
  gsi_wcu   = 5
}
