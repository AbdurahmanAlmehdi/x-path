# ADR 0020: A trusted proxy tells the sign-in limiter which browser is which

- **Status:** Accepted
- **Date:** 2026-12-13
- **Phase:** Phase A1 of the launch readiness and hosted mode plan (amends ADR 0018, D15)

## Context

`POST /api/v1/session` stops taking sign-in codes from an address after 20 wrong ones in 10
minutes, and from everyone after 200. The address is the connection's: ADR 0018 (D15) says
`X-Forwarded-*` is never trusted.

A browser can only sign in to an engine on another machine through an HTTPS proxy, so on every
server that serves the dashboard, every browser's connection comes from the proxy. They all share
one bucket, and 20 wrong codes from one person (or from anyone who can reach the sign-in page)
lock every person out for 10 minutes. The web dashboard review (FINDING-15) raised it.

## Decision

**`xpd serve --trusted-proxy <ranges>`** (or `XPATH_TRUSTED_PROXY`) names the proxies in front of
the engine: addresses or CIDR ranges, IPv4 or IPv6, separated by commas or spaces. An IPv4 address
mapped into IPv6 matches as the IPv4 address. The default is none, which keeps today's behaviour.
A value that is not an address or a range stops `xpd serve` with a usage error (exit 64).

**Only the sign-in limiter reads `X-Forwarded-For`.** When a connection comes from a trusted
proxy, the limiter counts the rightmost address of `X-Forwarded-For` that is not itself a trusted
proxy. A proxy appends the address it saw, so anything a client wrote into the header sits to the
left of it and is never read. A missing or unreadable header counts as the proxy. The global
limit (200 wrong codes from everyone in 10 minutes) stays.

Origins (D15), session cookies, the loopback check that refuses sign-in over plain HTTP from
another machine, CSRF and every other check keep reading the connection, never the header.

## Consequences

- **Amends ADR 0018, D15** "`X-Forwarded-*` is never trusted": it is trusted for one thing,
  telling browsers apart for the sign-in limiter, and only from the proxies the operator names.
- An operator who names a range that holds clients, not only proxies, lets those clients choose
  their own bucket, so for them only the global limit holds. A code still has 80 random bits,
  so guessing one stays out of reach either way.
- Hosted engines (Part B of the plan) are started with their edge proxy as the trusted proxy.
