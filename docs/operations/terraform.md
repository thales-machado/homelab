# Terraform

Four projects live in `terraform/`: `healthchecks` (the Healthchecks checks the
DAGs ping), `cloudflare` (DNS, redirects, the R2 backup bucket, the cluster's
OIDC issuer), `azure` (the OpenBao unseal key, its identity and the cost budget,
`docs/operations/azure.md`) and `openbao` (mounts, auth methods, policies, MFA;
`docs/services/openbao/README.md`). State is in Cloudflare R2.

## Always through `tf`, on zangetsu

Never run `terraform` directly. Run the `tf` shell function from
`scripts/shell/homelab-functions.sh`, which `~/.bashrc` sources on every host:

```bash
ssh keydrop@192.168.15.214          # zangetsu
tf healthchecks plan
tf healthchecks apply
tf healthchecks output -json ping_urls
```

`tf <project> <args>` runs `hashicorp/terraform` in a throwaway container and:

- reads the secrets from the host's `.env` (`$HOMELAB_ENV`), and passes each
  project only its own credential (`HEALTHCHECKS_API_KEY`, `CF_API_TOKEN`, the
  Azure service principal and its certificate, mounted read-only, or a
  short-lived `OPENBAO_TF_TOKEN` a human adds for the run);
- builds the R2 backend endpoint from `CF_ACCOUNT_ID`, so the account id stays
  out of git, and passes the R2 keys;
- joins `cloudflare-net`, so the provider reaches services that are only on
  the Docker network (Healthchecks at `healthchecks:8000`).

zangetsu is the host where this is known to work, because Healthchecks runs
there.

The Cloudflare token (`CF_API_TOKEN`, one for the whole homelab) needs, on top
of the tunnel and DNS permissions DockFlare and cfgate use: Zone Single
Redirect edit, Zone WAF edit, Zone Settings edit, Workers Scripts edit (OIDC
issuer), Workers R2 Storage edit and Account API Tokens edit (`r2-backup.tf`).

## Plan first, apply only what you meant

Read the plan before every apply. Apply only when the plan contains exactly the
intended change; anything else (an unexpected update, a replacement, a destroy)
stops the work until someone looks at it. A check renamed in place keeps its
id and history; a replaced check gets a new id and breaks every DAG that pings
the old one.

## Running it without a terminal (agents, scripts)

- `tf` is a function, so it only exists in an interactive bash:
  `bash -ic "tf healthchecks plan"`.
- It runs `docker run -it`, which needs a TTY: use `ssh -t`.
- `apply` asks for `yes`. Non-interactive runs use `apply -auto-approve`, and
  only after a `plan` whose output was checked in the same session.

```bash
ssh -t keydrop@192.168.15.214 'bash -ic "tf healthchecks plan"'
```

## Wiring a new Healthchecks check

1. Add the `healthchecksio_check` resource and its line in the `ping_urls`
   output in `terraform/healthchecks/checks.tf`.
2. `tf healthchecks plan`, then `apply`: the check id only exists after this.
3. Read the id with `tf healthchecks output -json ping_urls`.
4. Put it in the DAG's ping URL (`http://healthchecks:8000/ping/<id>` on
   zangetsu, `http://192.168.15.214:8000/ping/<id>` from urahara), then commit.
   Push the DAG only after the apply, or its first run pings an id that does
   not exist.

## File layout

**Every Terraform `data` block lives in `data.tf`, every `locals` in
`locals.tf`, every `variable` in `variables.tf` and every `output` in
`outputs.tf`**, one of each per module, whatever else the module has.
Resources are grouped by subject in their own files.

**No heredoc (`<<EOT`) in a resource.** Text that is code or a document of its
own (a policy, an expression, a script) goes in a file under the module
(`policies/`, `oidc/`...) and is read with `file()` or `templatefile()` in
`locals.tf`; the resource references the local.

**No single-line object or map with attributes.** `{ a = 1, b = 2 }` is written
one attribute per line, inside a resource, a list or `locals.tf` alike; this
includes a one-attribute object such as `options = { version = "2" }`. Then run
`terraform fmt` (CI runs `fmt -check`), which aligns the `=`.
