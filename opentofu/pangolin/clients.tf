locals {
  tdarr_nodes = jsondecode(file("${path.module}/../../hosts/dxp4800plus/services/tdarr/nodes.json"))
  operator    = trimspace(file("${path.module}/../../secrets/ssh_michael_macbook_pro.pub"))
  endpoint    = "https://pangolin.vanstraten.cloud"
}

resource "pangolin_client" "tdarr" {
  for_each = local.tdarr_nodes
  name     = each.key

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z0-9][a-z0-9-]*$", each.key))
      error_message = "Expected a hostname for the Olm credential file."
    }
    postcondition {
      condition     = alltrue([for s in [self.nice_id, self.olm_id, self.secret] : s != null && s != ""])
      error_message = "Pangolin must provide a machine ID and complete Olm credentials."
    }
  }
}

resource "terraform_data" "olm" {
  for_each = pangolin_client.tdarr
  triggers_replace = [
    each.value.nice_id,
    each.value.olm_id,
    local.tdarr_nodes[each.key].age,
    local.operator,
    local.endpoint,
  ]

  provisioner "local-exec" {
    command = <<-SH
      set -eu
      mkdir -p olm
      printf '%s' "$CONTENT" | sops encrypt --age "$RECIPIENTS" --filename-override "$FILE" --output "$FILE"
    SH
    environment = {
      FILE       = "olm/${each.key}.json"
      RECIPIENTS = "${local.operator},${local.tdarr_nodes[each.key].age}"
      CONTENT = jsonencode({
        niceId_unencrypted = each.value.nice_id
        env                = <<-ENV
          OLM_ID=${each.value.olm_id}
          OLM_SECRET=${each.value.secret}
          PANGOLIN_ENDPOINT=${local.endpoint}
        ENV
      })
    }
  }
}
