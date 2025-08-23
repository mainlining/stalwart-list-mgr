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
          cargoHash = "sha256-D9qq+33xMmS3E5AtF0eXwfFuT5ox1yAHyC9YLhlFxJQ=";
          nativeBuildInputs = [
            nixpkgs.legacyPackages.${system}.pkg-config
          ];
          buildInputs = [
            nixpkgs.legacyPackages.${system}.openssl
          ];
          meta.mainProgram = "stalwart-list-mgr";
        };
      });

      nixosModules.default = self.nixosModules.stalwart-list-mgr;
      nixosModules.stalwart-list-mgr =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          cfg = config.services.stalwart-list-mgr;
        in
        {
          options.services.stalwart-list-mgr = {
            enable = lib.mkEnableOption "stalwart-list-mgr";
            baseUrl = lib.mkOption {
              type = lib.types.str;
              description = "Base URL where stalwart-list-mgr is hosted";
              default = "http://127.0.0.1";
            };
            listName = lib.mkOption {
              type = lib.types.str;
              description = "Mailing List Name";
              default = "Stalwart";
            };
            smtpFrom = lib.mkOption {
              type = lib.types.str;
              description = "SMTP sender address";
              default = cfg.smtpUsername;
            };
            smtpHost = lib.mkOption {
              type = lib.types.str;
              description = "SMTP server";
              default = "localhost";
            };
            smtpReplyTo = lib.mkOption {
              type = lib.types.str;
              description = "SMTP reply to address";
              default = "admin@localhost";
            };
            smtpUsername = lib.mkOption {
              type = lib.types.str;
              description = "SMTP username";
              default = "no-reply@localhost";
            };
            principalUrl = lib.mkOption {
              type = lib.types.str;
              description = "Stalwart API principal URL";
              default = "http://localhost/api/principal/list";
            };
            address = lib.mkOption {
              type = lib.types.str;
              description = "Address to listen on";
              default = "::1";
            };
            port = lib.mkOption {
              type = lib.types.str;
              description = "Port to listen on";
              default = "8000";
            };
            stalwartKeyFile = lib.mkOption {
              type = lib.types.path;
              description = "Path to a file containing the Stalwart API key";
            };
            smtpPasswordFile = lib.mkOption {
              type = lib.types.path;
              description = "Path to a file containing the SMTP password";
            };
          };
          config = lib.mkIf cfg.enable {
            users = {
              groups.stalwart-list-mgr = { };
              users.stalwart-list-mgr = {
                isSystemUser = true;
                group = "stalwart-list-mgr";
              };
            };
            systemd.services.stalwart-list-mgr = {
              description = "stalwart-list-mgr";
              after = [ "network.target" ];
              wantedBy = [ "multi-user.target" ];
              environment = {
                "LIST_MGR_BASE_URL" = cfg.baseUrl;
                "LIST_MGR_NAME" = cfg.listName;
                "LIST_MGR_SMTP_FROM" = cfg.smtpFrom;
                "LIST_MGR_SMTP_HOST" = cfg.smtpHost;
                "LIST_MGR_SMTP_REPLY_TO" = cfg.smtpReplyTo;
                "LIST_MGR_SMTP_USERNAME" = cfg.smtpUsername;
                "LIST_MGR_SW_URL" = cfg.principalUrl;
                "ROCKET_ADDRESS" = cfg.address;
                "ROCKET_PORT" = cfg.port;
              };
              serviceConfig = {
                LoadCredential = [
                  "smtp:${cfg.smtpPasswordFile}"
                  "stalwart:${cfg.stalwartKeyFile}"
                ];
                User = "stalwart-list-mgr";
                Group = "stalwart-list-mgr";
                CapabilityBoundingSet = [ "" ];
                DeviceAllow = [
                  "/dev/stdin"
                  "/dev/urandom"
                ];
                DevicePolicy = "strict";
                LockPersonality = true;
                MemoryDenyWriteExecute = true;
                NoNewPrivileges = true;
                PrivateDevices = true;
                PrivateTmp = true;
                PrivateUsers = true;
                ProcSubset = "pid";
                ProtectClock = true;
                ProtectControlGroups = true;
                ProtectHome = true;
                ProtectHostname = true;
                ProtectKernelLogs = true;
                ProtectKernelModules = true;
                ProtectKernelTunables = true;
                ProtectProc = "invisible";
                ProtectSystem = "strict";
                RemoveIPC = true;
                RestrictAddressFamilies = [
                  "AF_INET"
                  "AF_INET6"
                  "AF_UNIX"
                ];
                RestrictNamespaces = true;
                RestrictRealtime = true;
                RestrictSUIDSGID = true;
                SystemCallArchitectures = "native";
                SystemCallFilter = [
                  "@system-service"
                  "~@privileged"
                  "~@resources"
                ];
                UMask = "0027";
              };
              script = ''
                export LIST_MGR_SMTP_PASSWORD=$(cat "$CREDENTIALS_DIRECTORY"/smtp)
                export LIST_MGR_SW_KEY=$(cat "$CREDENTIALS_DIRECTORY"/stalwart)
                exec ${lib.getExe self.packages.${pkgs.system}.stalwart-list-mgr}
              '';
            };
          };
        };

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
