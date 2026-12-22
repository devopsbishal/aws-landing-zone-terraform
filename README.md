# aws-landing-zone-terraform

A multi-account AWS landing zone in plain Terraform, built on raw AWS Organizations rather than Control Tower,
with an EKS platform on top.

**Status: in progress.** Each layer is added only after I can defend every decision in it. What's here is
what I've reviewed and can explain line by line, not everything that was built.

## Conventions

- Resource names use the `lz-` prefix. Account IDs in code and docs are placeholders (`111111111111`).
- Each leaf directory under `accounts/` is exactly one Terraform state.

## Contributing to this clone

Enable the sanitization hook once per clone. It blocks real account IDs, org IDs, emails and secrets:

```sh
git config core.hooksPath .githooks
```
