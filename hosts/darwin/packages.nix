{ pkgs }:

with pkgs; {
  system = [
    # Shell + CLI
    bash
    git-lfs
    gnupg
    pinentry_mac
    lsd
    btop
    curl
    gnused
    automake
    cmake
    ninja
    just
    patch
    figlet
    cmatrix
    lolcat
    rich-cli
    nmap
    mtr
    inetutils
    qemu

    # macOS hardware/embedded
    esptool
    #micropython

    # Editors
    neovim-remote
    emacs
    bear

    # Languages / toolchains
    python312
    nodejs_22
    pnpm
    yarn
    lua-language-server
    luarocks
    sccache
    clang-tools
    ccls
    stylua
    cocogitto
    tailwindcss
    xcodegen

    # Media / graphics
    graphicsmagick
    vips
    ghostscript

    # Networking
    nikto
    dnsmap
  ];
}
