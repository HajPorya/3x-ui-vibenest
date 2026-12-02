# Sanaei 3X-UI — VibeNest (control-plane deployment)

This repository builds the official [Sanaei 3X-UI](https://github.com/MHSanaei/3x-ui) source as a Docker image. The intended VibeNest use is the **web administration/control plane only**; see the platform-use restriction below.

## Upstream source and build baseline

- Source is pinned to the immutable upstream commit [b2d7a9bb08d04d158a6d6bbe5e2dafd88f23fe85](https://github.com/MHSanaei/3x-ui/commit/b2d7a9bb08d04d158a6d6bbe5e2dafd88f23fe85). It is based on the v3.12.0 release and includes the subsequent upstream fix for an Xray-restart deadlock and bounded panel reload.
- Frontend: Node 26 and npm 11 or newer, enforced by <code>npm ci --engine-strict</code>.
- Backend: upstream <code>go.mod</code> requires Go 1.27.4. The <code>golang:1.27-alpine</code> image resolved to Go 1.27.4 in the previous CI build.
- The builder uses <code>go build .</code> to compile the entire main package. The pinned upstream revision adds <code>panel_restart.go</code>, which defines symbols referenced by <code>main.go</code>; compiling only <code>main.go</code> fails with undefined symbols.
- Runtime/build base: Alpine 3.22.
- CI builds <code>linux/amd64</code> and <code>linux/arm64</code> without publishing an image.
- The source revision is pinned, but upstream <code>DockerInit.sh</code> still downloads Xray, the latest <code>mtg-multi</code> release, and routing-rule data at build time. The full image is therefore not guaranteed to be bit-for-bit reproducible.

The source pin is intentionally not a floating <code>main</code> tag. Review upstream release notes and CI before changing <code>UPSTREAM_REF</code>.

## VibeNest scope and acceptable use

VibeNest's [Terms of Service](https://www.vibenest.net/terms) prohibit running **public open proxies, VPN exits, or Tor relays**. Use this deployment only as the web administration/control plane on VibeNest. Do not create or enable proxy/VPN exit listeners on this VibeNest service. Keep any data-plane nodes on infrastructure whose provider explicitly permits that workload; this panel can be used to administer remote nodes where permitted.

## Deploy on VibeNest

1. Import this repository and deploy it using its Dockerfile.
2. The default container port is **8080**. The entrypoint maps VibeNest's <code>PORT</code> to upstream's <code>XUI_PORT</code>; an explicitly configured <code>XUI_PORT</code> takes precedence. The value is validated as an integer from 1 to 65535.
3. If VibeNest asks for a target/container port, use the same value as <code>PORT</code> (8080 by default).
4. Upstream's panel web listener defaults to all interfaces, which is required for the platform route. Do not bind the panel to <code>127.0.0.1</code>.
5. Attach persistent storage at **<code>/etc/x-ui</code> before the first launch**.
6. VibeNest terminates HTTPS at its reverse proxy. The image sets <code>XUI_SKIP_HSTS=true</code>; use the HTTPS public URL and never expose the panel over plain HTTP.
7. Upstream's initial web base path defaults to <code>/</code>. A long random base path is recommended for a public admin panel. If you change it with <code>XUI_INIT_WEB_BASE_PATH</code>, make sure VibeNest's public route health check can probe that path; the Docker health check below only tests the local TCP listener.

The Docker health check verifies that the configured panel port accepts TCP connections. It does not prove that the public route, authentication page, HTTPS, or custom base path is working. VibeNest's public URL check and a manual browser smoke test are still required.

## Storage and database

- **Required persistent path:** <code>/etc/x-ui</code>. The default SQLite database is <code>/etc/x-ui/x-ui.db</code>; inbounds, clients, and panel settings are stored in the database. Without persistent storage, a container replacement can lose panel state.
- **VibeNest managed PostgreSQL:** when <code>DATABASE_URL</code> is present and <code>XUI_DB_DSN</code> is not set, the entrypoint maps it to <code>XUI_DB_DSN</code> and selects PostgreSQL unless <code>XUI_DB_TYPE</code> was explicitly set. You can also configure <code>XUI_DB_TYPE=postgres</code> and <code>XUI_DB_DSN</code> directly. Keep the database URL in VibeNest's encrypted environment settings, not in Git.
- SQLite remains the default when no PostgreSQL DSN is supplied.
- **Switching an existing deployment:** attaching PostgreSQL does not migrate an existing SQLite database. Back up first and follow the [upstream SQLite-to-PostgreSQL migration guide](https://docs.sanaei.dev/docs/reference/database/) before switching a deployment that already contains clients or settings.
- **Certificate persistence (optional):** if you use 3X-UI's own ACME/certificate management instead of VibeNest TLS, persist <code>/root/cert</code> and <code>/root/.acme.sh</code> as well. VibeNest HTTPS termination does not require the panel's own certificate workflow.
- Back up the database/volume regularly and test a restore before relying on it.

## Reverse-proxy and security notes

- Upstream's <code>trustedProxyCIDRs</code> default trusts loopback only. If you need the panel to use VibeNest's forwarded client IP, host, or scheme when generating logs/links, obtain the platform proxy CIDRs from VibeNest documentation/support and configure only those ranges. Do **not** trust <code>0.0.0.0/0</code> or <code>::/0</code>. The platform proxy CIDRs were not available in the public material reviewed for this repository.
- Node API bearer tokens and the stored PIA token are plaintext at rest by default upstream. For a new deployment, consider enabling token encryption with <code>NODE_TOKEN_ENCRYPTION=required</code> and a 32-byte base64 key in VibeNest's secret environment settings as <code>XUI_NODE_TOKEN_KEY</code>. Generate the key outside the repository with <code>openssl rand -base64 32</code>, back it up securely, and never commit it. Losing the key can make encrypted token data unreadable. The environment-key mode uses a fixed key ID and is not suitable for key rotation; use the upstream persistent key-file/keyring method if rotation is required. For an existing database, follow the upstream migration/encryption steps before switching to <code>required</code>.
- <code>XUI_ENABLE_FAIL2BAN=false</code> by default because managed app platforms may not grant the required network capabilities. This means Fail2ban-based IP-limit enforcement is not active; do not assume it is protecting the panel.
- The container uses the upstream entrypoint as root. Do not add privileged mode or network capabilities unless VibeNest explicitly supports them and there is a reviewed need.
- Read the first-start logs, set a strong unique panel password, use a long random web base path where the platform health check permits it, and enable two-factor authentication.
- Never commit passwords, database URLs, API tokens, encryption keys, certificates, private keys, or user databases.

## Files

- <code>Dockerfile</code> — pinned upstream multi-stage build, VibeNest port bridge, reverse-proxy HSTS setting, persistent volume, and TCP health check.
- <code>vibenest-entrypoint.sh</code> — validates <code>PORT</code>/<code>XUI_PORT</code> and maps managed <code>DATABASE_URL</code> to upstream database variables without logging the DSN.
- <code>tests/test-vibenest-entrypoint.sh</code> — regression tests for port and database environment mapping.
- <code>.github/workflows/docker-build.yml</code> — shell tests and no-push multi-architecture build validation.

## References

- [VibeNest deployment platform](https://www.vibenest.net/)
- [VibeNest Terms of Service](https://www.vibenest.net/terms)
- [Sanaei 3X-UI upstream release v3.12.0](https://github.com/MHSanaei/3x-ui/releases/tag/v3.12.0)
- [Pinned upstream fix commit](https://github.com/MHSanaei/3x-ui/commit/b2d7a9bb08d04d158a6d6bbe5e2dafd88f23fe85)
- [Upstream environment-variable reference](https://docs.sanaei.dev/docs/reference/env-vars)
- [Upstream panel settings](https://docs.sanaei.dev/docs/config/panel/)
- [Upstream database guide](https://docs.sanaei.dev/docs/reference/database)
