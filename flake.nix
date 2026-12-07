{
  description = "Nix Math toolkit";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/master";

  outputs = { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
      };

      # PARI data files.
      pariData = pkgs.symlinkJoin {
        name = "pari-data";
        paths = with pkgs; [
          pari-galdata
          pari-seadata-small
        ];
      };

      # Standalone gp only finds galdata/seadata through GP_DATA_DIR.
      pariWithData = pkgs.symlinkJoin {
        name = "pari-with-data-${pkgs.pari.version}";
        paths = [ pkgs.pari ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          for prog in $out/bin/gp $out/bin/gp-*; do
            wrapProgram "$prog" --set-default GP_DATA_DIR ${pariData}/share/pari
          done
        '';
      };

      # Lean 4 toolchain matched to mathlib.
      leanPkgs = pkgs.leanPackages;

      # Mathlib and all transitive Lean library dependencies.
      leanLibs = [ leanPkgs.mathlib ]
        ++ leanPkgs.mathlib.allLeanDeps;

      # Compiled Lean library search path.
      leanPath = pkgs.lib.concatMapStringsSep ":"
        (p: "${p}/.lake/build/lib/lean")
        leanLibs;

      # Lean library source search path.
      leanSrcPath = pkgs.lib.concatMapStringsSep ":"
        (p: "${p}")
        leanLibs;

      # Lean 4 and Lake with mathlib available to standalone Lean files.
      leanWithMathlib = pkgs.symlinkJoin {
        name = "lean-with-mathlib-${leanPkgs.lean4.version}";
        paths = [ leanPkgs.lean4 ];
        nativeBuildInputs = [ pkgs.makeWrapper ];

        postBuild = ''
          rm "$out/bin/lean"

          makeWrapper ${leanPkgs.lean4}/bin/lean "$out/bin/lean" \
            --prefix LEAN_PATH : "${leanPath}" \
            --prefix LEAN_SRC_PATH : "${leanSrcPath}"
        '';
      };

      # Rocq with mathematical libraries.
      # withPackages automatically configures ROCQPATH and OCAMLPATH.
      rocqWithMath = pkgs.rocqPackages.rocq-core.withPackages (
        ps: with ps; [
          stdlib
          mathcomp
          mathcomp-analysis
          coquelicot
          flocq
        ]
      );

      toolkit = pkgs.buildEnv {
        name = "nix-math-toolkit";
        paths = with pkgs; [
          # Number theory and elliptic curves
          pariWithData
          pariData
          gp2c
          ratpoints
          eclib
          sympow
          lcalc
          ecm
          primecount
          primesieve
          fplll
          msolve

          # Computer algebra systems
          # Skip the multi-hour doctest suite, which nixpkgs otherwise
          # requires to pass before sage can be used.
          (sage.override { requireSageTests = false; })
          gap
          singular
          maxima
          giac
          macaulay2

          # Numerical and statistical computing
          # Official upstream binaries; the source-built `julia` is not cached.
          julia-bin
          R

          # Data and database tools
          duckdb
          parquet-tools
          sqlite

          # Polyhedral geometry and optimisation
          polymake
          normaliz
          gfan
          palp
          lrs
          cddlib
          glpk
          highs
          soplex

          # Formal mathematics and theorem proving
          (lib.hiPrio leanWithMathlib)
          (lib.lowPrio elan)
          rocqWithMath
        ];

        # The mathematical systems share some executable and data names.
        ignoreCollisions = true;
      };
    in
    {
      packages.${system} = {
        default = toolkit;
      };
    };
}
