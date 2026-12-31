# APEX Playground

Get a local Oracle APEX development instance running in minutes with [Podman](https://podman.io/) and [APC](https://github.com/ogobrecht/apc). The playground starts Oracle AI Database Free and Oracle REST Data Services (ORDS) and creates an APEX workspace ready for App Builder.

> [!WARNING]
> **Use APEX Playground only for local development. Never deploy it to production.**
>
> The project stores default credentials in plaintext in [`apc.toml`](apc.toml). Keep it on a trusted machine and network.

## Quickstart

### 1. Install Podman and APC

Install Git and [Podman for your operating system](https://podman.io/getting-started/installation). On macOS and Windows, run `podman machine init` once if you don't already have a machine. Run `podman machine start` whenever the machine is stopped.

```sh
podman machine init
podman machine start
```

Install APC with Homebrew on macOS or Linux.

```sh
brew install ogobrecht/tap/apc
```

Or install with npm on macOS, Linux, or Windows using Node.js 22 or later. Keep npm optional dependencies enabled.

```sh
npm install -g @ogobrecht/apc
```

If you prefer to build from source, clone [the APC repository](https://github.com/ogobrecht/apc) and run `go install ./cmd/apc` from that checkout with Go 1.26 or later. APC's native Windows workflows are still awaiting manual verification.

### 2. Start the playground

```sh
git clone https://github.com/ogobrecht/apc-apex-playground.git
cd apc-apex-playground
apc start
```

The first run downloads the container images and APEX, generates local HTTPS certificates, and initializes the database and workspace. Downloads and database setup can take several minutes. Follow the database log until you see `DONE: APEX POST INSTALL`. Press Ctrl+C to stop following the log.

```sh
apc logs -f db
```

### 3. Trust the local HTTPS certificate

Import the generated public certificate `certificates/root-ca.crt` on the machine where you use your browser. Run the command for your OS from the playground directory.

**macOS**

```sh
/usr/bin/security add-trusted-cert -r trustRoot -p ssl -k "$HOME/Library/Keychains/login.keychain-db" certificates/root-ca.crt
```

**Windows (PowerShell)**

```powershell
certutil.exe -user -addstore Root ".\certificates\root-ca.crt"
```

**Linux**

In Firefox, open **Settings → Privacy & Security → View Certificates → Authorities → Import**, select `certificates/root-ca.crt`, and trust it to identify websites. For Chrome, Edge, or help with certificate trust, see [APC's local HTTPS guide](https://github.com/ogobrecht/apc/blob/main/docs/certificate-trust.md).

Restart your browser after importing the certificate. Keep `certificates/root-ca.key` private.

### 4. Sign in to APEX

Open [APEX App Builder](https://localhost:8443/ords/apex) and enter these defaults.

| Field | Value |
| --- | --- |
| Workspace | `playground` |
| Username | `playground` |
| Password | `apex` |

For instance settings, open [APEX Administration Services](https://localhost:8443/ords/apex_admin) and sign in as `admin` with password `apex`.

## Test email with MailDev

The playground includes MailDev, and APEX is preconfigured to send email through it. Send an email from your APEX app, then open the [MailDev web inbox](http://localhost:1080) to view it.

## Single sign-on with Dex and GLAuth

The playground includes Dex as an OpenID Connect (OIDC) provider for testing single sign-on. Dex authenticates users against GLAuth, an LDAP directory preloaded with users and groups from the APEX **HR Data** sample data set. See the [Dex discovery document](https://localhost:1082/dex/.well-known/openid-configuration) for its OIDC endpoints.

A sample APEX app that demonstrates signing in with Dex is planned.

## Day-to-day commands

| Command | What it does |
| --- | --- |
| `apc start` | Start or resume the playground. |
| `apc stop` | Stop the playground and keep your database and apps. |
| `apc logs -f db ords` | Follow database and ORDS logs. |
| `apc sql` | Open SQLcl as the `PLAYGROUND` database user. |
| `apc user-create myapp` | Create a database schema and APEX workspace named `MYAPP` and enable REST for the schema. |

Define your own custom commands by adding `[[commands]]` entries to [`apc.toml`](apc.toml). Run them with `apc <command-name>`.
