terraform {
  required_providers {
    pangolin = {
      source  = "stackopshq/pangolin"
      version = "~> 1.7.1"
    }
    sops = {
      source  = "carlpett/sops"
      version = "~> 1.4"
    }
  }
}

ephemeral "sops_file" "pangolin" {
  source_file = "${path.module}/secrets.yaml"
}

provider "pangolin" {
  url     = "https://api.vanstraten.cloud"
  org_id  = ephemeral.sops_file.pangolin.data["org_id"]
  api_key = ephemeral.sops_file.pangolin.data["api_key"]
}
