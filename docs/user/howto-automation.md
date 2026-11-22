# How-to — automated, unattended installs

The **Automation** page drives `quickprovision`: a declarative profile
goes in, a verified ready-to-use VM comes out — the engine downloads
the image, installs unattended, provisions packages/services, runs
post-install checks over SSH, and seals a snapshot.

## Write a profile

Pick the OS and version, name the machine, and set CPUs/RAM/disk —
that alone is enough to run. The **Advanced options** disclosure adds:

- hostname, username, SSH timeout and snapshot name
- **Password** — never written to the profile file (see below)
- **SSH private key file** and **authorized SSH keys** (one per line)
- packages and services to install after first boot

## Credentials stay in your keyring

When a password is set the generated TOML contains only
`password_env = QUICKGUI_AUTOMATION_PASSWORD` — an indirection, not
the secret. The password itself is stored in your session keyring
(via `secret-tool` → GNOME Keyring/KWallet), injected into the engine's
environment when the run starts, and cleared when the run seals.

- A stored password survives an interrupted run: **resume** looks it
  up again by profile slug.
- Without `secret-tool` or with a locked keyring the run still works —
  the password travels in-process, it just won't persist for resume.
- Key-only SSH remains the recommended default: no password, no
  `allow_pw_auth`.

## Check the plan before you run

**Preview plan** resolves the profile without downloading anything.
The card shows the provider the engine picked, the steps it will run,
and plainly states:

- **Fully unattended** — no interaction needed until the VM is sealed.
- **Requires interaction** — the run stops at the graphical installer
  (macOS-style visual installs).

Warnings flag problems before they cost you an install:

- unknown architecture or an amd64-only provider requested on arm64
- a `password_env` variable that resolves empty
- a password with no SSH key (possible lockout if the guest ends up
  key-only)

## During and after the run

The run card tracks every step with its event log; the Activity page
records the result. Cancel flags the journal so the engine aborts at
the next step boundary. A successful run leaves `<name>/` with the
disk and `<name>.conf` in the working directory, plus the snapshot you
named.
