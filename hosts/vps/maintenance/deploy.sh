# Run as root via the vps-deploy writeShellApplication.
die() { echo "$*" >&2; exit 1; }
(( EUID == 0 )) || die "Use sudo vps-deploy."
state=/run/vps-deploy
profile=/nix/var/nix/profiles/system
unit=vps-deploy-rollback

# Serialize confirmation against the timer, including a rollback already queued.
exec 9>/run/vps-deploy.lock
flock -w 30 9 || die "Another deployment is busy."
case ${1:-} in
  test)
    [[ ! -d $state ]] || die "Pending deployment. Confirm or roll back first."
    old=$(readlink -e /run/current-system)
    [[ $old == "$(readlink -e "$profile")" ]] || die "Running system differs from the boot profile."
    [[ -x $old/sw/bin/vps-deploy ]] || die "Install vps-deploy on the booted generation first."
    mkdir -m 0700 "$state"
    trap 'rm -rf "$state"' EXIT
    ln -s "$old" "$state/old"
    nix build --no-write-lock-file --out-link "$state/new" /etc/nixos#nixosConfigurations.vps.config.system.build.toplevel
    new=$(readlink -e "$state/new")
    [[ $new != "$old" ]] || { echo "Already active."; exit 0; }
    systemd-run --unit="$unit" --on-active=5min --timer-property=AccuracySec=1s \
      --timer-property=RemainAfterElapse=no --property=Restart=on-failure --property=RestartSec=10s \
      "$old/sw/bin/vps-deploy" rollback
    trap - EXIT
    # The transient timer survives a lost SSH session. Reboot still uses the old profile.
    if timeout -k 10s 4m "$new/bin/switch-to-configuration" test \
      && systemctl is-active --quiet sshd.service && systemctl is-active --quiet "$unit.timer"; then
      touch "$state/ready"
      echo "Open another SSH session and run sudo vps-deploy confirm within 5 minutes."
      exit 0
    fi
    echo "Test failed. Restoring previous system." >&2
    ;;
  confirm)
    [[ -f $state/ready ]] || die "No successful test."
    systemctl is-active --quiet "$unit.timer" || die "No active test."
    new=$(readlink -e "$state/new")
    [[ $new == "$(readlink -e /run/current-system)" ]] || die "Test system changed."
    systemctl is-active --quiet sshd.service || die "SSH is down."
    # Commit exactly the closure that was tested, even if the flake changed.
    if nix-env --profile "$profile" --set "$new" && "$new/bin/switch-to-configuration" boot; then
      systemctl stop "$unit.timer"
      rm -rf "$state"
      echo "Boot profile updated."
      exit 0
    fi
    echo "Boot update failed. Restoring previous system." >&2
    ;;
  rollback)
    [[ -d $state ]] || exit 0
    ;;
  *) die "Usage: sudo vps-deploy {test|confirm|rollback}" ;;
esac

old=$(readlink -e "$state/old")
if [[ $old != "$(readlink -e "$profile")" ]]; then
  nix-env --profile "$profile" --set "$old"
  "$old/bin/switch-to-configuration" boot
fi
"$old/bin/switch-to-configuration" test
systemctl stop "$unit.timer" || true
rm -rf "$state"
echo "Restored previous system."
[[ $1 == rollback ]]
