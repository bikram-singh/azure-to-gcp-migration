<div align="center">

# 🚚 Azure to GCP Migration

### A Live Online Shop Moved from Microsoft Azure to Google Cloud with Google's Own Migration Services

### Migration Center · Migrate to Virtual Machines · Database Migration Service · Storage Transfer · Entra ID SSO · HA VPN with BGP · Cloud Run · Terraform · Keyless CI/CD

[![Status](https://img.shields.io/badge/Status-Completed-brightgreen)](#-results)
[![Terraform](https://img.shields.io/badge/Terraform-1.9%2B-844FBA?logo=terraform&logoColor=white)](https://www.terraform.io)
[![Google Cloud](https://img.shields.io/badge/Google%20Cloud-Target-4285F4?logo=googlecloud&logoColor=white)](https://cloud.google.com)
[![Azure](https://img.shields.io/badge/Microsoft%20Azure-Source-0078D4)](https://azure.microsoft.com)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![HA VPN](https://img.shields.io/badge/HA%20VPN-2%20IPsec%20tunnels%20%2B%20BGP-34A853?logo=googlecloud&logoColor=white)](#-connecting-the-two-clouds)
[![Cloud Run](https://img.shields.io/badge/Web%20tier-Cloud%20Run-4285F4?logo=googlecloud&logoColor=white)](#-from-virtual-machine-to-cloud-run)
[![GitHub Actions](https://img.shields.io/badge/CI%2FCD-GitHub%20Actions-2088FF?logo=githubactions&logoColor=white)](.github/workflows/)
[![OIDC](https://img.shields.io/badge/Auth-Keyless%20OIDC%20on%20both%20clouds-FF6D00)](#-cicd-keyless-on-both-clouds)
[![Data loss](https://img.shields.io/badge/Orders%20lost-0-brightgreen)](#-results)
[![Downtime](https://img.shields.io/badge/Downtime-20%20%2B%207%20minutes-blue)](#-cutover-timeline)
[![Rollback](https://img.shields.io/badge/Rollback%20rehearsal-passed-brightgreen)](#-rollback-rehearsal)
[![Medium](https://img.shields.io/badge/Medium-Read%20the%20article-000000?logo=medium&logoColor=white)](https://medium.com/@bikram23march/azure-to-gcp-migration-moving-a-live-shop-its-data-and-its-identity-with-googles-own-tools-af753e109c07)

![Architecture: the shop on Azure, the migration services in the middle, and the shop on Google Cloud](docs/images/architecture.png)

</div>

---

*A small online shop ran on Microsoft Azure: a Linux web server, a Windows app server, a managed PostgreSQL database, product pictures in Blob Storage, and people in Entra ID. This project moved all of it to Google Cloud the way an enterprise would: discover, assess, connect, replicate, test, cut over, validate, rehearse a rollback, modernise and decommission. Everything ran on real infrastructure in both clouds, with screenshots of the steps.*

**Read the full story on Medium:** [Azure to GCP Migration: Moving a Live Shop, Its Data and Its Identity With Google's Own Tools](https://medium.com/@bikram23march/azure-to-gcp-migration-moving-a-live-shop-its-data-and-its-identity-with-googles-own-tools-af753e109c07)

> The demo was removed after it finished, so `shop.gcpcloudhub.in` is no longer online.

---

## 📋 Table of Contents

- [🎯 The Problem](#-the-problem)
- [💡 The Answer in 60 Seconds](#-the-answer-in-60-seconds)
- [🏆 Results](#-results)
- [🧭 Architecture](#-architecture)
- [🧰 Services Used](#-services-used)
- [🧱 What Was Built](#-what-was-built)
- [🚦 The Migration in 15 Stages](#-the-migration-in-15-stages)
- [🔎 Assessment](#-assessment)
- [👥 Identity: Entra ID to Google Cloud](#-identity-entra-id-to-google-cloud)
- [🔗 Connecting the Two Clouds](#-connecting-the-two-clouds)
- [⏱ Cutover Timeline](#-cutover-timeline)
- [🔙 Rollback Rehearsal](#-rollback-rehearsal)
- [📦 From Virtual Machine to Cloud Run](#-from-virtual-machine-to-cloud-run)
- [🛠 Problems We Hit and How We Fixed Them](#-problems-we-hit-and-how-we-fixed-them)
- [🔁 CI/CD: Keyless on Both Clouds](#-cicd-keyless-on-both-clouds)
- [🔐 Security](#-security)
- [🚧 Limitations](#-limitations)
- [💰 Cost](#-cost)
- [🚀 Reproduce It](#-reproduce-it)
- [🧹 Clean Up](#-clean-up)
- [📖 Glossary](#-glossary)
- [📸 Screenshots](#-screenshots)
- [📁 Repository Layout](#-repository-layout)

---

## 🎯 The Problem

A company runs a shop on Azure and wants it on Google Cloud. Customers are placing orders while the move is prepared, so these things must hold:

- **No order may be lost** or saved twice.
- **Every stop must be short** and planned.
- **There must be a tested way back** if the new side has a problem.
- **People keep their password.** Nobody should need a second one.
- **Visitors keep one address**, whichever cloud answers.

Each part needs a different method, because servers, a managed database, files and users do not move the same way.

| Part | Azure source | Google Cloud target | Moved with |
|---|---|---|---|
| <img src="docs/images/icons/nginx.png" width="18" alt=""> **Web** | VM `Standard_B2ts_v2`, Ubuntu 24.04, Nginx | Compute Engine, then Cloud Run | Migrate to Virtual Machines, then rebuilt as a container |
| <img src="docs/images/icons/windows.png" width="18" alt=""> **App** | VM `Standard_B2s_v2`, Windows Server 2022, IIS | Compute Engine | Migrate to Virtual Machines |
| <img src="docs/images/icons/az-postgresql.png" width="18" alt=""> **Database** | Azure Database for PostgreSQL 16 | Cloud SQL for PostgreSQL 16 | Database Migration Service |
| <img src="docs/images/icons/az-storage.png" width="18" alt=""> **Pictures** | Blob Storage | Cloud Storage | Storage Transfer Service |
| <img src="docs/images/icons/az-users.png" width="18" alt=""> **People** | Entra ID users and groups | Cloud Identity and IAM | Entra ID provisioning and SAML sign-on |

---

## 💡 The Answer in 60 Seconds

1. **Prepare the target first.** Terraform builds a private network, firewall rules, server identities and private DNS on Google Cloud.
2. **Discover and assess.** Migration Center lists the source servers and database, and estimates size and cost.
3. **Connect the clouds privately.** HA VPN with BGP links the two networks.
4. **Put a load balancer in front.** It gets the public name first, while every visitor is still served by Azure.
5. **Copy while the shop runs.** Migrate to VMs copies the server disks, Storage Transfer copies the pictures, and Database Migration Service copies the rows and then every change.
6. **Cut over in two windows.** First the servers, then the database. The load balancer moves visitors with one setting.
7. **Prove the way back.** Visitors were sent to Azure again, an order was placed, and then they returned.
8. **Modernise and remove.** The web server moved to Cloud Run, and then everything was deleted.

The application finds its servers by private name, so **its code did not change** to move.

---

## 🏆 Results

| | 28 to 30 December 2026 |
|---|---|
| **Downtime, server cutover** | About 20 minutes |
| **Downtime, database cutover** | About 7 minutes |
| **Orders lost** | 0 |
| **Public addresses on the migrated servers** | None |
| **Rollback rehearsal** | Passed, with an order placed on Azure and kept |
| **Web tier at the end** | Cloud Run |
| **Left running afterwards** | Nothing from this project |

The page shows a badge for the cloud that served it, and where the web server, app server, database and pictures are running. The move is visible on screen.

**Before: the shop on Azure**

![The shop running on Azure](docs/snapshots/app/shop-before-cutover.png)

**After: the database on Cloud SQL, with the first new order (207)**

![The shop on Google Cloud after the database cutover](docs/snapshots/app/shop-after-db-cutover.png)

**At the end: the web tier on Cloud Run**

![The shop served by Cloud Run](docs/snapshots/app/shop-on-cloud-run.png)

---

## 🧭 Architecture

The diagram at the top shows the full picture. This is the same flow in short:

```mermaid
flowchart LR
  user([Browser]) --> lb[Global HTTPS<br/>load balancer]
  subgraph azure [Azure, Central India]
    web1[Linux VM<br/>Nginx]
    app1[Windows VM<br/>IIS]
    db1[(PostgreSQL 16)]
    pics1[(Blob Storage)]
    web1 --> app1 --> db1
    web1 --> pics1
  end
  subgraph gcp [Google Cloud, asia-south1]
    run[Cloud Run<br/>Nginx container]
    web2[Linux VM<br/>Nginx]
    app2[Windows VM<br/>IIS]
    db2[(Cloud SQL<br/>PostgreSQL 16)]
    pics2[(Cloud Storage)]
    run --> app2
    web2 --> app2 --> db2
    run --> pics2
    web2 --> pics2
  end
  lb -- at the start, over VPN --> web1
  lb -. after server cutover .-> web2
  lb -. at the end .-> run
  web1 == Migrate to VMs ==> web2
  app1 == Migrate to VMs ==> app2
  db1 == Database Migration Service<br/>over HA VPN ==> db2
  pics1 == Storage Transfer ==> pics2
```

### Networks

| Network | Range | Used for |
|---|---|---|
| <img src="docs/images/icons/az-vnet.png" width="18" alt=""> **Azure `vnet-shop`** | `10.30.0.0/16` | Web, app, database and VPN gateway subnets |
| <img src="docs/images/icons/gc-vpc.png" width="18" alt=""> **Google Cloud `mig-vpc`** | `10.50.0.0/20` | Web, app, database and migration subnets |
| **Subnet `mig-run`** | `10.50.4.0/26` | Lets Cloud Run reach the private app server |
| **Private services range** | `10.60.0.0/20` | Private address of Cloud SQL |

The ranges do not overlap, which the VPN needs.

### Private names

Applications call names, not addresses. At cutover only the answer behind a name changes.

| Name | Before | After |
|---|---|---|
| `app.shopdemo.internal` | Windows VM on Azure | Windows VM on Compute Engine |
| `db.shopdemo.internal` | Azure PostgreSQL | Private address of Cloud SQL |

---

## 🧰 Services Used

### Migration

| Service | Purpose in this project |
|---|---|
| <img src="docs/images/icons/gc-logging.png" width="18" alt=""> **Migration Center** | Inventory, sizing and cost estimate |
| <img src="docs/images/icons/gc-migrate-vm.png" width="18" alt=""> **Migrate to Virtual Machines** | Disk replication, test clones and cutover of both servers, with no agent |
| <img src="docs/images/icons/gc-dms.png" width="18" alt=""> **Database Migration Service** | Continuous copy from Azure PostgreSQL to Cloud SQL |
| <img src="docs/images/icons/gc-transfer.png" width="18" alt=""> **Storage Transfer Service** | Copy of the pictures from Blob Storage |
| <img src="docs/images/icons/az-enterprise-app.png" width="18" alt=""> **Entra ID enterprise applications** | User sync and SAML single sign-on |

### Running the shop on Google Cloud

| Service | Purpose |
|---|---|
| <img src="docs/images/icons/gc-compute.png" width="18" alt=""> **Compute Engine** | The migrated servers |
| <img src="docs/images/icons/gc-run.png" width="18" alt=""> **Cloud Run, Cloud Build, Artifact Registry** | The web tier as a container |
| <img src="docs/images/icons/gc-sql.png" width="18" alt=""> **Cloud SQL for PostgreSQL** | Managed database with a private address only |
| <img src="docs/images/icons/gc-storage.png" width="18" alt=""> **Cloud Storage** | Product pictures and Terraform state |
| <img src="docs/images/icons/gc-lb.png" width="18" alt=""> **Cloud Load Balancing** | One HTTPS address that moves visitors between clouds |
| <img src="docs/images/icons/gc-cert.png" width="18" alt=""> **Google-managed certificate** | HTTPS |
| <img src="docs/images/icons/gc-vpn.png" width="18" alt=""> **HA VPN and Cloud Router** | Private, encrypted path to Azure with BGP |
| <img src="docs/images/icons/gc-dns.png" width="18" alt=""> **Cloud DNS** | Public record for the shop and private names |
| <img src="docs/images/icons/gc-iam.png" width="18" alt=""> **Cloud Identity and IAM** | Users, groups, service accounts and roles |
| **Secret Manager** | The database password during the switch |
| <img src="docs/images/icons/gc-billing.png" width="18" alt=""> **Billing budget** | Cost alert |

### Delivery

| Tool | Purpose |
|---|---|
| <img src="docs/images/icons/terraform.png" width="18" alt=""> **Terraform** | Builds the infrastructure |
| <img src="docs/images/icons/github-actions.png" width="18" alt=""> **GitHub Actions** | Runs Terraform with short-lived logins |

---

## 🧱 What Was Built

Terraform is split into five stacks, so each part can be planned, built and destroyed on its own.

| Stack | Cloud | What it creates |
|---|---|---|
| [`gcp-landing-zone`](terraform/gcp-landing-zone/) | Google | VPC, subnets with flow logs, firewall rules, one identity per server, Cloud NAT, private DNS, group roles |
| [`azure-source`](terraform/azure-source/) | Azure | VNet, security group, both VMs, PostgreSQL, private DNS |
| [`azure-vpn`](terraform/azure-vpn/) | Both | Azure VPN gateway, HA VPN, Cloud Router, two tunnels with BGP |
| [`gcp-lb`](terraform/gcp-lb/) | Google | Load balancer, certificate, backends for Azure, Compute Engine and Cloud Run, traffic weights |
| [`gcp-database`](terraform/gcp-database/) | Google | Cloud SQL and its private connection |

### The application

| Part | What it does |
|---|---|
| [`app/web/`](app/web/) | Shop page with pictures, order form and status boxes, served by Nginx |
| [`app/api/api.ashx`](app/api/api.ashx) | The API on IIS. It reads products, and reads and adds orders |
| [`app/db/schema.sql`](app/db/schema.sql) | Products and orders, with 200 sample orders |

The web server finds out which cloud it runs on when it starts. A copied server therefore shows **Served by Google Cloud** and reads pictures from Cloud Storage, with no manual edit.

---

## 🚦 The Migration in 15 Stages

- [x] **1. Plan and account checks**
- [x] **2. Landing zone:** network, firewall, identities, logs, budget, guardrails
- [x] **3. Azure source:** servers, database, pictures, users and groups
- [x] **4. Shop application**
- [x] **5. Discover and assess:** Migration Center
- [x] **6. Connect the clouds:** HA VPN with BGP
- [x] **7. Load balancer:** public name in place, all visitors on Azure
- [x] **8. Copy the servers and pictures**
- [x] **9. Federate identity:** sync, single sign-on, roles
- [x] **10. Replicate the database, then cut over the servers**
- [x] **11. Shift visitors to Google Cloud**
- [x] **12. Cut over the database**
- [x] **13. Rehearse the rollback**
- [x] **14. Move the web server to Cloud Run**
- [x] **15. Decommission**

| Step | How it was checked |
|---|---|
| **Test clones** | Both servers were started on Google Cloud, tested and deleted, while Azure kept serving |
| **VPN** | Both tunnels established, BGP up, routes learned on both sides |
| **Database copy** | Job in continuous (CDC) phase with no replication delay before promotion |
| **Server cutover** | The page showed Google Cloud for web and app, database still on Azure |
| **Database cutover** | 206 orders after promotion, and the next order was 207 |
| **Cloud Run** | Request logs showed page, API and pictures answered with `200` |

---

## 🔎 Assessment

The Azure inventory was collected with Google's discovery client and imported into Migration Center, which suggested machine sizes and a monthly price.

| | Suggested on Google Cloud | Estimate per month |
|---|---|---|
| App server (Windows) | `n4d-highcpu-2` | $61.90 |
| Web server (Linux) | `e2-micro` | $4.70 |
| Servers together | | **$66.60** |
| Database | Cloud SQL for PostgreSQL | **$11.24** |

The sizes rest on default usage figures, not measured load. For the app server, `e2-standard-2` was used, because Windows needs the extra memory.

![Migration Center cost summary](docs/snapshots/gcp/53-mc-cost-summary.png)

---

## 👥 Identity: Entra ID to Google Cloud

Entra ID stays the source of users and passwords. Google Cloud trusts it.

```mermaid
flowchart LR
  entra[Microsoft Entra ID] -- users, automatic sync --> ci[Cloud Identity]
  signin[Google sign-in page] -- SAML --> entra
  ci --> groups[shop-admins<br/>shop-viewers]
  groups -- roles by Terraform --> project[Migration project]
```

- **Users** were created in Google by Entra ID provisioning, into their own organizational unit.
- **Groups** were created in Cloud Identity, because Entra ID Free cannot assign groups to an application.
- **Single sign-on** applied only to the test organizational unit, so the administrator account was never affected.
- **Roles** are granted to groups only, never to single users ([`access.tf`](terraform/gcp-landing-zone/access.tf)).

This follows Google's guide for [Entra ID provisioning and single sign-on](https://docs.cloud.google.com/architecture/identity/federating-gcp-with-azure-ad-configuring-provisioning-and-single-sign-on).

![All six users in Google after the first sync](docs/snapshots/gcp/13-six-users-in-unit.png)

---

## 🔗 Connecting the Two Clouds

| Setting | Google Cloud | Azure |
|---|---|---|
| **Gateway** | HA VPN with two addresses | `VpnGw1AZ`, active-active, two addresses |
| **Tunnels** | Two IPsec tunnels, IKEv2 | Two connections |
| **BGP number (ASN)** | 64514 | 65515 |
| **Routes announced** | VPC subnets, load balancer ranges, `10.60.0.0/20` | The VNet range |

The VPN carried two things: visitors from the load balancer to the web server while it was still on Azure, and the database copy.

![VPN tunnels and BGP on Google Cloud](docs/snapshots/gcp/56-vpn-tunnels-bgp.png)

---

## ⏱ Cutover Timeline

All times are India time on 29 and 30 December 2026. [`watch-site.ps1`](scripts/watch-site.ps1) called the shop every second to measure the stop.

### Window 1: the servers

| Time | Step |
|---|---|
| 6:18 PM | Started the cutover of both servers together |
| **6:19 PM** | Azure servers shut down. **The downtime starts** |
| 6:23 PM | Final sync, only the last changes (11 MiB web, 34 MiB app) |
| About 6:34 PM | Both servers cut over |
| About 6:35 PM | Load balancer switched to Google Cloud |
| **6:41 PM** | App server answering on Google Cloud, 205 orders. **The downtime ends** |

### Window 2: the database

| Time | Step |
|---|---|
| **7:25 PM** | Stopped the app server, so no new order can arrive. **The downtime starts** |
| | Replication delay 0, then promoted Cloud SQL |
| | [`db-cutover.sh`](scripts/db-cutover.sh) set the order counter, stored the password, switched the name |
| **7:32 PM** | App healthy on Cloud SQL with 206 orders. **The downtime ends** |
| 7:34 PM | New order saved as 207 |
| 7:39 PM | Automated backups and point-in-time recovery switched on |

**The easy step to forget is the order counter.** PostgreSQL takes new numbers from a counter that is separate from the rows. If it is behind, the next order gets a number that already exists, and saving it fails.

---

## 🔙 Rollback Rehearsal

No real rollback was needed, but the way back was tested. Only the web and app servers went back. **The database stayed on Cloud SQL**, reached over the VPN, so orders could not split between two databases.

| Check | Result |
|---|---|
| Azure servers started and tested with [`rollback-azure.ps1`](scripts/rollback-azure.ps1) | Load balancer health check passed |
| `gcp_web_weight = 0` | Visitors served by Azure after a few minutes |
| Order 210 placed from Azure | Saved in Cloud SQL, following 209 |
| `gcp_web_weight = 100` | Back on Google Cloud, with order 210 in the list |

![The shop served by Azure during the rollback](docs/snapshots/app/shop-rollback-azure.png)

---

## 📦 From Virtual Machine to Cloud Run

The web server only serves a page and pictures and forwards `/api`, so it did not need a whole machine. It was **rebuilt as a small Nginx container** (refactoring), not converted.

| Kept as before | How |
|---|---|
| Only the load balancer can reach it | Ingress set to internal and load balancing |
| Only one public IP may open it | Nginx checks the visitor address |
| Private path to the app server | Direct VPC egress through `mig-run` |
| Pictures from Cloud Storage | Bucket mounted read-only |

Traffic moved in two steps, **50% and then 100%**, using `cloud_run_weight` in [`traffic.tf`](terraform/gcp-lb/traffic.tf). The virtual machine stayed ready as the fallback.

![Cloud Run service](docs/snapshots/gcp/final-cloudrun-service.png)

---

## 🛠 Problems We Hit and How We Fixed Them

| Problem | Cause | Fix |
|---|---|---|
| A synced user was suspended by Google | Probably many accounts created at once | Recovered through password reset and verification. Check the Alert center after a sync |
| VPN apply: `PublicIPCountLimitReached` | The subscription allowed 3 public IPs | Removed the app server's public IP |
| Load balancer apply: Cloud Armor quota | The new project had a quota of 0 rules | Switched Cloud Armor off and checked the IP in Nginx |
| First server replication failed | The custom Azure role lacked two permissions | Added `disks/read` and `virtualMachines/write` |
| `500` from Azure while reading the VPN key | Error on the Azure side | Added the one route with `gcloud`, matching the Terraform code |
| Azure CLI blocked in Cloud Shell | Security defaults | Ran the Azure steps from a PC with browser sign-in |
| Azure refused changes: `RequestDisallowedByAzure` | MFA required | Signed in again with the management scope |
| Cloud Build could not use its bucket | Own build account and log bucket | Storage Admin on that one bucket |
| Azure destroy failed on a VM extension | The VM was deallocated | Started it, then destroyed |
| Database destroy: `Producer services are still using this connection` | Google releases it late | Deleted the VPC peering, then ran destroy again |
| Admin role could not be deleted | A deleted account was still attached | **Remove deleted accounts**, then delete |

---

## 🔁 CI/CD: Keyless on Both Clouds

GitHub Actions runs Terraform with **no stored cloud keys**. There is one workflow for each cloud.

```mermaid
flowchart LR
    M["Manual run on main"] --> C["Check<br/>format and validate"]
    C -->|plan| P["Read-only identities"]
    C -->|apply or destroy| A["Write identities"]
    P --> T["GitHub OIDC token"]
    A --> T
    T --> G["Google Cloud<br/>Workload Identity Federation"]
    T --> Z["Azure<br/>managed identity with federated credential"]
```

| Cloud | Mechanism | Plan | Apply |
|---|---|---|---|
| **Google Cloud** | Workload Identity Federation | `tf-plan` | `tf-apply`, trusted only from `main` |
| **Azure** | Managed identities | `gha-shop-plan` | `gha-shop-apply`, trusted only from `main` |

- **Pull requests** only check format and validity. They get no cloud login.
- **Destroy** needs the stack name typed as confirmation.
- **Public logs stay clean.** A run shows a [short summary](.github/plan_summary.py), never the full plan.
- **State** is kept in a private, versioned Cloud Storage bucket.
- **No approval gate in this demo.** A real project would add a reviewer.

---

## 🔐 Security

- **No open SSH or RDP on Google Cloud.** Administration goes through Identity-Aware Proxy.
- **No external IP** on the servers or the database.
- **Firewall rules by identity.** Rules target service accounts instead of network tags, and denied traffic is logged.
- **One visitor address.** During the demo the shop answered only the owner's public IP.
- **Guardrail policies** on the project: no external IPs, no serial console, no service account keys, no automatic roles for default service accounts, no public database address.
- **Limited apply identity.** It can grant only a fixed list of roles, so it cannot make itself Owner.
- **Secrets stay out of the repository.** The database password went through Secret Manager, and temporary access was removed afterwards.
- **Encrypted paths.** VPN with IKEv2, encrypted database connections and HTTPS for visitors.

---

## 🚧 Limitations

- **No Cloud Armor**, because of the quota. In production the address rule belongs there.
- **No high availability** for servers or database: one of each, in one zone.
- **Test a fresh Azure build.** The app server's public IP was removed for the quota after it was set up, and a new build may need another way to reach the internet.
- **Cost figures from Migration Center are estimates.**
- **A real migration** would test longer and keep the source until the business signs off.

---

## 💰 Cost

| What | Amount |
|---|---|
| **Azure credit used** | ₹693.54, as shown on 30 December (later usage can still appear) |
| **Migration Center estimate, servers** | $66.60 per month |
| **Migration Center estimate, database** | $11.24 per month |

The VPN gateways and the database are billed by the hour, so build them late and remove them first.

---

## 🚀 Reproduce It

**You need:** a Google Cloud project with billing, a Cloud Identity domain, an Azure subscription with Entra ID, a domain you control, and a copy of this repository. Change the project ID, domain, repository name and owner ID in `bootstrap/`, the workflows and the Terraform variables.

**1. One-time setup**

- **Google Cloud, in Cloud Shell:** `bash bootstrap/gcp.sh <project-id> <monthly-budget>`
- **Azure:** run [`bootstrap/azure.sh`](bootstrap/azure.sh) once
- **GitHub, repository secrets:**

   | Secret | Value |
   |---|---|
   | `GCP_PROJECT_NUMBER` | Printed by the Google Cloud setup |
   | `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | From Azure |
   | `AZURE_PLAN_CLIENT_ID`, `AZURE_APPLY_CLIENT_ID` | Printed by the Azure setup |
   | `MY_IP` | Your public IPv4 address, without `/32` |

**2. Build and migrate.** For each stack run `plan` first, then `apply`.

| Order | What | How |
|---|---|---|
| 1 | Landing zone | Workflow: `gcp-landing-zone` |
| 2 | Azure source | Workflow: `azure-source` |
| 3 | Assessment | Import the Azure inventory into Migration Center |
| 4 | Identity | Entra ID provisioning and SAML, following Google's guide |
| 5 | VPN | Workflow: `azure-vpn` |
| 6 | Load balancer | Workflow: `gcp-lb`, then add the DNS record |
| 7 | Server copy | [`m2vm-azure.sh`](scripts/m2vm-azure.sh), then replicate and test clone in the console |
| 8 | Pictures | [`pictures-azure.sh`](scripts/pictures-azure.sh) and [`pictures-gcp.sh`](scripts/pictures-gcp.sh) |
| 9 | Database copy | Workflow: `gcp-database`, [`dms-source.sh`](scripts/dms-source.sh), then create the job in the console |
| 10 | Server cutover | Cut over in the console, then set the weights in `traffic.tf` |
| 11 | Database cutover | [`db-cutover.sh`](scripts/db-cutover.sh): `check`, promote, `run`, `backup` |
| 12 | Cloud Run | [`cloudrun-web.sh`](scripts/cloudrun-web.sh), then set `cloud_run_weight` |

---

## 🧹 Clean Up

Terraform deletes only what it built, so the order matters:

1. Delete the database migration job and the server migrations.
2. Delete the Cloud Run service, its registry, bucket and service accounts.
3. Delete the migrated servers, the secret, the transfer job, the picture bucket and the private records.
4. Destroy `gcp-lb`, `azure-vpn`, `gcp-database` and `azure-source`.
5. Remove what was made outside Terraform on Azure: role, app registrations, resource groups, users, groups and custom domain.
6. Remove the Google SSO profile, test users, groups and admin role.
7. Delete **only** the shop's DNS record. The zone belongs to another project.
8. Delete the Google Cloud project, which also removes the landing zone and Terraform state. Delete the budget.

![No virtual machine migrations left](docs/snapshots/gcp/cleanup-02-m2vm-empty.png)

---

## 📖 Glossary

| Term | Meaning |
|---|---|
| **Rehost, lift and shift** | Move a server as it is |
| **Refactor** | Change how a part is built, here a server into a container |
| **Landing zone** | The prepared network and security base that receives the workloads |
| **Replication** | Copying data again and again, so the target stays up to date |
| **Test clone** | A trial copy of a server that does not affect the original |
| **CDC, change data capture** | After the full copy, only new changes are sent |
| **Promote** | Turn the database copy into an independent main database |
| **Cutover** | The planned moment when users move to the new environment |
| **Canary** | Send part of the traffic first and watch |
| **SAML, single sign-on** | Sign in once with one identity provider |
| **HA VPN** | Google's VPN with two gateway addresses |
| **BGP and ASN** | How routers tell each other which networks they can reach |
| **OIDC, Workload Identity Federation** | A cloud trusts a short-lived token instead of a stored key |

---

## 📸 Screenshots

| Folder | What it shows |
|---|---|
| [`docs/snapshots/app/`](docs/snapshots/app/) | The shop at each point of the move |
| [`docs/snapshots/azure/`](docs/snapshots/azure/) | Azure source, Entra ID provisioning and sign-on |
| [`docs/snapshots/gcp/`](docs/snapshots/gcp/) | Landing zone, identity, Migration Center, VPN, migrations, cutovers and clean-up |
| [`docs/snapshots/github/`](docs/snapshots/github/) | Terraform plans and applies |

Click a section to open it.

<details>
<summary><b>🌱 Landing zone and Azure source</b></summary>

**Landing zone apply**

![Landing zone apply](docs/snapshots/github/02-landing-zone-apply.png)

**Subnets**

![Subnets](docs/snapshots/gcp/04-subnets.png)

**Azure network resources**

![Azure network resources](docs/snapshots/azure/08-network-resources.png)

**Shop on Azure**

![Shop on Azure](docs/snapshots/app/03-shop-one-screen.png)

</details>

<details>
<summary><b>👥 Identity and single sign-on</b></summary>

**Initial sync completed**

![Initial sync completed](docs/snapshots/azure/36-initial-sync-completed.png)

**SSO assigned to the test unit**

![SSO assignment](docs/snapshots/gcp/24-sso-assign-saved.png)

**SSO test successful**

![SSO test success](docs/snapshots/gcp/27-sso-test-success.png)

**Access through the group**

![Group access verified](docs/snapshots/gcp/37-group-access-verified.png)

</details>

<details>
<summary><b>🔎 Discovery and cost</b></summary>

**Assets**

![Assets](docs/snapshots/gcp/42-mc-assets.png)

**TCO summary**

![TCO summary](docs/snapshots/gcp/52-mc-tco-summary.png)

</details>

<details>
<summary><b>⚖️ VPN and load balancer</b></summary>

**VPN apply**

![VPN apply](docs/snapshots/github/11-vpn-apply.png)

**Azure VPN status**

![Azure VPN status](docs/snapshots/azure/48-vpn-status.png)

**Healthy backend**

![Healthy backend](docs/snapshots/gcp/58-lb-healthy.png)

**Shop through the Google load balancer, still on Azure**

![Shop via the load balancer](docs/snapshots/app/shop-azure-via-google-lb.png)

</details>

<details>
<summary><b>💻 Server replication and cutover</b></summary>

**Migrations created**

![Migrations created](docs/snapshots/gcp/63-m2vm-migrations-created.png)

**First sync**

![First sync](docs/snapshots/gcp/69-m2vm-first-sync-retry.png)

**Shutting down the source**

![Shutting down source](docs/snapshots/gcp/cutover-04-shutting-down.png)

**Cutover done**

![Cutover done](docs/snapshots/gcp/cutover-07-done.png)

**New servers**

![New servers](docs/snapshots/gcp/cutover-08-vm-instances.png)

</details>

<details>
<summary><b>💾 Database migration</b></summary>

**Test result**

![Test result](docs/snapshots/gcp/dms-11-test-result.png)

**Job running, CDC**

![Job running CDC](docs/snapshots/gcp/dms-13-running-cdc.png)

**Promotion confirmed**

![Promotion confirm](docs/snapshots/gcp/dms-14-promote-confirm.png)

**Completed**

![Migration completed](docs/snapshots/gcp/dms-15-completed.png)

</details>

<details>
<summary><b>📦 Cloud Run and final state</b></summary>

**All web traffic to Cloud Run**

![Cloud Run at 100 percent](docs/snapshots/github/33-cloudrun-100-applied.png)

**Load balancer**

![Load balancer](docs/snapshots/gcp/final-load-balancer.png)

**Cloud SQL**

![Cloud SQL](docs/snapshots/gcp/final-cloudsql-instance.png)

**Servers with no external IP**

![Servers](docs/snapshots/gcp/final-vm-instances.png)

**VPN tunnels**

![VPN tunnels](docs/snapshots/gcp/final-vpn-tunnels.png)

</details>

---

## 📁 Repository Layout

```text
.
├── README.md                          # this page
├── .github/
│   ├── workflows/gcp-terraform.yml    # plan, apply and destroy on Google Cloud
│   ├── workflows/azure-terraform.yml  # plan, apply and destroy on Azure
│   └── plan_summary.py                # short summary for the public log
├── app/                               # the online shop
│   ├── web/                           # page, pictures, Nginx setup, Dockerfile
│   ├── api/                           # API and setup of the Windows server
│   └── db/                            # schema and sample orders
├── bootstrap/
│   ├── gcp.sh                         # one-time keyless setup for Google Cloud
│   └── azure.sh                       # one-time keyless setup for Azure
├── identity/                          # Entra ID export, test users and groups
├── scripts/                           # migration, cutover, rollback, Cloud Run, downtime watcher
├── terraform/
│   ├── gcp-landing-zone/              # network, firewall, identities, DNS, roles
│   ├── azure-source/                  # the source environment on Azure
│   ├── azure-vpn/                     # HA VPN between the two clouds
│   ├── gcp-lb/                        # load balancer and traffic weights
│   └── gcp-database/                  # Cloud SQL and its private connection
└── docs/
    ├── images/                        # architecture diagram and service icons
    └── snapshots/                     # screenshots of the steps
```

The product pictures are original illustrations made for this demo. Azure and Google Cloud icons belong to their owners and are used here to label their services.

---

<div align="center">

**Maintained by [Bikram Singh](https://github.com/bikram-singh)** · GCP Infrastructure and DevOps Lead

*Migration Center · Migrate to VMs · Database Migration Service · Cloud SQL · HA VPN · Cloud Run · Terraform · GitHub Actions · OIDC*

</div>
