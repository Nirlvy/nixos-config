_: final: prev: {
  catppuccin-gtk = prev.catppuccin-gtk.override {
    accents = [ "sky" ];
    size = "compact";
    tweaks = [ "rimless" ];
  };

  jetbrains =
    let
      jetbra = prev.runCommand "jetbra" { } ''
        mkdir -p $out
        ${prev.unzip}/bin/unzip ${../pkgs/resources/jetbra.zip} -d $out
        cat >> $out/jetbra/config-jetbrains/url.conf << EOF
        [URL]
        PREFIX,https://account.jetbrains.com/lservice/rpc/obtainLicense.action
        EOF
      '';
      # https://jetbra.in/5d84466e31722979266057664941a71893322460
      vmoptions = ''
        --add-opens=java.base/jdk.internal.org.objectweb.asm=ALL-UNNAMED
        --add-opens=java.base/jdk.internal.org.objectweb.asm.tree=ALL-UNNAMED
        -javaagent:${jetbra}/jetbra/ja-netfilter.jar=jetbrains
      '';
    in
    prev.jetbrains
    // prev.lib.genAttrs [ "clion" "idea-ultimate" "rust-rover" "pycharm" ] (
      name:
      (prev.jetbrains.${name}.override {
        # forceWayland = true;
        vmopts = vmoptions;
      })
    );

  mpv = prev.mpv.override {
    mpv-unwrapped = prev.mpv-unwrapped.override { vapoursynthSupport = true; };
    extraMakeWrapperArgs = [
      "--prefix"
      "LD_LIBRARY_PATH"
      ":"
      "/run/opengl-driver/lib:${prev.lib.makeLibraryPath [ prev.ocl-icd ]}"
    ];
  };

  # obs-studio = prev.obs-studio.override { browserSupport = false; };

  qt6Packages = prev.qt6Packages // {
    fcitx5-with-addons = prev.qt6Packages.fcitx5-with-addons.override {
      fcitx5-configtool = prev.qt6Packages.fcitx5-configtool.override { kcmSupport = false; };
    };
  };

  svp = prev.svp.overrideAttrs { mpvForSVP = final.mpv; };

  tela-icon-theme = prev.tela-icon-theme.overrideAttrs {
    dontCheckForBrokenSymlinks = true;
    installPhase = ''
      runHook preInstall

      patchShebangs install.sh
      mkdir -p $out/share/icons
      ./install.sh -d $out/share/icons
      jdupes -l -r $out/share/icons

      runHook postInstall
    '';
  };

  wpsoffice = prev.wpsoffice.overrideAttrs (
    o:
    let
      mui = final.wps-office-mui-zh-cn;
    in
    assert prev.lib.assertMsg (o.version == mui.version) "WPS Office and zh_CN MUI versions must match";
    {
      nativeBuildInputs = (o.nativeBuildInputs or [ ]) ++ [ prev.makeWrapper ];
      # if want to include system fonts, add this line
      # <dir>/run/current-system/sw/share/X11/fonts</dir>
      postInstall = (o.postInstall or "") + ''
        muiDir="$out/opt/kingsoft/wps-office/office6/mui"
        mkdir -p "$muiDir/zh_CN"
        cp -R "${mui}/share/wps-office/mui/zh_CN/." "$muiDir/zh_CN/"
        fontConfig="$out/share/wps-fontconfig.conf"
        cat > "$fontConfig" <<EOF
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "fonts.dtd">
        <fontconfig>
        <dir>${prev.vista-fonts-chs}/share/fonts</dir>
        <dir>${prev.callPackage ../pkgs/ttf-wps-fonts { }}/share/fonts</dir>
        <cachedir>$out/share/wps-fontconfig-cache</cachedir>
        </fontconfig>
        EOF
        for prog in $out/bin/*; do
          if [ -x "$prog" ]; then
            wrapProgram "$prog" \
              --set FONTCONFIG_FILE "$fontConfig" \
              --set FONTCONFIG_PATH "$out/share/wps-fontconfig-cache"
          fi
        done
      '';
    }
  );
}
