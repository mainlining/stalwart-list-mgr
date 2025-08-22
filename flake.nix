{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      forAllSystems = nixpkgs.lib.genAttrs [
        "aarch64-linux"
        "x86_64-linux"
      ];
    in
    {
      packages = forAllSystems (system: {
        default = self.packages.${system}.stalwart-list-mgr;
        stalwart-list-mgr = nixpkgs.legacyPackages.${system}.rustPlatform.buildRustPackage {
          name = "stalwart-list-mgr";
          src = ./.;
          cargoHash = "sha256-u88FljV7b6BuNn1K+98dO8QYXxo0/pyVj7K00XjP9tk=";
          nativeBuildInputs = [
            nixpkgs.legacyPackages.${system}.pkg-config
          ];
          buildInputs = [
            nixpkgs.legacyPackages.${system}.openssl
          ];
        };
      });

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}

