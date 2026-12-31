# Compiler upgrades

**Upgrading from 0.0.8 or earlier?** [Install 0.4.0 using the signed
assets](#installing-040). The older updater cannot install this release.
From 0.1.0 or later, use the same procedure to update both the compiler and the
source libraries, including the 3D engine. Run `flexscript upgrade` for the
compiler alone.

The new compiler supports:

```sh
flexscript upgrade --check
flexscript upgrade
```

`--check` reports whether a newer stable release is available. `upgrade` downloads
and installs it, replacing the running compiler's executable. Both commands
query the latest stable release of `J45k4/flexscript` on GitHub. Tags must have
the numeric form `major.minor.patch`; an equal or older release is never installed.

The executable can have any name. For a local build, for example:

```sh
./build/flex upgrade --check
```

This command is implemented in Flexscript. HTTPS downloads use the Flexscript
TCP/HTTP libraries and OpenSSL 3 through C FFI. Install `libssl.so.3`, `libcrypto.so.3` and a trusted
CA certificate store. Curl and shell subprocesses are not used. Compilation
emits machine code directly; the full compiler requires the glibc loader and libc.
Programs without FFI retain standalone native executables. The separate static
bootstrap core can build the full compiler but cannot perform HTTPS upgrades.
A failed download returns an error and leaves the compiler intact.

Before downloading the candidate compiler, Flexscript verifies the release's
`SHA256SUMS.sig` with the Ed25519 public key hardcoded into the compiler. The signed
message includes the release version, `linux-x86_64` target and exact `SHA256SUMS`
bytes. This prevents substituting checksums or reusing a signature for another
version or target. Missing, malformed or invalid signatures stop the upgrade;
there is no unsigned fallback or downloaded-key trust. `--check` only queries
release metadata; it reports availability without authenticating release assets.

Flexscript then calculates SHA-256 itself and compares the binary with the signed
`SHA256SUMS`. It checks the native Linux x86-64 ELF layout, stages
the executable beside the installation, and requires its `--version` output to
match the release tag. It then preserves the installation's owner and permission
bits and atomically renames the staged file over the installed compiler.

You need write access to the compiler's directory. The command does not invoke
sudo. A symlink launcher updates its resolved executable and keeps the symlink.
Concurrent upgrades are locked, changes to the installed inode are rejected, and
handled interruptions clean up the staging directory. Setuid/setgid installations
are rejected. Like other atomic file replacements, existing hard links continue
to refer to the old executable.

Release metadata and checksum files are limited to 64 KiB, compiler downloads to
64 MiB, detached signatures to exactly 64 bytes, and each download or version
probe to 30 seconds. Downloads run in worker processes so the deadline also
bounds DNS resolution. Signature verification happens before the candidate is
executed, including its `--version` probe. See [Release signing](signing.md).

Signature enforcement begins with 0.0.4. The published 0.0.2 binary predates
the upgrade command. The published 0.0.3 updater
checks HTTPS and checksums but does not enforce release signatures. Use a
[verified installation](installation.md) to move to a current compiler.
Later upgrades enforce the pinned key automatically. The static core cannot
perform HTTPS upgrades.

## Moving to position-independent executables

Earlier updaters recognize only the historical `ET_EXEC` files. They
reject a new `ET_DYN` compiler at the ELF validation step, even with a
valid signature and digest. A successful `--check` only confirms that a
release is available.

The updater does not automatically traverse intermediate versions. Use
the [one-time installation below](#installing-040) for the transition.

The [new validator](../compiler/native-validate.flex) recognizes both
historical release layouts and the [hardened layout](native-elf.md).
It checks the load ranges and flags, stack permissions, dynamic linkage
and relocation destinations. The installed compiler's signature, digest,
version and atomic replacement checks still apply.

## Installing 0.4.0

These commands install the full compiler and matching source libraries
under `$HOME/.local` on Linux x86-64. They work for a new installation or
an existing regular file at `$HOME/.local/bin/flexscript`. If you use a
symlink, install into the prefix that owns its target instead.

Start at the root of a **previously trusted** Flexscript checkout such as
0.0.8, or set `key` below to an independently trusted copy of the
[release public key](signing.md). You need curl, OpenSSL 3, sha256sum, tar
and glibc. Check that your environment permits `getrandom` and `mprotect`.
The commands verify the version-bound signature and all three hashes
before extracting or running any downloaded code.

```sh
(
  set -eu
  key="$PWD/keys/release-ed25519.pub.pem"
  test -r "$key"
  prefix="$HOME/.local"
  test ! -L "$prefix/bin/flexscript"
  version=0.4.0
  base="https://github.com/J45k4/flexscript/releases/download/$version"
  compiler="flexscript-$version-linux-x86_64"
  libraries="flexscript-libraries-$version.tar.gz"
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  cd "$work"
  for file in SHA256SUMS SHA256SUMS.sig "$compiler" \
      "flexscript-core-$version-linux-x86_64" "$libraries"
  do
    curl --proto '=https' -fsSL "$base/$file" -o "$file"
  done
  printf 'Flexscript release signature v1\nversion=%s\ntarget=linux-x86_64\n' \
    "$version" > signed-checksums
  cat SHA256SUMS >> signed-checksums
  openssl pkeyutl -verify -rawin -pubin -inkey "$key" \
    -in signed-checksums -sigfile SHA256SUMS.sig
  sha256sum --strict --check SHA256SUMS
  chmod +x "$compiler"
  test "$("./$compiler" --version)" = "flexscript $version"
  tar -xzf "$libraries"
  "./$compiler" scripts/install.flex -o install
  ./install --compiler "$PWD/$compiler" --prefix "$prefix"
  "$prefix/bin/flexscript" --version
)
```

Expect `flexscript 0.4.0`. Make sure the intended `bin` directory comes
first on your PATH and check `command -v flexscript`. Rebuild existing
programs for the [new memory protections](native-elf.md). Future
`flexscript upgrade` runs update the compiler executable only. Repeat
the verified bundle installation for matching library updates.

## Verification

Build `build/tools` once using the [Flexscript tooling instructions](bootstrapping.md).

```sh
build/tools/test-upgrade build/stage2
```

Tests use disposable installations and a local HTTPS release server, exercising
actual native compiler binaries and OpenSSL without touching a user installation
or the public network.
They cover successful upgrades, imports after an upgrade, symlink launchers,
permission preservation, check-only operation, version comparison, invalid
metadata, download failures, checksums, ELF validation, failed version probes,
concurrent upgrades, target replacement, staging collisions and interruption
cleanup. Signature tests reject missing, truncated, oversized, corrupted and
wrong-key signatures, changed manifests, and signatures for another version or
target before fetching the binary. Successful signed upgrades work with an empty
executable search path. SHA-256 is independently checked against OpenSSL's independent SHA-256 implementation, including
padding boundaries, binary messages and a million-byte message.

The bootstrap script runs the upgrade suite against stages 1 and 2. Its report
and the separate `upgrade-tests.json` are included in CI build artifacts; packaging
requires both stages to pass. `scripts/test-signature.flex` additionally checks
RFC 8032 Ed25519 vectors, non-canonical signatures and the CI signing helper.
