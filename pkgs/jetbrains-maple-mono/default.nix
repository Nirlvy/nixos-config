{
  stdenvNoCC,
  fetchzip,
  lib,
  variants ? "XX-XX-XX-XX",
}:
let
  pname = "jetbrains-maple-mono";
  owner = "SpaceTimee";
  version = "1.2304.79";

  # NF: Nerd Font
  # NR: CN Narrow
  # NL: No Ligatures
  # HT: Hinted (for low resolution displays)
  hashes = {
    NF-NR-NL-HT = "sha256-qwU7z1/Rw0Q16lzSpYVtGWK2CZbn9gZjwsMFcdQf40A=";
    NF-NR-NL-XX = "sha256-RRHMcd7Y/WX9EqYY71moYyvqUe3Rcvb4/9OEt1mJj/o=";
    NF-NR-XX-HT = "sha256-hncB/T6QMzMcGXEghmr+hVlA04UmkWx/hbCd0dCdRps=";
    NF-NR-XX-XX = "sha256-7naXf/ALzRAhoPxtGSC1pnr8uJoYgmIGo3tlafoIfJc=";
    NF-XX-NL-HT = "sha256-AbBbwzRhOaF1XqNwRCDb07fAFhoBKVIzdJXsDbKLroI=";
    NF-XX-NL-XX = "sha256-iubUludWxGPuW7/DUuh3LInIiYCreJt5KwpSebKIUyY=";
    NF-XX-XX-HT = "sha256-flAFyKOkT2E1DzKBqwm54u1BFtHVJZzZSDxqjnfGjBA=";
    NF-XX-XX-XX = "sha256-leYhfV9pTZKHHZ8nneAEbA8vjRoLefamywwFyMslFAM=";
    XX-NR-NL-HT = "sha256-bXtmGIMscwEimalULq7ZtTSUJ/pti54JWLNtnRjt78U=";
    XX-NR-NL-XX = "sha256-HzEZg3oaLyuaWPqeTRtAjVnhJ4VPxV+3cPONf4OeQ0s=";
    XX-NR-XX-HT = "sha256-9x10r8tdCisqOdf2LtO/TEY2LmyI8PTSmjFzi0ML3Zo=";
    XX-NR-XX-XX = "sha256-ThutNbM54wRsqFbqQPHZeENbypUur7xKeFAnI08oSfI=";
    XX-XX-NL-HT = "sha256-ndwB5i/+gXAQ9oLRRLXrcwj4FTvDfFq6BI7N1dzHB4Y=";
    XX-XX-NL-XX = "sha256-TIhtwkufqQTveoOHVGsB/QrUJlwbBhpjf1+zFOsfEek=";
    XX-XX-XX-HT = "sha256-e2VKufRF+VM2kkef54/qdaKQmNZtwKcvuz7TksQYHc0=";
    XX-XX-XX-XX = "sha256-YjrdX1SECR0+Hg94BBu61/IncPOLEZeGgLURXkECxaI=";
  };

  mkVariant = variant: stdenvNoCC.mkDerivation {
    inherit pname version;

    src = fetchzip {
      url = "https://github.com/${owner}/Fusion-JetBrainsMapleMono/releases/download/${version}/JetBrainsMapleMono-${variant}.zip";
      sha256 = hashes.${variant};
      stripRoot = false;
    };

    installPhase = ''
      runHook preInstall

      mkdir -p $out/share/fonts/truetype
      install -Dm444 $src/*.ttf $out/share/fonts/truetype

      runHook postInstall
    '';

    meta = {
      description = "JetBrains Maple Mono: The free and open-source font fused with JetBrains Mono & Maple Mono";
      homepage = "https://github.com/${owner}/Fusion-JetBrainsMapleMono";
      license = lib.licenses.ofl;
      platforms = lib.platforms.linux;
    };
  };
in
(mkVariant variants).overrideAttrs (_: {
  passthru.variantPackages = lib.genAttrs (builtins.attrNames hashes) mkVariant;
})
