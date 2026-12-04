![GitHub Downloads (all assets, all releases)](https://img.shields.io/github/downloads/dariogriffo/preload-ng-debian/total)
![GitHub Downloads (all assets, latest release)](https://img.shields.io/github/downloads/dariogriffo/preload-ng-debian/latest/total)
![GitHub Release](https://img.shields.io/github/v/release/dariogriffo/preload-ng-debian)
![GitHub Release Date](https://img.shields.io/github/release-date/dariogriffo/preload-ng-debian)

<h1>
   <p align="center">
     <a href="https://www.debian.org/"><img src="https://github.com/dariogriffo/preload-ng-debian/blob/main/debian-logo.png" alt="Debian Logo" width="104"></a>
     <br>preload-ng for Debian
   </p>
</h1>
<p align="center">
 An adaptive readahead daemon: it learns which programs you use and loads them into memory before you launch them.
</p>

# preload-ng for Debian

This repository contains build scripts to produce the _unofficial_ Debian and
Ubuntu packages (.deb) for [preload-ng](https://github.com/firelzrd/preload-ng),
hosted at [deb.griffo.io](https://deb.griffo.io)

preload-ng is a fork of [preload-rs](https://github.com/arunanshub/preload-rs),
the Rust rewrite of the classic `preload` daemon. It watches which programs
run, predicts which will be launched next, and reads their binaries and shared
libraries into the page cache ahead of time. Compared to `preload` it adds a
least-squares prediction model, fanotify-based monitoring that also sees
short-lived programs, and a terminal UI (`preload-ng top`).

Currently supported distros are:
- Debian Bookworm (v12), Trixie (v13), Forky (v14), Sid
- Ubuntu Jammy (22.04), Noble (24.04), Questing (25.10), Resolute (26.04), Stonking (26.10)

Supported architectures:
- amd64 (x86_64) - All distributions
- arm64 (aarch64) - All distributions

## What the package does

Like other Debian service packages (PostgreSQL, OpenSSH...), installing it
**enables and starts** the `preload-ng` system service, and upgrading it
restarts the service.

- `/usr/bin/preload-ng`: the daemon and its UI. The binary upstream builds is
  called `cli`; it is installed under the name upstream's own installer uses.
- `/usr/lib/systemd/system/preload-ng.service`: upstream's hardened unit,
  with two changes: the binary path, and `CAP_SETUID CAP_SETGID` added to
  `AmbientCapabilities`. Upstream allows both in the bounding set for plugins
  that run as another user (`user =`), but leaves them out of the ambient
  set, so without the addition the daemon lacks `CAP_SETUID` and those plugins
  fail with EPERM. It runs with `Group=preload-ng`, a
  system group the package creates: add yourself to it
  (`sudo adduser $USER preload-ng`) to run `preload-ng top` against the
  service.
- `/var/lib/preload-ng/state.db`: what it has learned. Kept on remove, deleted
  on purge.
- `/etc/preload-ng/config.toml` (and `/etc/preload-ng/config.d/*.toml`):
  optional. Without one it runs with upstream's defaults; every setting is in
  `/usr/share/doc/preload-ng/examples/config.example.toml`. Apply changes with
  `sudo systemctl reload preload-ng`.
- `/usr/lib/systemd/user/preload-ng.service`: upstream's per-user unit,
  shipped but not enabled (`systemctl --user enable --now preload-ng`), for
  running it without root, with reduced visibility.

It `Conflicts:` with the archive's `preload` package: both do the same job,
and running two readahead daemons only doubles the work.

Older kernels are fine: preload-ng detects the fanotify and `cachestat(2)`
features it can use (Linux 5.19, 6.0 and 6.5 add some) and falls back without
them, so Jammy's 5.15 and Bookworm's 6.1 run it with reduced monitoring.

## Weekly snapshots

Upstream publishes no releases, tags or binaries, so this repository compiles
the daemon itself. Every Friday, `check-upstream.yml` looks at upstream's
`master` branch and, if it moved since the last release, dispatches
`release.yml` to build that commit. Nothing is released in a week without
upstream changes.

- **Version:** `<daemon version>.<YYYYMMDD>`, e.g. `0.4.0.20261204`: the
  version in upstream's `crates/cli/Cargo.toml` at that commit, then the build
  date. Each snapshot sorts above the previous one.
- **Release tag:** `<version>+<build>`, e.g. `0.4.0.20261204+1`. The release
  notes and `/usr/share/doc/preload-ng/changelog.Debian` name the upstream commit.
- **Build:** natively on GitHub's amd64 and arm64 runners, in Ubuntu 22.04
  (glibc 2.35) so the one binary runs on every suite, with the current stable
  Rust and upstream's `Cargo.lock`. Upstream's `.cargo/config.toml` compiles
  for the build machine's own CPU (`target-cpu=native`); the build overrides
  it with `target-cpu=generic`, so the package runs on any CPU of its
  architecture.
- **Gate:** upstream runs no CI on `master`, so the build runs upstream's own
  test suite first and a failing test stops the release. Two tests are
  skipped because they need a real host rather than a container (the
  `cachestat(2)` residency check, which Docker's seccomp profile blocks, and
  the kernel-thread count, which a container's PID namespace hides).

One package per architecture is built and shared by every suite
(`preload-ng_<version>-<build>~griffo_<arch>.deb`), plus one source package.

This is an unofficial community project to provide a package that's easy to
install on Debian. If you're looking for the preload-ng source code, see
[preload-ng](https://github.com/firelzrd/preload-ng).

## Install/Update

📖 **Step-by-step install guide:** [Debian](https://deb.griffo.io/install-latest-preload-ng-in-debian.html) · [Ubuntu](https://deb.griffo.io/install-latest-preload-ng-in-ubuntu.html)

### The Debian way

> ⚠️ **apt access requires a yearly subscription**
> ([deb.griffo.io](https://deb.griffo.io)). To use this tool for free, download
> the .deb from the [Releases](https://github.com/dariogriffo/preload-ng-debian/releases) page
> and install it manually (see below).

```sh
sudo install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://deb.griffo.io/EA0F721D231FDD3A0A17B9AC7808B4DD62C41256.asc | sudo gpg --dearmor --yes -o /etc/apt/keyrings/deb.griffo.io.gpg
echo "deb [signed-by=/etc/apt/keyrings/deb.griffo.io.gpg] https://deb.griffo.io/apt $(lsb_release -sc 2>/dev/null) main" | sudo tee /etc/apt/sources.list.d/deb.griffo.io.list
sudo apt update
sudo apt install -y preload-ng
```

Then check it is learning:

```sh
systemctl status preload-ng
sudo preload-ng top
```

### Manual Installation

1. Download the .deb package for your architecture from
   the [Releases](https://github.com/dariogriffo/preload-ng-debian/releases) page.
2. Install it with apt, so the dependencies are pulled in:

```sh
sudo apt install ./<filename>.deb
```
## Updating

To update to a new version, just follow any of the installation methods above. There's no need to uninstall the old version; it will be updated correctly.

## Building

The build is native: on an amd64 host it builds amd64, on an arm64 host arm64.
Without a commit, upstream's current `master` is built.

```sh
./build.sh <preload_ng_version> <build_version> <architecture> [upstream_commit]
# Example: ./build.sh 0.4.0.20261204 1 amd64 fde5832c1b89e7c2196322546c9d87236679e25b
```

## Roadmap

- [x] Produce a .deb package on GitHub Releases
- [x] Set up a debian mirror for easier updates
- [x] Multi-architecture support (amd64, arm64)
- [x] Weekly snapshots of upstream's master branch

## Disclaimer

- This repo is not open for issues related to preload-ng. This repo is only for _unofficial_ Debian packaging.
