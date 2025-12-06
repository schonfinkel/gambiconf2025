{
  description = "PostgreSQL development environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    devenv = {
      url = "github:cachix/devenv";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
    };

    treefmt-nix.url = "github:numtide/treefmt-nix";
  };

  outputs =
    {
      self,
      nixpkgs,
      devenv,
      flake-parts,
      treefmt-nix,
      ...
    }@inputs:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];

      perSystem =
        { pkgs, system, ... }:
        let
          postgres = pkgs.postgresql_18;

          # Create a pg_config wrapper script that points to writable paths
          # https://github.com/NixOS/nixpkgs/issues/408785#issuecomment-2891655958
          pg_config = pkgs.writeShellScriptBin "pg_config" ''
            set -euo
            
            case "$1" in
              --version)
                echo "PostgreSQL ${postgres.version}"
                ;;
              --bindir)
                echo "${postgres}/bin"
                ;;
              --includedir)
                echo "$PG_BUILD_DIR/include"
                ;;
              --includedir-server)
                echo "$PG_BUILD_DIR/include/server"
                ;;
              --libdir)
                echo "$PG_BUILD_DIR/lib"
                ;;
              --pkglibdir)
                echo "$PG_BUILD_DIR/lib"
                ;;
              --pgxs)
                echo "$PG_BUILD_DIR/lib/pgxs/src/makefiles/pgxs.mk"
                ;;
              --configure)
                echo "Options used to configure PostgreSQL (approximated for Nix)"
                ;;
              --cc)
                echo ${pkgs.stdenv.cc}/bin/cc
                ;;
              --cppflags)
                echo "-I$PG_BUILD_DIR/include"
                ;;
              --cflags)
                echo "-I$PG_BUILD_DIR/include"
                ;;
              --cflags_sl)
                echo "-fPIC"
                ;;
              --ldflags)
                echo "-L$PG_BUILD_DIR/lib"
                ;;
              --ldflags_sl)
                echo ""
                ;;
              --libs)
                echo "-lpq"
                ;;
              --help|-\?)
                echo "pg_config for PostgreSQL ${postgres.version}"
                echo ""
                echo "Usage: pg_config [OPTION]..."
                echo ""
                echo "Options:"
                echo "  --bindir              show location of user executables"
                echo "  --includedir          show location of C header files"
                echo "  --includedir-server   show location of server header files"
                echo "  --libdir              show location of object code libraries"
                echo "  --pkglibdir           show location of dynamically loadable modules"
                echo "  --pgxs                show location of extension makefile"
                echo "  --configure           show options given to 'configure' script"
                echo "  --version             show the PostgreSQL version"
                exit 0
                ;;
              *)
                echo "pg_config: invalid argument: $1" >&2
                echo "Try 'pg_config --help' for more information." >&2
                exit 1
                ;;
            esac
          '';

          treefmtEval = treefmt-nix.lib.evalModule pkgs ./treefmt.nix;
        in
        {
          # This sets `pkgs` to a nixpkgs with allowUnfree option set.
          _module.args.pkgs = import nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };

          # nix build
          packages = {
            hello = pkgs.hello;
            default = pkgs.hello;
          };

          devShells = {
            default = devenv.lib.mkShell {
              inherit inputs pkgs;
              modules = [
                (
                  { pkgs, lib, ... }:
                  {
                    packages = with pkgs; [
                      # PostgreSQL deps
                      bison
                      flex
                      icu
                      krb5
                      libxml2
                      libxslt
                      openssl
                      readline
                      zlib

                      # Optional but useful
                      perl
                      python3

                      # PG itself
                      pg_config
                      postgres
                    ];

                    languages.c = {
                      enable = true;
                    };

                    enterShell = ''
                      echo "PostgreSQL development environment"
                      echo "PostgreSQL version: ${postgres.version}"

                      # Set up writable PostgreSQL build directory
                      export PG_BUILD_DIR="$PWD/.pg_build"

                      if [ ! -d "$PG_BUILD_DIR" ]; then
                        echo "Setting up writable PostgreSQL build directory..."
                        mkdir -p "$PG_BUILD_DIR"/{include,lib}

                        # Copy headers
                        echo "Copying PostgreSQL headers..."
                        if [ -d "${postgres.dev}/include" ]; then
                          cp -r "${postgres.dev}/include"/* "$PG_BUILD_DIR/include/" 2>/dev/null || true
                        fi
                        
                        # Copy libraries
                        echo "Copying PostgreSQL libraries..."
                        if [ -d "${postgres.lib}/lib" ]; then
                          cp -rL "${postgres.lib}/lib"/* "$PG_BUILD_DIR/lib/" 2>/dev/null || true
                        fi
                        
                        # Make sure directories are writable
                        chmod -R u+w "$PG_BUILD_DIR"
                        
                        echo "PostgreSQL build directory ready at: $PG_BUILD_DIR"
                      fi

                      echo ""
                      echo "pg_config location: $(which pg_config)"
                      echo ""
                      echo "Test with:"
                      echo "  pg_config --pgxs"
                      echo "  pg_config --includedir-server"
                      echo ""
                    '';
                  }
                )
              ];
            };
          };

          # nix fmt
          formatter = treefmtEval.config.build.wrapper;

          # nix flake check --all-systems
          checks = {
            formatting = treefmtEval.config.build.check self;
          };
        };

    };
}
