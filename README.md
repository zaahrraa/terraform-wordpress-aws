# Production-Ready WordPress Infrastructure on AWS (Terraform)

A highly available, secure, multi-tier WordPress deployment on AWS, provisioned with Terraform. This replaces a naive single-server setup — which creates a single point of failure and a major security vulnerability — with a properly segmented, defense-in-depth architecture across public and private subnets.

![Architecture Diagram](docs/architecture-diagram.png)

---

## Architecture

- **Custom VPC across 2 Availability Zones** — removes single-AZ failure risk
- **Public subnets** hold ONLY the Application Load Balancer — the sole internet-facing component
- **Private app subnets** hold EC2 (WordPress) in an Auto Scaling Group — no direct internet exposure, automatically replaces failed instances
- **Private DB subnets** hold RDS MySQL — not publicly accessible, isolated even from the internet-facing tier
- **Security groups chained** Internet → ALB → EC2 → RDS — each layer trusts only the layer directly before it (defense in depth)
- **NAT Gateway** gives the app tier outbound-only internet access (for package installs), with zero inbound path
- **Remote Terraform state** stored in S3 with DynamoDB locking — no state file, and no secrets inside it, ever sit on a single laptop

**Traffic path:** Visitor → ALB (public) → healthy WordPress EC2 (private) → RDS MySQL (private) → response flows back the same way.

---

## Tech Stack

Terraform · AWS (VPC, EC2, ALB, ASG, RDS, IAM, S3, DynamoDB) · Apache · PHP · MySQL · WordPress · Bash

---

## Project Structure

```
terraform-wordpress-aws/
├── docs/
│   └── architecture-diagram.png     # visual reference for the network layout above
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
├── terraform.tfvars.example         # sample variable values — copy to terraform.tfvars and fill in your own
└── variables.tf                     # all input variables
```

---

## State Management

Terraform state is stored remotely in an S3 bucket with DynamoDB state locking, not locally. This keeps the state file — which can contain sensitive values — off individual machines and prevents two concurrent `apply` runs from corrupting it. `encryption.json` in this repo is the saved output of `aws s3api get-bucket-encryption`, confirming the state bucket enforces encryption at rest.

---

## How to Deploy

1. Clone this repo
2. Copy `terraform.tfvars.example` to `terraform.tfvars` and fill in your own values (see [Security Notes](#security-notes))
3. `terraform init` — connects to the S3 backend and downloads providers
4. `terraform fmt && terraform validate`
5. `terraform plan` — confirm it does **not** try to create a new RDS instance or ALB (those are `data` sources, not managed by this config)
6. `terraform apply`
7. Visit the `alb_dns_name` output in your browser to reach the WordPress site

---

## Screenshots

| File | What it proves |
|---|---|
| `01-wordpress-front-page.png` | The ALB successfully routes traffic to a healthy EC2 instance running WordPress |
| `02-wordpress-admin-dashboard.png` | WordPress successfully wrote data into the RDS MySQL database end-to-end |
| `03-rds-public-access-no.png` | RDS is confirmed **not** publicly accessible — the core security requirement of this project |
| `04-alb-active-healthy.png` | The ALB is Active and all registered EC2 targets are passing health checks |

---

## Security Notes

- `terraform.tfvars` holds real configuration values and is excluded via `.gitignore` — it should never appear in commit history. Always create your own from `terraform.tfvars.example`; never commit the filled-in version.
- **RDS:** `publicly_accessible = false`, placed in a dedicated private DB subnet group, reachable only from the EC2 security group on port 3306.
- **EC2:** reachable only from the ALB security group on port 80; SSH restricted to a specific trusted CIDR, not `0.0.0.0/0`.
- **ALB:** the only component in this architecture with a security group allowing inbound traffic from the internet — by design, it's the single public entry point.

---

## How to Tear Down

```bash
terraform destroy
```

`terraform destroy` will **not** remove the RDS instance or the ALB/target group, since they're Console-built `data` sources, not Terraform-owned resources. Delete these manually afterward:

1. **RDS** → Databases → `wordpress-db` → Actions → Delete (uncheck final snapshot for a lab environment)
2. **ALB** → Load Balancers → `wordpress-alb` → Actions → Delete, then delete the `wordpress-tg` target group separately

---

## What This Project Demonstrates

- Infrastructure as Code with Terraform, using a remote S3 backend with DynamoDB state locking
- Three-tier network segmentation (public / private-app / private-data) across multiple Availability Zones
- Defense-in-depth security group chaining, with each tier trusting only the tier directly before it
- Auto Scaling Group for self-healing application-tier compute
- Verified, not assumed, security posture — screenshots proving RDS is unreachable from the public internet, not just that the site loads
- Documented, reproducible teardown, including the manual steps Terraform intentionally doesn't automate

---

## License

See [LICENSE](LICENSE).
