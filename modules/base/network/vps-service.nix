# Shared restrictions for unprivileged VPS network services.
lib: name: {
  wantedBy = lib.mkDefault (lib.optional (!(lib.hasSuffix "@" name)) "multi-user.target");
  wants = [ "network-online.target" ];
  after = [ "network-online.target" ];
  serviceConfig = {
    DynamicUser = true;
    NoNewPrivileges = true;
    PrivateDevices = true;
    PrivateTmp = true;
    ProtectHome = true;
    ProtectSystem = "strict";
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    CapabilityBoundingSet = lib.mkDefault "";
    UMask = "0077";
    Restart = "on-failure";
    RestartSec = lib.mkDefault "5s";
    StateDirectory = lib.mkDefault (lib.removeSuffix "@" name);
    StateDirectoryMode = "0700";
  };
}
