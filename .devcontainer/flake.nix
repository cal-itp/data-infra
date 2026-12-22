{
  description = "Cal-ITP Data Infrastructure Dev Environment";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          system = system;
          config.allowUnfree = true;
        };
        wrappedUv = pkgs.writeShellScriptBin "uv" ''
          export LD_LIBRARY_PATH="${pkgs.stdenv.cc.cc.lib}/lib:$LD_LIBRARY_PATH"
          unset PYTHONPATH
          exec ${pkgs.uv}/bin/uv "$@"
        '';
        # utility to allow easy login to google cloud
        glogin = pkgs.writeShellScriptBin "glogin" ''
            gcloud auth application-default login --login-config=/workspaces/data-infra/iac/login.json
        '';
        warehousePath = "/workspaces/data-infra/warehouse";
        # utility to set up a dbt profile
        setup-dbt = pkgs.writeShellScriptBin "setup-dbt" ''
          uv run --directory ${warehousePath} dbt init
          uv run --directory ${warehousePath} dbt deps
          uv run --directory ${warehousePath} dbt debug
          echo "Set up dev profile. If you received a connection error, run glogin, then try again."
          echo "You will need to manually copy dev targets from ${warehousePath}/profile.yml."
        '';
      in
      {
        devShells.default = pkgs.mkShell {
          buildInputs = with pkgs; [
            # Shell integration caching tool
            nix-direnv

            # Core Python & Packaging
            (python311.withPackages (ps: with ps; [
              flake8
            ]))
            wrappedUv
            # uv

            # Standalone Tools
            black
            pre-commit
            nixfmt
            setup-dbt
            glogin

            # System / Ops Utilities
            google-cloud-sdk
            terraform
            gdal
            gh
            git
            gnumake
            rsync
            curl
            openssh
          ];

          DBT_PROFILES_DIR = "/workspaces/data-infra/.dbt";

          shellHook = ''
            uv run --quiet pre-commit install > /dev/null
          '';
        };
      }
    );
}
