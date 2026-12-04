# Releasing RingLight.exe

Built copies of `RingLight.exe` are published as GitHub releases, never committed to the repository. The workflow in `.github/workflows/release.yml` builds and publishes each one.

The newest release can always be downloaded from the same link, which is the one to share or put on the website:

https://github.com/itsblakeanthony/ringlight/releases/latest/download/RingLight.exe

## Why releases are few and never rebuilt

Windows SmartScreen decides whether to warn about a downloaded program by how many people have downloaded and run that exact file without trouble. For an unsigned program, "that exact file" means its exact bytes. Every new build starts again from no reputation, so:

- Each version is built **once**, on GitHub, and that file is the one everyone downloads. A tag that already has a release is never built again, and a release's file is never replaced.
- The build is deterministic: the same source always gives the same bytes. The workflow builds twice and stops if the two differ.
- Release only when a change is worth a user seeing the warning again. Small fixes can wait and go out together. Changes to the README, the design kit or anything else that is not built into the exe don't need a release at all.

Code signing changes this: with a certificate, reputation follows the publisher rather than each file, so new versions keep it. The place a signing step goes is marked in the workflow. Options include Azure Trusted Signing (a monthly fee, for individuals and companies with a verified identity) and SignPath Foundation (free for open source projects that qualify).

## Cut a release

1. Make sure the version in `RingLight.cs` (`App.Version`) is the one you want, with its line in `CHANGELOG.md`. The exe's file version in Windows comes from the same number.
2. Merge everything to the `exe` branch.
3. Tag that commit with the version and push only the tag. Don't use **Draft a new release** on GitHub's website: that makes the release itself, empty, and the workflow then refuses to publish into it.

   ```
   git checkout exe
   git pull
   git tag v0.3.0
   git push origin v0.3.0
   ```

4. Watch **Actions**, **Release**. When it finishes, the release appears under **Releases** with `RingLight.exe`, `SHA256SUMS.txt`, the changelog line, and the file's SHA256.

If the tag does not match `App.Version`, or that version is already released, the workflow stops without publishing anything.

## Check a downloaded file

Each release says the file's SHA256. In PowerShell: `Get-FileHash RingLight.exe`.

Each release is also attested: GitHub keeps a signed record that the file was built by this workflow from the tagged commit. With the GitHub CLI: `gh attestation verify RingLight.exe --repo itsblakeanthony/ringlight`.

## Built on GitHub and built at home are different files

`build.cmd` uses the C# compiler that is part of Windows, which can't make a deterministic build. The release uses Visual Studio's C# compiler (Roslyn), held to the same C# 5 so both compile the same source. The two exes behave the same but are different files, so a home-built copy has none of the release's SmartScreen reputation. Share the release, not a home build.
