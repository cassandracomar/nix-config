{
  iosevka,
  callPackage,
  ...
}: let
  privateBuildPlan = {
    family = "Iosevka";
    ligations.inherits = "dlig";
    ligations.enables = ["slasheq"];
    exportGlyphNames = true;
  };
  iosevka-custom =
    (iosevka.override {
      inherit privateBuildPlan;
      set = "-Custom";
    }).overrideAttrs (old: {
      requiredSystemFeatures = (old.requiredSystemFeatures or []) ++ ["big-parallel"];
      buildPhase = ''
        export HOME=$TMPDIR
        runHook preBuild

        # pipe to cat to disable progress bar
        npm run build --no-update-notifier -- --targets=ttf::"$pname" --jCmd=$NIX_BUILD_CORES --verbosity=9 | cat

        runHook postBuild
      '';
    });
  iosevka-custom-mono = iosevka-custom.override {
    privateBuildPlan = privateBuildPlan // {spacing = "term";};
  };
  nerdFontPatcher = callPackage ./nerdFontPatcher.nix {};
in {
  inherit iosevka-custom;
  iosevka-nerd-font = nerdFontPatcher iosevka-custom-mono {};
  iosevka-nerd-font-mono = nerdFontPatcher iosevka-custom-mono {mono = true;};
}
