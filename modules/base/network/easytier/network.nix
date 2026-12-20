{
  # Shared intentionally by clients of the public discovery node.
  identity = {
    network_name = "NHos";
    network_secret = "147258";
  };
  interface = "et-nh";
  # Must match the subnet actually assigned by EasyTier DHCP.
  # Keep addressing unchanged during the relay/firewall migration.
  subnet = "10.126.126.0/24";
}
