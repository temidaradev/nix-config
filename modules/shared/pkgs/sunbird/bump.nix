{ writeShellApplication, curl, jq, gawk, gnugrep, gnused, coreutils }:

writeShellApplication {
  name = "sunbird-bump";
  runtimeInputs = [
    curl
    jq
    gawk
    gnugrep
    gnused
    coreutils
  ];
  text = ''
    exec ${./bump.sh} "$@"
  '';
}
