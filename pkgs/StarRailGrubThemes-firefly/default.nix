{ stdenvNoCC, fetchFromGitHub, ... }:
stdenvNoCC.mkDerivation {
  name = "StarRailGrubThemes";

  src = fetchFromGitHub {
    owner = "voidlhf";
    repo = "StarRailGrubThemes";
    rev = "cd4fe8ed131cdcbd2540fc699a2e6320657ba81f";
    hash = "sha256-UEy+9WCJQummtG3Sz89ZtO4tBaon0URJ0zm8ulmKeLU=";
  };

  installPhase = ''
    cp -r ./assets/themes/Firefly $out
  '';
}
