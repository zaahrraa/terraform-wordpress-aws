# Production-Ready WordPress Infrastructure on AWS (Terraform)

A highly available, secure, multi-tier WordPress deployment on AWS, provisioned with Terraform. This replaces a naive single-server setup — which creates a single point of failure and a major security vulnerability — with a properly segmented, defense-in-depth architecture across public and private subnets.

![Architecture Diagram](docs/architecture-diagram.png)

## Architecture

- Custom VPC across 2 Availability Zones — removes single-AZ failure risk
- **Public subnets** hold ONLY the Application Load Balancer — the sole internet-facing component
- **Private app subnets** hold EC2 (WordPress) in an Auto Scaling Group — no direct internet exposure, automatically replaces failed instances
- **Private DB subnets** hold RDS MySQL — not publicly accessible, isolated even from the internet-facing tier
- Security groups chained **Internet → ALB → EC2 → RDS** — each layer trusts only the layer directly before it (defense in depth)
- NAT Gateway gives the app tier outbound-only internet access (for package installs), with zero inbound path
- Remote Terraform state stored in S3 with locking — no state file, and no secrets inside it, ever sit on a single laptop

**Traffic path:** Visitor → ALB (public) → healthy WordPress EC2 (private) → RDS MySQL (private) → response flows back the same way.

## Tech Stack

Terraform · AWS (VPC, EC2, ALB, ASG, RDS, IAM, S3, DynamoDB) · Apache · PHP · MySQL · WordPress · Bash

## Project Structure

```
terraform-wordpress-aws/
├── docs/
│   └── architecture-diagram.png     # visual reference for the network layout above
├── images/                          # supporting images referenced in docs
├── screenshots/                     # deployment evidence (see below)
│   ├── 01-wordpress-front-page.png
│   ├── 02-wordpress-admin-dashboard.png
│   ├── 03-rds-public-access-no.png
│   └── 04-alb-active-healthy.png
├── scripts/
│   └── user_data.sh                 # bootstraps Apache/PHP/WordPress on every EC2 instance at boot
├── .gitignore                       # excludes .terraform/, *.tfstate, terraform.tfvars, *.pem
├── .terraform.lock.hcl              # locks exact provider versions for reproducible builds
├── encryption.json                  # verification output confirming S3 remote-state bucket encryption
├── LICENSE
├── main.tf                          # VPC, subnets, security groups, launch template, ASG, data sources
├── outputs.tf                       # alb_dns_name, rds_endpoint
├── terraform.tfvars                 # local-only real values — NEVER committed (see Security Notes)
└── variables.tf                     # all input variables
```

## RDS & ALB: Built via AWS Console, Not Terraform

Due to sandbox environment restrictions (KodeKloud), the RDS MySQL instance and Application Load Balancer were provisioned manually through the AWS Console rather than as Terraform resources, then wired back into this codebase using Terraform `data` sources:

```hcl
data "aws_db_instance" "wordpress" {
  db_instance_identifier = "wordpress-db"
}

data "aws_lb_target_group" "wordpress" {
  name = "wordpress-tg"
}
```

Everything else — VPC, subnets, route tables, NAT Gateway, security groups, the launch template, and the Auto Scaling Group — is fully Terraform-managed. `data` blocks mean Terraform reads these two resources' current state but never creates, modifies, or destroys them; they must be deleted manually (see **Tear Down** below).

## State Management

Terraform state is stored remotely in an S3 bucket with DynamoDB state locking, not locally. This keeps the state file — which can contain sensitive values — off individual machines and prevents two concurrent `apply` runs from corrupting it. `encryption.json` in this repo is the saved output of `aws s3api get-bucket-encryption`, confirming the state bucket enforces encryption at rest.

## How to Deploy

1. Clone this repo
2. Copy `terraform.tfvars.example` to `terraform.tfvars` and set your own values (see Security Notes)
3. `terraform init` — connects to the S3 backend and downloads providers
4. `terraform fmt && terraform validate`
5. `terraform plan` — confirm it does **not** try to create a new RDS instance or ALB (those are `data` sources)
6. `terraform apply`
7. Visit the `alb_dns_name` output in your browser to reach the WordPress site

## Screenshots

| File | What it proves |
|---|---|
| `01-wordpress-front-page.png` | The ALB successfully routes traffic to a healthy EC2 instance running WordPress |
| `02-wordpress-admin-dashboard.png` | WordPress successfully wrote data into the RDS MySQL database end-to-end |
| `03-rds-public-access-no.png` | RDS is confirmed **not** publicly accessible — the core security requirement of this project |
| `04-alb-active-healthy.png` | The ALB is Active and all registered EC2 targets are passing health checks |

## Security Notes

- `terraform.tfvars` holds real configuration values and is excluded via `.gitignore` — it should never appear in commit history. If you're cloning this repo, create your own from `terraform.tfvars.example`.
- RDS: `publicly_accessible = false`, placed in a dedicated private DB subnet group, reachable only from the EC2 security group on port 3306.
- EC2: reachable only from the ALB security group on port 80; SSH restricted to a specific trusted CIDR, not `0.0.0.0/0`.
- ALB: the only component in this architecture with a security group allowing inbound traffic from the internet — by design, it's the single public entry point.

## How to Tear Down

```bash
terraform destroy
```

`terraform destroy` will **not** remove the RDS instance or the ALB/target group, since they're Console-built `data` sources, not Terraform-owned resources. Delete these manually afterward:
1. **RDS** → Databases → `wordpress-db` → Actions → Delete (uncheck final snapshot for a lab environment)
2. **ALB** → Load Balancers → `wordpress-alb` → Actions → Delete, then delete the `wordpress-tg` target group separately

## License

See [LICENSE](LICENSE).

## What I Learned

_Add 3–4 sentences here in your own words — e.g. why security groups are chained instead of sharing one group, why RDS was placed in its own subnet tier separate from EC2, why a NAT Gateway is required even though the app subnets are "private," and how the ALB + Auto Scaling Group combination removes the single point of failure this project set out to solve._