#!/usr/bin/env bash
# Run from Cloud Shell for an existing VM. Configures instance access and opts
# this VM into Let's Encrypt's subscriber agreement for public IP certificates.
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo "Usage: $0 INSTANCE ZONE [REALITY_PEER]" >&2
  exit 2
fi
# Optional direct SSH from one administrator's public IPv4 address.
ssh_source=${SSH_SOURCE_CIDR:-}
if [[ -n $ssh_source && ! $ssh_source =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/32$ ]]; then
  echo "SSH_SOURCE_CIDR must be one public IPv4 address with a /32 suffix." >&2
  exit 2
fi
instance=$1
zone=$2
vm=$(gcloud compute instances describe "$instance" --zone="$zone" --format=json)
existing_peer=$(jq -r 'first(.metadata.items[]? | select(.key == "vps-reality-peer") | .value) // "www.microsoft.com"' <<<"$vm")
peer=${3:-$existing_peer}
if [[ ! $peer =~ ^[[:alnum:]][[:alnum:].-]*\.[[:alpha:]]{2,63}$ ]]; then
  echo "Invalid REALITY peer DNS name: $peer" >&2
  exit 2
fi
ip=$(jq -er '.networkInterfaces[0].accessConfigs[0].natIP // empty' <<<"$vm") || {
  echo "The VM needs an external IPv4 address on nic0." >&2
  exit 1
}
tier=$(jq -er '.networkInterfaces[0].accessConfigs[0].networkTier' <<<"$vm")
network=$(jq -er '.networkInterfaces[0].network' <<<"$vm")
network_project=$(jq -er '.networkInterfaces[0].network | split("/projects/")[1] | split("/")[0]' <<<"$vm")
tag=nixos-vps-$(jq -er '.id' <<<"$vm")
region=${zone%-*}
addresses=$(gcloud compute addresses list --filter="address=$ip" --format=json)
if ! jq -e --arg region "$region" 'any(.[]; (.region // "") | endswith("/" + $region))' <<<"$addresses" >/dev/null; then
  echo "WARNING: $ip is ephemeral. Stop/start can change the subscription address." >&2
  printf 'To reserve this address in place: gcloud compute addresses create %q --addresses=%q --region=%q --network-tier=%q\n' \
    "$tag" "$ip" "$region" "$tier" >&2
fi

# Only reuse rules scoped to this VM, on its own VPC, with the expected ports.
ensure_rule() {
  local name=$1 source=$2 allow=$3 rules
  rules=$(gcloud compute firewall-rules list --project="$network_project" --filter="name=$name" --format=json)
  if [[ $(jq 'length' <<<"$rules") == 0 ]]; then
    gcloud compute firewall-rules create "$name" --project="$network_project" \
      --network="${network##*/}" --direction=INGRESS --source-ranges="$source" --target-tags="$tag" --allow="$allow"
  elif ! jq -e --arg net "$network" --arg tag "$tag" --arg src "$source" --arg allow "$allow" '
    .[0] | .network == $net and .direction == "INGRESS" and (.disabled != true)
      and .targetTags == [$tag] and .sourceRanges == [$src]
      and ((.sourceTags // []) == []) and ((.sourceServiceAccounts // []) == [])
      and (([.allowed[]? | .IPProtocol as $p | (.ports // ["*"])[] | $p + ":" + .] | sort)
           == ($allow | split(",") | sort))' <<<"$rules" >/dev/null; then
    echo "Existing rule $name differs from the expected VPC, target, source or ports. Inspect it before retrying." >&2
    exit 1
  fi
}
ensure_rule "$tag-ssh" 35.235.240.0/20 tcp:22
if [[ -n $ssh_source ]]; then
  ensure_rule "$tag-ssh-direct" "$ssh_source" tcp:22
fi
ensure_rule "$tag-public" 0.0.0.0/0 tcp:80,tcp:8443,tcp:18443,tcp:11010,udp:11010
if ! jq -e --arg tag "$tag" '(.tags.items // []) | index($tag) != null' <<<"$vm" >/dev/null; then
  gcloud compute instances add-tags "$instance" --zone="$zone" --tags="$tag"
fi
if ! jq -e --arg ip "$ip" --arg peer "$peer" '
    (.metadata.items // [] | from_entries) as $m
    | (($m["enable-oslogin"] // "") | ascii_upcase) == "TRUE" and
      $m["vps-subscription-ip"] == $ip and $m["vps-reality-peer"] == $peer
  ' <<<"$vm" >/dev/null; then
  gcloud compute instances add-metadata "$instance" --zone="$zone" \
    --metadata="enable-oslogin=TRUE,vps-subscription-ip=$ip,vps-reality-peer=$peer"
fi

printf 'Configured %s (%s). To issue now on an updated image:\n' "$instance" "$ip"
printf 'gcloud compute ssh %q --zone=%q --tunnel-through-iap --command=%q\n' \
  "$instance" "$zone" 'sudo systemctl start vps-subscription-acme.service'
