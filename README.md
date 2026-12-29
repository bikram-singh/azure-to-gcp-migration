# Azure to Google Cloud Migration: A Live Shop, Moved Gradually

A hands-on project that moves a small online shop from Microsoft Azure to Google Cloud. A Google Cloud load balancer sits in front of both, so visitors move across in steps and the page shows which cloud served it.

> **Status: in progress.** The plan, the shop application and the identity scripts are ready. The Google Cloud landing zone is deployed. The Azure source is in progress.

![Architecture](docs/images/architecture.png)

## What moves, and how

| Part | <img src="docs/images/icons/azure.png" width="22" alt=""> On Azure | <img src="docs/images/icons/google-cloud.png" width="22" alt=""> On Google Cloud | Moved with |
|---|---|---|---|
| Web server | <img src="docs/images/icons/az-vm.png" width="22" alt=""> Linux VM<br><img src="docs/images/icons/nginx.png" width="22" alt=""> Nginx | <img src="docs/images/icons/gc-compute.png" width="22" alt=""> Compute Engine, then<br><img src="docs/images/icons/gc-run.png" width="22" alt=""> Cloud Run | <img src="docs/images/icons/gc-migrate-vm.png" width="22" alt=""> Migrate to Virtual Machines<br><img src="docs/images/icons/gc-migrate-containers.png" width="22" alt=""> Migrate to Containers |
| App server | <img src="docs/images/icons/az-vm.png" width="22" alt=""> Windows Server VM<br><img src="docs/images/icons/windows.png" width="22" alt=""> IIS | <img src="docs/images/icons/gc-compute.png" width="22" alt=""> Compute Engine | <img src="docs/images/icons/gc-migrate-vm.png" width="22" alt=""> Migrate to Virtual Machines |
| Database | <img src="docs/images/icons/az-postgresql.png" width="22" alt=""> Azure Database for PostgreSQL | <img src="docs/images/icons/gc-sql.png" width="22" alt=""> Cloud SQL for PostgreSQL | <img src="docs/images/icons/gc-dms.png" width="22" alt=""> Database Migration Service |
| Product pictures | <img src="docs/images/icons/az-storage.png" width="22" alt=""> Blob Storage | <img src="docs/images/icons/gc-storage.png" width="22" alt=""> Cloud Storage | <img src="docs/images/icons/gc-transfer.png" width="22" alt=""> Storage Transfer Service |
| People and teams | <img src="docs/images/icons/az-users.png" width="22" alt=""> Entra ID users<br><img src="docs/images/icons/az-groups.png" width="22" alt=""> Entra ID groups | <img src="docs/images/icons/gc-iam.png" width="22" alt=""> Cloud Identity users, groups and IAM roles | <img src="docs/images/icons/az-enterprise-app.png" width="22" alt=""> Entra ID provisioning and SAML single sign-on |
| Network | <img src="docs/images/icons/az-vnet.png" width="22" alt=""> VNet `10.30.0.0/16` | <img src="docs/images/icons/gc-vpc.png" width="22" alt=""> VPC `10.50.0.0/20` | <img src="docs/images/icons/gc-vpn.png" width="22" alt=""> VPN between the two |

## Moving visitors

```
Visitors --> https://shop.gcpcloudhub.in --> Load balancer
                                               |--> Azure web server
                                               |--> Google web server

Share on Google Cloud:   0%  ->  10%  ->  50%  ->  100%
```

The web server writes the badge when it starts, by reading which cloud it runs on. A copied server therefore shows **Served by Google Cloud** without a code change.

## Identity

Entra ID stays the source of users and passwords. Google Cloud trusts it, so nobody gets a second password.

```
Microsoft Entra ID --- users and groups (automatic sync) --->  Cloud Identity
                   <-- sign-in request (SAML) -------------    Google sign-in page
Cloud Identity groups --> IAM roles (Terraform) --> migration project
```

This follows Google's guide for [Entra ID provisioning and single sign-on](https://docs.cloud.google.com/architecture/identity/federating-gcp-with-azure-ad-configuring-provisioning-and-single-sign-on). Single sign-on applies only to the test organizational unit. Google Cloud Directory Sync is not used, because it does not support Entra ID.

## Services used

### Identity and access

| Service | Used for |
|---|---|
| <img src="docs/images/icons/az-users.png" width="22" alt=""> Entra ID users | People who sign in on Azure |
| <img src="docs/images/icons/az-groups.png" width="22" alt=""> Entra ID groups | Teams on Azure |
| <img src="docs/images/icons/az-managed-identity.png" width="22" alt=""> Managed identities | Azure identities for programs, without stored passwords |
| <img src="docs/images/icons/az-enterprise-app.png" width="22" alt=""> Enterprise applications | Sync users and groups to Google, and handle single sign-on |
| <img src="docs/images/icons/az-app-registration.png" width="22" alt=""> App registration | Lets Migrate to VMs read the Azure servers |
| <img src="docs/images/icons/gc-iam.png" width="22" alt=""> Cloud Identity and IAM | Users, groups, service accounts and their roles on Google Cloud |

### Network and traffic

| Service | Used for |
|---|---|
| <img src="docs/images/icons/az-vnet.png" width="22" alt=""> Virtual network | Private network on Azure |
| <img src="docs/images/icons/az-nsg.png" width="22" alt=""> Network security group | Firewall rules on Azure |
| <img src="docs/images/icons/az-vpn.png" width="22" alt=""> VPN gateway | Azure end of the VPN |
| <img src="docs/images/icons/gc-vpc.png" width="22" alt=""> VPC | Private network on Google Cloud |
| <img src="docs/images/icons/gc-vpn.png" width="22" alt=""> Cloud VPN | Google end of the VPN |
| <img src="docs/images/icons/gc-lb.png" width="22" alt=""> Cloud Load Balancing | One HTTPS address that splits visitors |
| <img src="docs/images/icons/gc-cert.png" width="22" alt=""> Certificate Manager | HTTPS certificate |
| <img src="docs/images/icons/gc-dns.png" width="22" alt=""> Cloud DNS | DNS record for the shop |

### Landing zone and delivery

| Service | Used for |
|---|---|
| <img src="docs/images/icons/az-subscription.png" width="22" alt=""> Azure subscription | Where the source is billed |
| <img src="docs/images/icons/gc-project.png" width="22" alt=""> Project | Where the target is built |
| <img src="docs/images/icons/gc-logging.png" width="22" alt=""> Cloud Logging | Logs |
| <img src="docs/images/icons/gc-billing.png" width="22" alt=""> Billing budget | Cost alert |
| <img src="docs/images/icons/terraform.png" width="22" alt=""> Terraform | Builds the infrastructure |
| <img src="docs/images/icons/github-actions.png" width="22" alt=""> GitHub Actions | Runs Terraform with short-lived logins |
| <img src="docs/images/icons/github.png" width="22" alt=""> GitHub | Code and screenshots |

## Landing zone

Everything is set on the `azure-to-gcp-mig` project only, never on the organization.

| Part | What is set |
|---|---|
| Network | `mig-vpc`, `10.50.0.0/20`, with subnets `web`, `app`, `db` and `dms` |
| Firewall | Admin access only through Identity-Aware Proxy, web traffic only from the load balancer, app traffic only from the web server, all other inbound traffic denied and logged |
| Identities | One service account for each server, with log and metric writing only |
| Names | Private DNS zone `shopdemo.internal` |
| Logs | Subnet flow logs and firewall logs |
| Guardrails | No external IP addresses, no serial console, no service account keys, no automatic roles for default service accounts, no public database address |
| Cost | Budget alert at 50%, 90% and 100% |

`bootstrap/gcp.sh` is run once by a person. It creates the Terraform state bucket, the two GitHub identities, the budget alert and the guardrails. Terraform in `terraform/gcp-landing-zone/` builds the rest through the **GCP Terraform** workflow in GitHub Actions, with no stored keys. Azure gets its own **Azure Terraform** workflow.

## Azure source

Terraform in `terraform/azure-source/` builds the source environment in Central India through the **Azure Terraform** workflow. GitHub signs in with two managed identities that trust only the `main` branch, so no Azure secret is stored. `bootstrap/azure.sh` creates them once.

| Part | What is set |
|---|---|
| Network | `vnet-shop`, `10.30.0.0/16`, with subnets for web, app, database and VPN gateway |
| Firewall | Web and admin access from one IP address only, app traffic only from the web server |
| Names | Private DNS zone `shopdemo.internal` |
| Servers | `vm-web` (Ubuntu 24.04, Nginx, `Standard_B2ts_v2`) and `vm-app` (Windows Server 2022, IIS, `Standard_B2s_v2`), zone 3 |
| Database | PostgreSQL 16 flexible server, private address only, logical replication on |
| Pictures | Private Blob Storage, read by the web server with its managed identity |

## Plan

| Stage | Status |
|---|---|
| 1. Plan and account checks | Done |
| 2. Landing zone: project, network, policies, logs, budget | Done |
| 3. Azure source: servers, database, pictures, users and groups | In progress |
| 4. Shop application | Written, not yet deployed |
| 5. Discover and assess with Migration Center | Planned |
| 6. VPN between the clouds | Planned |
| 7. Load balancer, all visitors on Azure | Planned |
| 8. Copy the servers and pictures, federate identity | Planned |
| 9. Replicate the database | Planned |
| 10. Shift visitors, cut over the database, rehearse the rollback | Planned |
| 11. Web server to Cloud Run | Planned |
| 12. Destroy everything and publish the article | Planned |

## Repository

| Folder | What is inside |
|---|---|
| `app/web/` | Shop page, product pictures and cloud detection |
| `app/api/` | App server API (C#, IIS) |
| `app/db/` | Database tables, products and 200 sample orders |
| `bootstrap/` | One-time setup scripts for Google Cloud and Azure |
| `terraform/` | Infrastructure code |
| `.github/` | GitHub Actions workflows that run Terraform, one for each cloud |
| `identity/` | Record of Entra ID users and groups before the change, and a CSV fallback |
| `scripts/` | Downtime watcher |
| `docs/` | Architecture diagram, service logos and screenshots |

The product pictures are original illustrations made for this demo. Azure and Google Cloud icons belong to their owners and are used here to label their services.
