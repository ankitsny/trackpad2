# Security policy

Trackpad2 asks for wide access to your Mac. It needs Control permission for all apps, and optionally Screen Recording and Automation. It also runs a small local web server. Please report any security problem privately.

## Supported versions

Only the latest release gets security fixes. Trackpad2 updates itself, so please check that you are on the newest version from [Releases](https://github.com/ankitsny/trackpad2/releases/latest) before you report.

## Reporting a vulnerability

Do **not** open a public issue. Instead:

1. Open the repo's [Security tab](https://github.com/ankitsny/trackpad2/security).
2. Click **Report a vulnerability**.
3. Describe the problem, the steps to reproduce it, your macOS version and your Trackpad2 version.

The report stays private between you and the maintainer. You'll get an answer within 7 days. Once a fix is released, the advisory is published, with credit to you if you want it.

## In scope

- **The website bridge.** This is a local HTTP server on `127.0.0.1:47821`. It should only accept requests from `https://ankitsny.github.io`, and only make the trackpad click or pause the trigger key. A report could show that another website, another app or another user can reach it, or that it can do anything more.
- **Permissions.** For example, a way for another app to use Trackpad2's Control, Screen Recording or Automation access.
- **The updater.** For example, a way to make Trackpad2 install a build that was not signed with the project's certificate.
- **The release pipeline.** For example, a way for the signing key or a GitHub token to leak from the [release workflow](.github/workflows/release.yml).

## Out of scope

- Problems that need someone who is already an administrator on your Mac, or who already has the same permissions as Trackpad2.
- Trackpad2 builds that did not come from this repo's Releases page.
- Trackpad2 uses Apple's private MultitouchSupport framework. Problems in that framework itself belong with Apple.
