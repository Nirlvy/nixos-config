{
  lib,
  fetchurl,
  runCommand,
  dpkg,
  gnutar,
}:
let
  version = "11.1.0.11723";
  archive = "wps-office_${version}_amd64.deb";
  # Kingsoft's original CN package, mirrored by Ubuntu Kylin.
  src = fetchurl {
    urls = [
      "https://mirrors.nju.edu.cn/ubuntukylin/pool/partner/${archive}"
      "https://mirrors.aliyun.com/ubuntukylin/pool/partner/${archive}"
    ];
    hash = "sha256-U+Cw8351aPbnY6oT8UlA4u2XFo4YX8swCVq4ARlpBiM=";
  };
in
runCommand "wps-office-mui-zh-cn-${version}" {
  inherit version src;
  pname = "wps-office-mui-zh-cn";
  nativeBuildInputs = [ dpkg gnutar ];
  disallowedReferences = [ src ];
  meta = {
    description = "Simplified Chinese UI resources from the matching Kingsoft WPS Office release";
    homepage = "https://www.wps.cn/product/wpslinux";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
  };
} ''
  set -o pipefail
  mui="$out/share/wps-office/mui"
  mkdir -p "$mui"
  dpkg-deb --fsys-tarfile "$src" | tar -x -C "$mui" --strip-components=6 \
    ./opt/kingsoft/wps-office/office6/mui/zh_CN
  for component in wps et wpp; do
    test -s "$mui/zh_CN/$component.qm"
  done
''
