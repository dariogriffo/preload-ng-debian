<div align="center">

# preload-ng

**An adaptive readahead daemon: it learns which programs you use and loads them into memory before you launch them.**

![GitHub License](https://img.shields.io/github/license/firelzrd/preload-ng)

</div>

## About

preload-ng watches which programs run, predicts which ones will be launched
next and reads their binaries and shared libraries into the page cache ahead
of time, so they start faster. It is a fork of preload-rs, the Rust rewrite of
the classic preload.

## The service

The package enables and starts the `preload-ng` system service on install.

```sh
systemctl status preload-ng          # is it running?
sudo preload-ng top                  # what it learned, hit rates, predictions
sudo adduser $USER preload-ng        # then log in again: top without sudo
```

- What it learns is kept in `/var/lib/preload-ng/state.db` (deleted on purge).
- Settings are optional: create `/etc/preload-ng/config.toml` from
  `/usr/share/doc/preload-ng/examples/config.example.toml`, then
  `sudo systemctl reload preload-ng`.
- A per-user unit is shipped but not enabled:
  `systemctl --user enable --now preload-ng`.

Upstream has no releases yet: this package is a weekly snapshot of its master
branch. `/usr/share/doc/preload-ng/changelog.Debian` names the commit it was
built from.

**[Read the documentation](https://github.com/firelzrd/preload-ng#readme)**
