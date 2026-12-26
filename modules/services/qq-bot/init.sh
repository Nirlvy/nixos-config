# Installed by Nix. Run manually after reviewing the upstream terms.
set -euo pipefail
umask 077
(( EUID == 0 )) || { echo "Run sudo qq-bot-init"; exit 1; }
state=/var/lib/qq-bot
test -d "$state"
cd "$state"
if ! podman image exists "$ASTRBOT_IMAGE"; then podman pull "$ASTRBOT_IMAGE"; fi
if ! podman image exists "$NERONET_IMAGE"; then
  dir=$(mktemp -d "$state/build.XXXXXXXX")
  cd "$dir"
  base=https://github.com/RinkaSK/NeroNet/releases/download/v2.3.3
  pkg=NeroNet-2.3.3-linux-x64-with-node
  docker=NeroNet-2.3.3-docker
  fetch() { curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 "$1" -o "$2"; }
  for f in SHA256SUMS.txt SHA256SUMS.txt.minisig "$pkg.tar.gz" "$docker.zip"; do
    fetch "$base/$f" "$f"
  done
  minisign -Vm SHA256SUMS.txt -P RWTmuuIUo7UBcUOPS5dc+4NEPFvp0FbYv1q2Vne+YC4PdwMLxSf5bXNi
  for f in "$pkg.tar.gz" "$docker.zip"; do
    awk -v file="*$f" '$2==file {print}' SHA256SUMS.txt | sha256sum -c -
  done
  mkdir -p context/NeroNet
  tar -xzf "$pkg.tar.gz" --strip-components=1 -C context/NeroNet
  python3 -I -m zipfile -e "$docker.zip" .
  cp "$docker"/{Dockerfile,neronet-entrypoint.sh,neronet-login-qr.sh} context/
  url=https://qqdl.gtimg.cn/qqfile/QQNTV2/9.9.38/release/94678ac2/QQ_3.2.36_261202_amd64_01.deb
  signedUrl=$(curl -fsS --retry 3 -H 'Content-Type: application/json' \
    -H 'x-oidb: {"uint32_command":"0x9b8e","uint32_service_type":1}' \
    -d "{\"url\":\"$url\"}" https://im.qq.com/http2rpc/gotrpc/noauth/trpc.qqntv2.urlsign.UrlSign/GetSign | jq -er '.data.url')
  fetch "$signedUrl" context/qq.deb
  test "$(openssl dgst -sha256 -binary context/qq.deb | base64)" = 'opS/qGqhxmBzSgYTAe4/45szSdcHzSf3u68Ms9ZiHsk='
  ubuntu=docker.io/library/ubuntu@sha256:2cdbdced2e493da98397988c0b9d4da21e8d4e4294a9bda51ee17d2df95e246a
  podman build --memory=768m --cpu-quota=110000 --build-arg BASE_IMAGE="$ubuntu" -t "$NERONET_IMAGE" context
  echo "Build files kept in $dir"
  cd "$state"
fi
if [[ ! -e /var/lib/astrbot/cmd_config.json ]]; then
  test ! -e "$state/initial-password"
  podman run --rm --network=none --cap-drop=ALL --security-opt=no-new-privileges \
    --user 1990:1990 -v /var/lib/astrbot:/AstrBot/data:rw -i \
    --entrypoint python "$ASTRBOT_IMAGE" - < "$BOOTSTRAP" > "$state/initial-password.new"
  test -s "$state/initial-password.new"
  mv "$state/initial-password.new" "$state/initial-password"
fi
touch "$state/prepared"
systemctl start podman-astrbot.service podman-neronet.service
echo "Use sudo qq-bot-login from a local SSH tunnel."
