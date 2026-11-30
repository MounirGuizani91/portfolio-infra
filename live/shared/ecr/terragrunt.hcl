include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/modules/ecr"
}

inputs = {
  keep_images = 20 # marge : la prod peut avoir plusieurs builds de retard sur dev
}
