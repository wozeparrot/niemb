# niemb's module list.
{ modulesPath, ... }:

{
  imports = import (modulesPath + "/module-list.nix") ++ [
    # niemb
    ./default.nix
  ];
}
