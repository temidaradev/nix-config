# Nushell environment configuration

# Ensure user local bins are on PATH
use std/util "path add"
path add $"($env.HOME)/.local/bin"
path add $"($env.HOME)/.nix-profile/bin"

# Generate autoload integrations for starship, zoxide, and carapace
let autoload_dir = ($nu.data-dir | path join "vendor/autoload")
mkdir $autoload_dir

if (which starship | is-not-empty) {
    starship init nu | save -f ($autoload_dir | path join "starship.nu")
}
if (which zoxide | is-not-empty) {
    zoxide init nushell | save -f ($autoload_dir | path join "zoxide.nu")
}
if (which carapace | is-not-empty) {
    $env.CARAPACE_BRIDGES = "zsh,fish,bash,inshellisense"
    carapace _carapace nushell | save -f ($autoload_dir | path join "carapace.nu")
}
