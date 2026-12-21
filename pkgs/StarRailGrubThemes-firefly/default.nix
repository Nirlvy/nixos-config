{ stdenvNoCC, fetchFromGitHub, ... }:
stdenvNoCC.mkDerivation {
  name = "StarRailGrubThemes";
  version = "20261121-044459-unstable-2026-12-15";

  src = fetchFromGitHub {
    owner = "voidlhf";
    repo = "StarRailGrubThemes";
    rev = "1ebaff9c0e9df6a2d70bd222807fb994afc0e029";
    hash = "sha256-BP3uiecduPv66DEDfeQY83zgbNx5ZuUmLXJTuT9rusQ=";
  };

  installPhase = ''
    cp -r ./assets/themes/Firefly $out
  '';
}
