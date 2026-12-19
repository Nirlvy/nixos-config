{ stdenvNoCC, fetchFromGitHub, ... }:
stdenvNoCC.mkDerivation {
  name = "StarRailGrubThemes";
  version = "20261121-044459-unstable-2026-12-08";

  src = fetchFromGitHub {
    owner = "voidlhf";
    repo = "StarRailGrubThemes";
    rev = "1abfe9cbbf30e9c8cae648e6a685df57db78887f";
    hash = "sha256-qMn/TyFfkGone+m7AHffxR5veFDlvoTQ8CB7RVakYWw=";
  };

  installPhase = ''
    cp -r ./assets/themes/Firefly $out
  '';
}
