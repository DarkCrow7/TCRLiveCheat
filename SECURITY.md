# Security Policy

## Scope & Transparency

- **100% Readable Source:** This repository contains only plain Lua (`mod/scripts/main.lua`) and C# / WPF source (`app/`).
- **Zero Third-Party Dependencies:** `app/TCRLiveMenu.csproj` references zero third-party NuGet packages, and releases bundle zero third-party DLLs or binaries. Official **RE-UE4SS** must be downloaded separately from its official GitHub releases.
- **Zero Network Access:** Neither the Lua mod nor `TCRLiveMenu.exe` makes network requests, opens listening sockets, or sends telemetry.
- **No Shell Execution in Lua:** `mod/scripts/main.lua` does not invoke `os.execute` or `io.popen` (enforced by CI on every push and pull request).

## Local IPC & Console Runner

Communication between `TCRLiveMenu.exe` and the UE4SS Lua runtime happens exclusively via local JSON files under:

```text
%LOCALAPPDATA%\TotalConflictResistance\TCRLiveCheat\ipc\
```

The optional developer console runner (`run_console_cmd`) executes Unreal Engine console commands read strictly from `ipc\cmd.json` inside that user-scoped local directory. Treat write access to your Windows user profile's `%LOCALAPPDATA%` folder with standard OS trust boundaries; do not share or copy untrusted `cmd.json` files into that directory.

## Verifying Releases

You can verify release binaries in two ways:

1. Compare the SHA-256 checksums on the GitHub Release page against the build summary produced by the public Windows workflow in `.github/workflows/build.yml`.
2. Build directly from source using the command in `README.md` (requires the .NET 10 SDK).

## Reporting a Vulnerability

If you discover a security issue or suspicious behavior, please open a report via GitHub Issues on [`DarkCrow7/TCRLiveCheat`](https://github.com/DarkCrow7/TCRLiveCheat/issues) with reproduction steps (or request a private channel in the issue without posting sensitive details).
