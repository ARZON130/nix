# Módulo NixOS do cliente Tailscale e Taildrop sem impacto na latência de jogos.
# Opera apenas como peer-to-peer (`useRoutingFeatures = "none"`) com porta UDP liberada.
{ config, ... }:

{
  # === Tailscale (Client & Taildrop, Zero Gaming Latency Impact) ===
  # Runs strictly as a peer-to-peer client (no exit-node or subnet-router forwarding),
  # keeping online gaming traffic directly on the primary network interface.
  services.tailscale = {
    enable = true;
    useRoutingFeatures = "none";
    extraSetFlags = [ "--operator=arzon130" ];
  };

  # Trust tailscale0 for Taildrop/peer traffic and open Tailscale's UDP port for direct WireGuard NAT traversal
  networking.firewall = {
    trustedInterfaces = [ "tailscale0" ];
    allowedUDPPorts = [ config.services.tailscale.port ];
  };
}
