# Security reports

Please keep suspected vulnerabilities private. Do not open a regular issue, public pull request or discussion, even if the repository is currently private.

## Contact the maintainer

Use GitHub’s **Report a vulnerability** option in the repository’s **Security** tab if it is available. Otherwise send Martin M a private message at [@devsec_ai on X](https://x.com/devsec_ai) asking for a private reporting channel. If direct messages are unavailable, use the contact options on [DevsecAI](https://devsecai.sh) to request one. Share sensitive details only after confirming the channel with the maintainer.

Include the affected version and build, relevant Omarchy or service configuration, expected protections, observed impact and a minimal reproduction using disposable test data. Give the maintainer time to investigate and coordinate a fix before disclosure.

Never send a real API key, stream key, private signing key, credential-store export, raw library, private music or full account log. Redact personal information from any evidence. Test only against your own isolated resources.

## If a credential may have leaked

Stop the affected stream or integration, revoke the credential at its provider, replace the stored entry in the app and review recent usage on the provider dashboard. Removing a local credential does not revoke it with the service.

## If a release looks wrong

Keep the current executable and stop automatic updates with `gen-tracks update disable`. Tell the maintainer the release tag, asset name, verification error and where you obtained it. Avoid running unverified downloads. The [release guide](docs/releases.md) describes verification and the signing trust boundary.

The current signed build on `main` is the primary target for fixes. Older development snapshots have no separate maintenance branch.
