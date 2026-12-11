{ lib }:
{
  mkSettings =
    {
      baseSettings,
      packagePaths ? [ ],
      extraPackages ? [ ],
      theme ? "stylix",
      settingsOverrides ? { },
    }:
    let
      generatedSettings = baseSettings // {
        inherit theme;
        packages = packagePaths ++ extraPackages;
      };
    in
    lib.recursiveUpdate generatedSettings settingsOverrides;
}
