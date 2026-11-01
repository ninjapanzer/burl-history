{
  # muta-cr on its own: build the shard and run its specs without burl's
  # flake. Nothing here is wired into burl's checks.
  #
  #   nix flake check ./muta-cr
  #   nix develop ./muta-cr   # crystal + kcov, as the specs expect
  description = "muta-cr: mutation and reverse-coverage tooling for Crystal";

  # Pinned to the nixpkgs rev burl's own flake.lock uses (b7c2ada9), so the
  # two agree on Crystal 1.19.1 and kcov 43 without one following the other.
  # burl builds 1.21 from source; these specs are green on 1.19.1, and
  # shard.yml asks for >= 1.19.0.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/b7c2ada94fe99c15b0dbcf4d11fd7850b957a436";

  outputs = { self, nixpkgs }:
    let
      # kcov is Linux-only, and the integration specs need it.
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems
        (system: f nixpkgs.legacyPackages.${system});

      # The source shells out as `nix shell <pkgs> -c <cmd...>` (and probes
      # `nix --version`). There is no nix inside the build sandbox, so this
      # stand-in runs <cmd...> directly against the crystal and kcov already
      # on PATH. Any other nix call fails loudly rather than being skipped.
      nixShim = pkgs: pkgs.writeShellScriptBin "nix" ''
        if [ "$1" = "--version" ]; then
          echo "nix (muta-cr check shim)"
          exit 0
        fi
        if [ "$1" = "shell" ]; then
          shift
          while [ $# -gt 0 ] && [ "$1" != "-c" ]; do shift; done
          if [ "$1" = "-c" ]; then
            shift
            exec "$@"
          fi
        fi
        echo "muta-cr check shim: unsupported nix call: $*" >&2
        exit 99
      '';

      tools = pkgs: [ pkgs.crystal pkgs.kcov ];
    in
    {
      packages = forAllSystems (pkgs: {
        # muta-cr is a library shard with no executable target, so "builds"
        # means the whole module type-checks.
        default = pkgs.runCommand "muta-cr-typecheck" {
          nativeBuildInputs = [ pkgs.crystal ];
          src = ./.;
        } ''
          cp -r $src work && chmod -R u+w work && cd work
          export HOME=$TMPDIR CRYSTAL_CACHE_DIR=$TMPDIR/crystal-cache
          crystal build --no-codegen src/muta.cr
          crystal build --no-codegen src/muta/aspect.cr
          mkdir -p $out
          crystal --version > $out/crystal-version
        '';
      });

      checks = forAllSystems (pkgs: {
        build = self.packages.${pkgs.system}.default;

        # The whole suite, integration specs included. `nix log` on this
        # derivation has the full run. $out keeps only the summary line,
        # because the log's "Finished in N seconds" would make the output
        # differ on every rebuild.
        specs = pkgs.runCommand "muta-cr-specs" {
          nativeBuildInputs = tools pkgs ++ [ (nixShim pkgs) ];
          src = ./.;
        } ''
          cp -r $src work && chmod -R u+w work && cd work
          export HOME=$TMPDIR CRYSTAL_CACHE_DIR=$TMPDIR/crystal-cache
          crystal --version
          crystal spec --verbose --no-color 2>&1 | tee spec.log
          status=''${PIPESTATUS[0]}
          [ "$status" = 0 ] || exit "$status"
          # Every integration spec pends itself when it cannot reach `nix`,
          # and a pending run still exits 0. So a pending count here means
          # the shim stopped working and the integration half did not run.
          if ! grep -Eq '^[0-9]+ examples?, 0 failures?, 0 errors?, 0 pending$' spec.log; then
            echo "muta-cr specs: summary is not all-run, all-green:" >&2
            grep -E '^[0-9]+ examples?,' spec.log >&2 || echo "(no summary line)" >&2
            exit 1
          fi
          mkdir -p $out
          grep -E '^[0-9]+ examples?,' spec.log > $out/summary
        '';
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell { packages = tools pkgs; };
      });
    };
}
