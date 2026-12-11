{ stdenvNoCC, fetchFromGitHub, ... }:
stdenvNoCC.mkDerivation {
  name = "StarRailGrubThemes";
  version = "unstable-2026-12-01";

  src = fetchFromGitHub {
    owner = "voidlhf";
    repo = "StarRailGrubThemes";
    rev = "51a7323685573657cd26cf8b5e1b0c84d925c36b";
    hash = "sha256-dCPaXUaZfKV6cEG1SOLH1qSp/mxMiIy80xnHEvHI0TM=";
  };

  installPhase = ''
    cp -r ./assets/themes/Firefly $out
  '';
}
