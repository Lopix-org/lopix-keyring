# Lopix Keyring

Lopix Keyring lets Linux applications save and retrieve passwords through
the freedesktop [Secret Service](https://specifications.freedesktop.org/secret-service/latest/).
Lopix Desktop starts the service and provides the prompts and settings.

**Experimental.** Try it in a disposable account with made-up credentials.
Applications on the same user bus can read unlocked items. Keep real
passwords in your existing password manager.

It is the package `lopix-keyring`, which comes with Lopix Desktop on every
supported distribution except Ubuntu 24.04, whose OpenSSL is too old. The
optional `lopix-keyring-login` unlocks it at sign-in on Arch Linux, CachyOS and
Debian 13.

**Using Lopix Desktop?** The [Keyring guide](docs/guide.md) covers first
setup, locking, sign-in and what to do if you forget the passphrase.

## Build from source

Use x86-64 Linux, GNU Make, Git, tar, sed and FicshScript 26.3.4.2 with its
matching standard library. The service needs glibc, libsystemd, a user
D-Bus and OpenSSL 3.2 or newer. See [manifest.toml](manifest.toml) for the
runtime and test dependencies.

From this checkout, point Make at the compiler and a local copy of
`lopix-libs` containing the [required revision](dependencies.lock).
Make reads that revision directly from Git.

```sh
export FICSH_ROOT=/path/to/FicshScript
export LOPIX_LIBS_REPO=/path/to/lopix-libs
make daemon CRYPTO_ABI=3
```

This builds `build/crypto3-fast/lopix-keyring` for `libcrypto.so.3`. Use
`CRYPTO_ABI=4` for `libcrypto.so.4`. The executable expects a connection
from Lopix Session. Use the desktop packages for a graphical trial.

## Test without installing

Run the following as a regular user. The tests need Bubblewrap, GNU
`timeout`, `readelf`, D-Bus tools, Linux-PAM, libsecret and `secret-tool`.

```sh
make test CRYPTO_ABI=3
```

The suite uses disposable storage and isolated sessions. For a smaller
check, use `make vault` for storage or `make login-test` for simulated
sign-ins. Pass the same `CRYPTO_ABI` setting you used for the build.

**Guest tests only.** The separate scripts under `tests/sddm/` and
`tests/greetd/` change packages, accounts or login settings. They are
outside `make test`. Never run them on your workstation or install test
binaries as login modules.

## License

Copyright © 2026 Gavin X. The [MIT license](LICENSE) covers the original
code and documentation. See [NOTICE](NOTICE) for branding and third-party
terms.
