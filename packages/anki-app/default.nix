{
  anki,
  lib,
  libicns,
  symlinkJoin,
}:

# nixpkgs' anki has no macOS app bundle, so wrap it in a minimal one.
symlinkJoin {
  inherit (anki) pname version meta;

  paths = [ anki ];

  nativeBuildInputs = [ libicns ];

  postBuild = ''
    app="$out/Applications/Anki.app/Contents"
    mkdir -p "$app/MacOS" "$app/Resources"

    png2icns "$app/Resources/Anki.icns" ${anki}/share/icons/hicolor/128x128/apps/anki.png

    cat > "$app/MacOS/Anki" <<EOF
    #!/bin/sh
    exec ${lib.getExe anki} "\$@"
    EOF
    chmod +x "$app/MacOS/Anki"

    cat > "$app/Info.plist" <<EOF
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
      <key>CFBundleName</key>
      <string>Anki</string>
      <key>CFBundleDisplayName</key>
      <string>Anki</string>
      <key>CFBundleIdentifier</key>
      <string>net.ankiweb.dtop</string>
      <key>CFBundleExecutable</key>
      <string>Anki</string>
      <key>CFBundleIconFile</key>
      <string>Anki</string>
      <key>CFBundlePackageType</key>
      <string>APPL</string>
      <key>CFBundleShortVersionString</key>
      <string>${anki.version}</string>
      <key>CFBundleVersion</key>
      <string>${anki.version}</string>
      <key>NSHighResolutionCapable</key>
      <true/>
    </dict>
    </plist>
    EOF
  '';
}
