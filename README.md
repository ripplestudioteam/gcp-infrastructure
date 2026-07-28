# bookings-api — GCP infrastructure

> **This is a demonstration build.** It was written to illustrate an engineering
> approach to running a small service on Google Cloud with Terraform. It uses
> public container images and synthetic configuration only, provisions no real
> data, and is **not client work** and does not represent a real deployment. The
> service it targets is the sample [bookings-api](https://github.com/ripplestudioteam/bookings-api).

Terraform for a single containerised service — [bookings-api](https://github.com/ripplestudioteam/bookings-api) —
on Cloud Run, backed by a private Cloud SQL for PostgreSQL instance, with
secrets generated into Secret Manager and images served from Artifact Registry.
Two environments (`dev`, `prod`) are driven from the **same** module wiring and
differ only in variable values.

The structure and the reasoning are the point of this repository. The
[design decisions](#design-decisions) section explains *why* each non-obvious
choice was made, including the tradeoffs it accepts.

## Architecture

```
                          Internet
                             │
                             ▼  HTTPS (public ingress)
                 ┌───────────────────────────┐
                 │   Cloud Run  (bookings-api)│
                 │   • dedicated service acct │
                 │   • DATABASE_URL, SECRET_  │◀── Secret Manager
                 │     KEY injected at start  │      (generated, never seen)
                 │   • image pulled from ───────── Artifact Registry (Docker)
                 └────────────┬──────────────┘        keep N recent / purge
                              │                        untagged after 7 days
                              │ unix socket
                              │ /cloudsql/<connection_name>
                              ▼
        ┌─────────────────────────────────────────────┐
        │ VPC (custom mode)                            │
        │                                              │
        │   Private Services Access peering            │
        │   (servicenetworking.googleapis.com)         │
        │                    │                         │
        │                    ▼                         │
        │        Cloud SQL for PostgreSQL              │
        │        • private IP only (ipv4_enabled=false)│
        │        • not reachable from the internet     │
        └─────────────────────────────────────────────┘

  CI/CD:  GitHub Actions ── Workload Identity Federation ──▶ GCP
          (no service-account JSON keys anywhere)
```

Nothing except Cloud Run's public ingress is reachable from the internet. Cloud
Run reaches the database over the **mounted Cloud SQL unix socket**, not over the
VPC, so no serverless VPC connector is required and the database keeps no public
IP.

## Repository layout

```
modules/
  networking/   VPC, subnet, Private Services Access peering, optional connector
  database/     Cloud SQL instance, database, user, generated password,
                assembled DATABASE_URL secret
  cloud_run/    service, dedicated service account, secret injection, probes,
                optional Cloud SQL mount
environments/
  dev/          scale to zero, db-f1-micro, zonal, no backups, unprotected
  prod/         one warm instance, regional HA, PITR, deletion protection
.github/workflows/terraform.yml   validate / lint / plan / gated apply
```

`environments/dev` and `environments/prod` share `main.tf`, `variables.tf`,
`versions.tf` and `outputs.tf` verbatim. The only per-environment files are
`backend.tf` (state prefix) and `terraform.tfvars` (values). If prod ever needs
a resource dev does not have, the correct fix is a **new module variable**, not
a forked root.

## Bootstrap

Remote state is stored in a GCS bucket. That bucket is created **by hand, once**,
before the first `terraform init` — Terraform cannot create the bucket that holds
its own state without a chicken-and-egg problem, so it is a deliberate manual
step:

```bash
# Create the state bucket. Versioning is REQUIRED, not optional.
gcloud storage buckets create gs://YOUR_STATE_BUCKET \
  --project=YOUR_PROJECT \
  --location=us-central1 \
  --uniform-bucket-level-access

# Turn on object versioning.
gcloud storage buckets update gs://YOUR_STATE_BUCKET --versioning
```

**Why versioning matters:** this stack writes generated passwords and the
assembled `DATABASE_URL` into state in plaintext (see the secrets decision
below). A corrupted or accidentally-truncated state file with no history is an
unrecoverable outage. With versioning on, every state write is a new object
generation you can roll back to. The bucket must also be **private** — default
bucket permissions with uniform bucket-level access keep it so; do not add public
members.

Then, per environment:

```bash
cd environments/dev
cp terraform.tfvars.example terraform.tfvars   # then edit the values
terraform init -backend-config="bucket=YOUR_STATE_BUCKET"
terraform plan
terraform apply
```

### Getting the repository onto GitHub

The first push cannot be automated by a GitHub Action: a workflow only runs once
its repository already exists on GitHub, so the initial upload has to come from a
machine that holds GitHub credentials. `scripts/bootstrap-github.sh` does that
once (it uses the `gh` CLI's auth, sets the required commit identity, creates the
repo if needed, and pushes):

```bash
./scripts/bootstrap-github.sh
```

Everything after that first push — including committing formatting fixes back to
branches — is handled automatically by the workflows below.

## Design decisions

**Cloud SQL has no public IP; Cloud Run reaches it over a unix socket.**
The instance is created with `ipv4_enabled = false`, so it has a private IP only
and is not reachable from the internet. Cloud Run mounts the instance and exposes
its socket inside the container at `/cloudsql/<connection_name>`; the app connects
to that socket rather than over TCP. Because that path does not traverse the VPC,
**no serverless VPC connector is needed**. The private IP is drawn from the
Private Services Access peering, and that peering **must exist before the
instance** — so the environment declares `depends_on = [module.networking]` on the
database module. The instance's `private_network` reference alone would only order
it after the VPC, not after the peering, which is why the explicit module
dependency is there.

**`SECRET_KEY` and the database password are generated and never seen by a
human.** Both come from `random_password` and are written straight into Secret
Manager; the Cloud Run service reads them from there at revision start. No
operator ever handles the plaintext. The honest tradeoff: **these values do land
in Terraform state**, because Terraform generated them. That is precisely why the
state bucket must be private and versioned — the state file is itself a secret.

**The Cloud Run image is in `lifecycle.ignore_changes`.** Continuous delivery
updates the running image on every deploy. If Terraform also managed the image,
each `apply` would revert the service back to whatever image the last apply
pinned, fighting the pipeline. Ignoring the attribute hands image management to
CD. **Named tradeoff:** `terraform plan` no longer tells you which image is
actually live — you have to ask Cloud Run (`gcloud run services describe`).

**One service account per service, created inside the module.** The runtime
identity is scoped to the service, so every IAM grant stays narrow: a
`secretAccessor` binding per injected secret and `cloudsql.client` only when a
database is actually attached. The service can reach exactly the secrets and the
database it is given, nothing else.

**`disable_on_destroy = false` on project services.** Destroying this stack must
not disable a shared API (`run`, `sqladmin`, `secretmanager`, …) that another
workload in the same project depends on. The APIs stay enabled after a destroy.

**Artifact Registry cleanup policies.** The registry keeps the N most recent
image versions and deletes untagged images after 7 days, so image storage does
not grow without bound while recent rollback targets remain available.

## CI/CD

`.github/workflows/terraform.yml` runs on every pull request and on merges to
`main`:

- **validate** — a matrix over every module and environment running
  `fmt -check`, `init -backend=false`, and `validate`.
- **tflint** — the Google ruleset (`--recursive`), which catches
  provider-specific mistakes `validate` does not.
- **plan** — on pull requests, plans both environments and posts each plan as a
  PR comment (updated in place on re-runs).
- **apply-dev** — runs automatically when a change merges to `main`.
- **apply-prod** — runs only after dev succeeds **and** a human approves the
  `production` GitHub Environment, which is configured with a required reviewer.

A second workflow, `auto-format.yml`, runs `terraform fmt` on every pull request
and, when it changes anything, **commits and pushes the formatting fix back to
the branch automatically** — authored as `Ripple Studio`, not the default
`github-actions[bot]`. Write access is scoped to that workflow alone; the
validate/plan/apply pipeline stays read-only. Because commits pushed with the
built-in `GITHUB_TOKEN` do not re-trigger workflows, the auto-commit cannot loop.
It is limited to pull requests from branches within this repository, since a
fork's token is read-only and cannot push here.

### Workload Identity Federation

The pipeline authenticates to GCP with **Workload Identity Federation** — GitHub
mints a short-lived OIDC token that GCP exchanges for a service-account
credential. There are **no service-account JSON keys** anywhere in the repo or
in GitHub secrets.

```bash
PROJECT_NUMBER=$(gcloud projects describe YOUR_PROJECT --format='value(projectNumber)')

# 1. A pool to hold external identities.
gcloud iam workload-identity-pools create github \
  --project=YOUR_PROJECT --location=global \
  --display-name="GitHub Actions"

# 2. An OIDC provider for GitHub, PINNED to this repository.
gcloud iam workload-identity-pools providers create-oidc github \
  --project=YOUR_PROJECT --location=global \
  --workload-identity-pool=github \
  --display-name="GitHub OIDC" \
  --issuer-uri="https://token.actions.githubusercontent.com" \
  --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository" \
  --attribute-condition="assertion.repository == 'ripplestudioteam/gcp-infrastructure'"

# 3. Let ONLY this repository impersonate the deployer service account.
gcloud iam service-accounts add-iam-policy-binding DEPLOYER_SA_EMAIL \
  --project=YOUR_PROJECT \
  --role=roles/iam.workloadIdentityUser \
  --member="principalSet://iam.googleapis.com/projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/github/attribute.repository/ripplestudioteam/gcp-infrastructure"
```

**The `--attribute-condition` is load-bearing, not decoration.** It restricts the
provider to tokens whose `repository` claim is exactly this repo. **Without that
condition, any GitHub repository anywhere — including a fork or an attacker's repo —
could present a valid GitHub OIDC token and impersonate the deployer service
account**, gaining whatever permissions it holds. The condition is what turns
"any GitHub Actions run" into "a run in *this* repository."

### Deploy on push

Once the setup below is in place, deployment is automatic: a push to `main`
runs `apply-dev` with no gate, then `apply-prod`, which pauses for a required
reviewer to approve the `production` GitHub Environment before it applies. Dev is
continuous; prod is one click away but never unattended.

The cloud jobs (plan and both applies) are gated on `WIF_PROVIDER` being set —
the marker that this configuration exists. Until you set the variables below,
those jobs **skip cleanly** rather than fail, so lint and validate stay green on
a fresh clone and deployment activates automatically the moment the variables are
present. (If you push before configuring, that is why the deploy jobs show as
skipped, not red.)

The pipeline needs no committed variable values. Terraform inputs are supplied at
run time as `TF_VAR_*` from **per-environment GitHub Variables**, so no project id
or sizing lives in the repository. Universal names (VPC, instance, service
account, secret ids) and the placeholder image come from variable defaults; only
the per-environment differentiators below are set in GitHub.

The workflow expects these GitHub **repository variables** (all are resource
identifiers or non-secret config, not credentials — set under Settings → Secrets
and variables → Actions → Variables):

| Name | Example / values | Used by |
|---|---|---|
| `WIF_PROVIDER` | `projects/123456789/locations/global/workloadIdentityPools/github/providers/github` | all cloud jobs |
| `TF_STATE_BUCKET` | `your-tf-state-bucket` | all cloud jobs |
| `DEV_DEPLOYER_SA` / `PROD_DEPLOYER_SA` | `...@YOUR_PROJECT.iam.gserviceaccount.com` | auth |
| `DEV_PROJECT_ID` / `PROD_PROJECT_ID` | `your-dev-project` / `your-prod-project` | `project_id` |
| `DEV_DB_TIER` / `PROD_DB_TIER` | `db-f1-micro` / `db-custom-1-3840` | `db_tier` |
| `DEV_DB_AVAILABILITY_TYPE` / `PROD_DB_AVAILABILITY_TYPE` | `ZONAL` / `REGIONAL` | `db_availability_type` |
| `DEV_DB_DELETION_PROTECTION` / `PROD_DB_DELETION_PROTECTION` | `false` / `true` | `db_deletion_protection` |
| `DEV_DB_BACKUP_ENABLED` / `PROD_DB_BACKUP_ENABLED` | `false` / `true` | `db_backup_enabled` |
| `DEV_DB_PITR` / `PROD_DB_PITR` | `false` / `true` | `db_point_in_time_recovery_enabled` |
| `DEV_RUN_MIN_INSTANCES` / `PROD_RUN_MIN_INSTANCES` | `0` / `1` | `run_min_instances` |

These `DEV_*/PROD_*` pairs are exactly the values that distinguish the two
`terraform.tfvars.example` files — dev/prod still differ only in variable values,
now sourced from GitHub instead of a local file. The `production` Environment is
used only for its required-reviewer gate; it needs no variables of its own.

The deployer service account is distinct from the *runtime* service account the
Cloud Run module creates: the deployer runs Terraform, the runtime runs the app.

**What cannot be verified without a live project:** the workflow YAML and its
logic are checked in CI, but a real `apply` requires the WIF provider, the state
bucket, and the GitHub Variables above to exist. A GitHub Action cannot create
its own cloud credentials, so that one-time setup is a prerequisite, not
something the pipeline bootstraps.

## Cost

Rough monthly figures, `us-central1`, on-demand list prices, excluding network
egress and request volume. **These are order-of-magnitude estimates to confirm
against the [GCP pricing calculator](https://cloud.google.com/products/calculator)
for your usage — not quoted prices.**

| Component | dev | prod |
|---|---|---|
| Cloud Run | ~$0 (scales to zero) | ~$15–40 (1 warm instance, always-allocated CPU) |
| Cloud SQL | ~$8–10 (`db-f1-micro`, zonal) | ~$90–130 (`db-custom-1-3840`, **regional HA**) |
| Cloud SQL storage + backups/PITR | negligible (no backups) | ~$5–15 |
| Secret Manager | a few cents | a few cents |
| Artifact Registry | ~$0.10/GB stored | ~$0.10/GB stored |
| VPC / PSA peering | free | free |
| **Rough total** | **~$10–15/mo** | **~$120–180/mo** |

**The biggest cost lever is regional HA on the database.** `REGIONAL`
availability runs a synchronous standby in a second zone and roughly **doubles**
the Cloud SQL bill versus `ZONAL`. It is on in prod (for automatic failover) and
off in dev. Dropping prod to `ZONAL` is the single largest saving available, at
the cost of failover.

## Runbook

**Roll back a bad deploy (Cloud Run traffic split).** Cloud Run keeps previous
revisions; shift 100% of traffic back to the last good one — no rebuild, no
Terraform:

```bash
gcloud run revisions list --service=bookings-api-prod --region=us-central1
gcloud run services update-traffic bookings-api-prod \
  --region=us-central1 \
  --to-revisions=GOOD_REVISION_NAME=100
```

**Rotate the application signing key.** `SECRET_KEY` is generated by
`random_password`, so replacing that resource generates a new key, writes a new
Secret Manager version, and the next Cloud Run revision picks it up:

```bash
# -replace is the modern form of `terraform taint`.
terraform -chdir=environments/prod apply -replace=random_password.secret_key
```

**This logs everyone out.** Any session token or JWT signed with the old key
stops validating the moment the app reads the new one. That is the point of a key
rotation, but schedule it deliberately.

**Restore the database.** From an automated backup, or to a point in time (prod
has PITR):

```bash
# From a backup:
gcloud sql backups list --instance=bookings-prod
gcloud sql backups restore BACKUP_ID --restore-instance=bookings-prod

# Point-in-time, into a new instance (safer — leaves the original intact):
gcloud sql instances clone bookings-prod bookings-prod-restored \
  --point-in-time="2026-07-28T10:00:00Z"
```

**Tear down dev.** Dev has deletion protection off, so it destroys cleanly. Prod
is protected and would require flipping `db_deletion_protection` first — by
design:

```bash
terraform -chdir=environments/dev destroy
```

## Known gaps

Deliberately out of scope for this demonstration, and what production would add:

- **No WAF / Cloud Armor.** Ingress is open; there is no edge rate limiting or
  managed rule set. A real deployment would front Cloud Run with a load balancer
  and Cloud Armor policy.
- **No budget alerts.** Nothing warns on cost overrun. Add a billing budget with
  Pub/Sub or email thresholds.
- **No custom domain.** The service is reachable at its `*.run.app` URL only; no
  domain mapping or managed certificate is configured.
- **Database migrations are deliberately not run from here.** Schema migrations
  are the application's / CD pipeline's responsibility, not the infrastructure's.
  This repo provisions the database; it does not manage its schema.

## Verification

Every module and both environments pass `terraform fmt -check -recursive`,
`terraform init -backend=false`, and `terraform validate`, and lint clean under
tflint. The CI workflow re-runs all of these on every change, and adds the Google
tflint ruleset (which requires network access to download and so runs in CI
rather than locally).

---

Built by Ripple Studio · ripple.studio.team@gmail.com
