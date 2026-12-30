default:
    @just --list

# Build and switch system configuration for current host
switch host=`hostname`:
    #!/usr/bin/env bash
    if [[ "$OSTYPE" == "darwin"* ]]; then
        sudo darwin-rebuild switch --flake .#{{host}}
    else
        sudo nixos-rebuild switch --flake .#{{host}}
    fi

# Install system on remote host via SSH
deploy host target=host:
    nixos-rebuild switch \
        --flake .#{{host}} \
        --target-host {{target}} \
        --build-host {{target}} \
        --no-reexec \
        --sudo

# Run OpenTofu against one stack, e.g. just tofu pangolin plan.
[arg("stack", pattern="^[a-z0-9][a-z0-9_-]*$")]
[positional-arguments]
tofu stack +args:
    @test -f "opentofu/$1/backend.tf"
    @args=$(jq -nr --args '$ARGS.positional[1:] | @sh' -- "$@") && \
    env -u AWS_SESSION_TOKEN \
        AWS_ACCESS_KEY_ID=opentofu \
        AWS_ENDPOINT_URL_S3="${AWS_ENDPOINT_URL_S3:-https://s3.vanstraten.cloud}" \
        TF_CLI_ARGS_init="${TF_CLI_ARGS_init:-} -backend-config=../backend.hcl -backend-config=key=$1/terraform.tfstate" \
        TF_CLI_ARGS_apply="{{if stack == 'pangolin' { '-parallelism=1' } else { '' }}} ${TF_CLI_ARGS_apply:-}" \
        TOFU='AWS_SECRET_ACCESS_KEY="$secret_key" TF_VAR_state_passphrase="$state_passphrase" exec tofu -chdir=opentofu/{{stack}} '"$args" \
        sops exec-env --same-process opentofu/secrets.yaml \
            'exec sops exec-env --same-process hosts/dxp4800plus/services/rustfs/opentofu.yaml "$TOFU"'
