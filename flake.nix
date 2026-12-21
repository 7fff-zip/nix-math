{
  description = "Nix Math toolkit";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      inherit (pkgs) lib;

      pariData = pkgs.symlinkJoin {
        name = "pari-data";
        paths = with pkgs; [
          pari-galdata
          pari-seadata-small
        ];
      };

      pariWithData = pkgs.symlinkJoin {
        name = "pari-with-data-${pkgs.pari.version}";
        paths = [ pkgs.pari ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          for prog in "$out/bin/gp" "$out"/bin/gp-*; do
            test -x "$prog" || continue
            wrapProgram "$prog" --set-default GP_DATA_DIR "${pariData}/share/pari"
          done
        '';
      };

      # Use Mathlib's own package scope to keep the compiler and .oleans aligned.
      leanPkgs = pkgs.leanPackages;
      leanLibs = lib.unique ([ leanPkgs.mathlib ] ++ leanPkgs.mathlib.allLeanDeps);
      leanPath = lib.makeSearchPath ".lake/build/lib/lean" leanLibs;
      leanSrcPath = lib.concatMapStringsSep ":" toString leanLibs;

      # Supply fallback paths for loose files. Lake projects still declare
      # their dependencies in their own lakefile.
      leanWithMathlib = pkgs.symlinkJoin {
        name = "lean-with-mathlib-${leanPkgs.lean4.version}";
        paths = [ leanPkgs.lean4 ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          for prog in lean lake; do
            rm "$out/bin/$prog"
            makeWrapper "${leanPkgs.lean4}/bin/$prog" "$out/bin/$prog" \
              --suffix LEAN_PATH : "${leanPath}" \
              --suffix LEAN_SRC_PATH : "${leanSrcPath}"
          done
        '';
        passthru = {
          inherit leanLibs leanPath leanSrcPath;
          inherit (leanPkgs) lean4 mathlib;
        };
        meta.mainProgram = "lean";
      };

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
          (sage.override { requireSageTests = false; })
          gap
          singular
          maxima
          giac
          macaulay2

          # Numerical and statistical computing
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

          # Prefer the Nix toolchain over Elan's lean and lake proxies.
          (lib.hiPrio leanWithMathlib)
          (lib.lowPrio elan)
          rocqWithMath
        ];
        ignoreCollisions = true;
      };
    in
    {
      packages.${system} = {
        default = toolkit;
        lean = leanWithMathlib;
        mathlib = leanPkgs.mathlib;
        rocq = rocqWithMath;
        pari = pariWithData;
        elan = pkgs.elan;
      };

      devShells.${system} = {
        default = pkgs.mkShell { packages = [ toolkit ]; };
        lean = pkgs.mkShell { packages = [ leanWithMathlib pkgs.git ]; };
        # Keep the Nix Mathlib search paths out of Elan-managed projects.
        elan = pkgs.mkShell {
          packages = with pkgs; [ elan git curl zstd ];
        };
      };

      checks.${system}.lean-mathlib = pkgs.runCommand "lean-mathlib-test" {
        nativeBuildInputs = [ leanWithMathlib ];
      } ''
        export HOME="$TMPDIR"
        cat > Test.lean <<'LEAN'
        import Mathlib

        example (x y : ℚ) : (x + y)^2 = x^2 + 2*x*y + y^2 := by
          ring

        example : Nat.Prime 101 := by
          norm_num

        #check WeierstrassCurve
        #check WeierstrassCurve.Δ
        #check Module.finrank
        LEAN
        lean --version
        lake --version
        lean Test.lean
        lake env lean Test.lean
        touch "$out"
      '';
    };
}
