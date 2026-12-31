{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/0bb8272318b4ca41bf0edc6224df3e3e3046b70d";
  outputs = { nixpkgs, ... }: {
    devShells = nixpkgs.lib.genAttrs
      [ "aarch64-darwin" "x86_64-darwin" "aarch64-linux" "x86_64-linux" ]
      (system: let
        pkgs = nixpkgs.legacyPackages.${system};
        beam = pkgs.beam.packages.erlang_29;
      in { default = pkgs.mkShell { shellHook = ''export MIX_HOME="$PWD/.mix"''; packages = [ beam.erlang beam.elixir_1_20 pkgs.python3 ]; }; });
  };
}
