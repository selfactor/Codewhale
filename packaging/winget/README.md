# WinGet packaging for Stui

WinGet installs `HunterBown.Stui` as the portable x64 command `stui`. It uses the legacy asset filename `stui-tui-windows-x64.exe` and declares the Microsoft Visual C++ 2015+ x64 runtime dependency. The local manifest targets 0.10.5; the public WinGet package may lag GitHub Releases while Microsoft reviews each submission. The release also provides a separate NSIS installer and native ARM64 archives. [Published manifests](https://github.com/microsoft/winget-pkgs/tree/master/manifests/h/HunterBown/Stui)

## Prepare a manifest

Run the generator with the release version and its checksum directory. It selects the exact portable executable from `stui-artifacts-sha256.txt` and updates `packaging/winget/HunterBown.Stui.yaml`.

```bash
./packaging/winget/generate-winget-manifest.sh X.Y.Z /path/to/release-assets
```

Validate the resulting singleton on Windows.

```powershell
winget validate --manifest packaging/winget/HunterBown.Stui.yaml
```

Microsoft maintains the public package as a multi-file manifest. A separately approved submission updates that package using the verified installer URL, hash, architecture and command. [Published manifests](https://github.com/microsoft/winget-pkgs/tree/master/manifests/h/HunterBown/Stui)

## FreeBSD

FreeBSD has no prebuilt GitHub Release asset (see `docs/INSTALL.md` § FreeBSD). Install via Cargo:

```bash
pkg install -y rust pkgconf  # or ports-mgmt/pkg
cargo install stui-cli --locked   # provides `stui`
```

The npm wrapper on FreeBSD exits with `Unsupported platform: freebsd` and points to the Cargo path.
A native `pkg install stui` port is tracked as a follow-up to #1097 — contributions welcome
under `packaging/freebsd/`.
