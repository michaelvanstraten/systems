let
  nodes = builtins.fromJSON (builtins.readFile ./nodes.json);
in
builtins.mapAttrs (
  name: node:
  let
    file = ../../../../opentofu/pangolin + "/olm/${name}.json";
  in
  node
  // {
    # RustFS and its Newt blueprint have to work before the first OpenTofu apply.
    olmFile = if builtins.pathExists file then file else null;
  }
) nodes
