{
  description = "OpenVPN host toolchain for EC2 bootstrap";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";
  };

  outputs = { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in {
      packages = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
        in {
          openvpn-host-tools = pkgs.buildEnv {
            name = "openvpn-host-tools";
            paths = with pkgs; [
              iptables
              ipset
              iproute2
              gawk
              python3
              podman
              jq
              shadow
              curl
            ];
          };
        });
    };
}
