{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  python3,
  gobject-introspection,
  wrapGAppsNoGuiHook,
  pipewire,
}:
let
  pythonEnv = python3.withPackages (ps: [ ps.pygobject3 ]);
in
stdenvNoCC.mkDerivation {
  pname = "aurora-focus";
  version = "0-unstable-2026-12-23";

  src = fetchFromGitHub {
    owner = "axxzywastaken";
    repo = "aurora-focus";
    rev = "bd21aa4e5923f03b774c571e0cb3f7a09494ab6f";
    hash = "sha256-pW7a565b9Ua7ytoO5Gs4XJkYlSpgqZ/ZNTgHk9CbP3Y=";
  };

  nativeBuildInputs = [
    gobject-introspection
    wrapGAppsNoGuiHook
  ];

  buildInputs = [
    pythonEnv
  ];

  dontBuild = true;
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/aurora-focus/backends" "$out/bin"
    install -Dm755 aurora-focus "$out/lib/aurora-focus/aurora-focus"
    install -Dm644 -t "$out/lib/aurora-focus/backends" backends/*.py backends/kwin.js
    substituteInPlace "$out/lib/aurora-focus/aurora-focus" \
      --replace-fail "#!/usr/bin/env python3" "#!${pythonEnv}/bin/python3"
    makeWrapper "$out/lib/aurora-focus/aurora-focus" "$out/bin/aurora-focus" \
      --prefix PATH : "${lib.makeBinPath [ pipewire ]}" \
      "''${gappsWrapperArgs[@]}"
    runHook postInstall
  '';

  meta = {
    description = "Keep off-screen desktop apps on Apple Silicon efficiency cores";
    homepage = "https://github.com/axxzywastaken/aurora-focus";
    platforms = lib.platforms.linux;
  };
}
