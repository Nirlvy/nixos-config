#!/usr/bin/env python3
"""Update custom packages with nix-update; roll back incomplete updates."""

import argparse
import subprocess
from itertools import product
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MAPLE = "jetbrains-maple-mono"
DEFAULT_VARIANT = "XX-XX-XX-XX"
VARIANTS = ["-".join(parts) for parts in product(
    ("NF", "XX"), ("NR", "XX"), ("NL", "XX"), ("HT", "XX")
)]
PACKAGES = {
    MAPLE: "stable",
    "waydroid_script": "branch",
    "sddm-sugar-candy": "branch",
    "StarRailGrubThemes-firefly": "branch",
    "ttf-wps-fonts": "branch",
}


def run(args):
    subprocess.run(args, cwd=REPO, check=True)


def native_update(name, mode, *, build=False, variants=False):
    args = [
        "nix", "run", "--inputs-from", ".", "nixpkgs#nix-update", "--",
        "--flake", f"--version={mode}", "--override-filename",
        f"pkgs/{name}/default.nix",
    ]
    if variants:
        for variant in VARIANTS:
            if variant != DEFAULT_VARIANT:
                args += ["--subpackage", f"variantPackages.{variant}"]
    if build:
        args.append("--build")
    run([*args, f"nixosConfigurations.Runtime.pkgs.{name}"])


def update_package(name, *, dry=False, refresh_only=False):
    path = REPO / "pkgs" / name / "default.nix"
    original = path.read_bytes()
    success = False
    try:
        if not refresh_only:
            native_update(name, PACKAGES[name])
        # A version check can skip an unchanged tag. Always verify its hashes,
        # including every font variant, using the actual package fetchers.
        native_update(name, "skip", build=True, variants=name == MAPLE)
        success = True
        return path.read_bytes() != original
    finally:
        if dry or not success:
            path.write_bytes(original)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("only", nargs="*", help="limit to these package names")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--no-flake-update", action="store_true")
    parser.add_argument("--refresh-maple-hashes", action="store_true")
    args = parser.parse_args()

    for name in args.only:
        if name not in PACKAGES:
            parser.error(f"unknown package: {name}")
    if args.refresh_maple_hashes:
        update_package(MAPLE, dry=args.dry_run, refresh_only=True)
        return
    if not args.no_flake_update and not args.dry_run:
        run(["nix", "flake", "update"])
    for name in args.only or PACKAGES:
        print(f"== {name}", flush=True)
        update_package(name, dry=args.dry_run)


if __name__ == "__main__":
    main()
