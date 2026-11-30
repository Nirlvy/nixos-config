# Nirlvy's NixOS configuration

`Runtime` is the only active host in the flake. `NullPointer` and `WSL` are retained as inactive configurations. Use `.#Runtime` explicitly when building this checkout.

## CI and binary cache

- `cache-build` always evaluates Runtime on PRs. It builds the full system closure for the repository's automated package-update PRs and rebuilds binary cache targets when their inputs change. The package list lives in `ci/cache-targets.nix`.
- Only trusted `main` builds publish to Cachix, after validation. PRs can read the cache but the build has no cache-write token.
- `update-pkgs` recalculates source pins and opens the automated PR; it leaves `flake.lock` alone. The PR check verifies the closure against the current base. Update flake inputs separately, in a small PR.

## Remote-access changes

Moonlight connects to the Runtime host's EasyTier IP. Runtime permits default Sunshine streaming and SSH on `et-nh`, not all interfaces. Admin UI access and router port forwards are not part of this setup. The UDP `11011` EasyTier listener is intentionally retained until direct connectivity is tested. If Sunshine also needs to serve a trusted LAN, add explicit LAN interface/source rules instead of enabling global automatic port opening.

Before applying network changes, build first and arrange independent console access or a timed fallback to the old system. Use `nixos-rebuild test --flake .#Runtime`, then reconnect from another device and verify video, audio and input before switching permanently.
