# Amazon Bedrock Knowledge Base — Terraform Module

Terraform module to deploy an Amazon Bedrock Knowledge Base backed by a **private** Amazon OpenSearch Serverless (AOSS) vector collection. All traffic stays inside your VPC — no public internet, no NAT gateway required.

---

## Architecture

![Architecture Diagram](architecture_diagram/bedrock_kb_automation_architecture.png)

### How it works

1. **Terraform** provisions every resource in a single run: S3 bucket, KMS key, IAM roles, AOSS collection, VPC endpoints, and the Bedrock Knowledge Base.
2. Customer documents (PDF, CSV, text, Markdown) are uploaded to the **S3 Knowledge Base bucket** — either by Terraform during the initial run or by an application later.
3. An **S3 Object Created** event triggers the **KB Sync Lambda**, which calls the Bedrock `StartIngestionJob` API to pull new or changed documents into the Knowledge Base.
4. Bedrock reads documents from S3, calls **Amazon Titan Text Embeddings** to generate vectors, and writes them into the **AOSS vector collection** via the private AOSS VPC endpoint.
5. At query time a chatbot or application sends a question to the Bedrock **Retrieve & Generate** API. Bedrock searches the AOSS vector index, retrieves the relevant chunks, and returns a grounded response.
6. All Bedrock and AOSS API calls travel over **Interface VPC Endpoints** — private connectivity is enforced by the AOSS network policy (`AllowFromPublic = false` + `SourceVPCEs`).

---

## Repository layout

```
.
├── environments/
│   └── dev/
│       └── us-east-1/
│           ├── backend.tf          # S3 remote state
│           ├── provider.tf         # AWS + OpenSearch providers
│           ├── main.tf             # Root module — wires all child modules
│           ├── variables.tf        # Input variable declarations
│           ├── terraform.tfvars    # Environment-specific values (edit this)
│           └── outputs.tf
│
├── modules/
│   ├── kms/                        # KMS customer-managed key
│   ├── s3_buckets/                 # S3 bucket(s) with SSE-KMS, block-public-access
│   ├── s3_object/                  # Uploads local KB documents to S3
│   ├── iam/                        # Bedrock KB service role + inline policies
│   ├── vpc_endpoints/              # VPC interface & gateway endpoints + SGs
│   ├── aoss/                       # AOSS collection, network/encryption/data policies, KNN index
│   └── bedrock_kb/                 # Bedrock Knowledge Base + data source
│
├── bedrock_knowledgebase_docs/     # Place your KB documents here before first deploy
│
├── architecture_diagram/
│   └── bedrock_kb_automation_architecture.png
│
└── .github/
    └── workflows/
        └── dev_bedrock_knowledgebase_workflow.yml
```

---

## Modules

### `kms`

Creates a customer-managed KMS key with automatic annual rotation. The key policy grants least-privilege access to the Bedrock, AOSS, and S3 service principals so each service can decrypt data it owns without cross-service privilege escalation.

| Variable | Description | Default |
|---|---|---|
| `key_alias` | Alias name (without `alias/` prefix) | required |
| `key_description` | Free-text description | `"KMS key for S3, Bedrock, and OpenSearch encryption"` |
| `enable_key_rotation` | Annual automatic rotation | `true` |
| `deletion_window_in_days` | Days before key is deleted after destroy (7–30) | `30` |

---

### `s3_buckets`

Creates one or more S3 buckets from a map. Every bucket is created private by default: `BucketOwnerEnforced` ownership, all public-access blocks enabled, server-side encryption (SSE-KMS or AES-256), and optional versioning.

| Variable | Description |
|---|---|
| `buckets` | Map of bucket configurations (name, versioning, use_kms, tags) |
| `aws_region` | Region — used to construct the KMS key ARN |
| `kms_key_id` | KMS key ID for SSE-KMS encryption |

---

### `s3_object`

Uploads every file under the local `bedrock_knowledgebase_docs/` directory to the KB bucket under the `input/` prefix. Sets correct `Content-Type` per file extension. The output hash (`bedrock_knowledgebase_docs_hash`) changes whenever any file changes, which you can use to trigger downstream re-ingestion.

| Variable | Description |
|---|---|
| `bedrock_knowledgebase_bucket` | Target bucket name |

---

### `iam`

Creates the **Bedrock KB service role** that Bedrock assumes to read from S3, call the embedding model, and write to AOSS. The trust policy is scoped to `bedrock.amazonaws.com` with `aws:SourceAccount` and `aws:SourceArn` conditions to prevent confused-deputy attacks.

Permissions granted:

- `bedrock:InvokeModel` on the embedding model ARN
- `aoss:APIAccessAll` on the AOSS collection (wildcard on first run to break the circular dependency; tightened via inline policy in `bedrock_kb` once the collection ARN is known)
- `s3:GetObject` + `s3:ListBucket` on the KB bucket
- `kms:Decrypt` + `kms:DescribeKey` via service condition

| Variable | Description |
|---|---|
| `role_name` | IAM role name |
| `s3_bucket_arn` | ARN of the KB S3 bucket |
| `kms_key_arn` | ARN of the KMS key |
| `embedding_model_arn` | Bedrock embedding model ARN |
| `opensearch_collection_arn` | AOSS collection ARN — pass `null` on first run |

---

### `vpc_endpoints`

Creates all VPC endpoints needed for private Bedrock + AOSS connectivity. Two separate security groups are created intentionally:

| Security Group | Attached to | Ingress rule | Reason |
|---|---|---|---|
| `general-vpce-sg` | SSM, KMS, Logs, SQS, ECR, Secrets Manager, X-Ray, Execute-API | Port 443 from VPC CIDR | Any workload in the VPC needs these |
| `bedrock-vpce-sg` | Bedrock, AOSS | Port 443 from compute SG (if set) or VPC CIDR | Restricts Bedrock/AOSS access to only the intended caller |

Keeping them separate means SSM or CloudWatch traffic cannot implicitly open the Bedrock endpoint to the full VPC CIDR.

**Endpoint types created:**

| Endpoint | Type | Purpose |
|---|---|---|
| S3 | Gateway | Free; routes S3 traffic inside VPC fabric — no data charges |
| DynamoDB | Gateway | Free; routes DynamoDB traffic inside VPC fabric |
| General services (SSM, KMS, etc.) | Interface | Private connectivity for operational tooling |
| Bedrock services | Interface | Private connectivity for Bedrock API calls |
| `aoss` (control plane) | Interface | AOSS management API |
| `aoss` (data plane) | `aws_opensearchserverless_vpc_endpoint` | The ID passed to the AOSS network policy `SourceVPCEs` field |

The module auto-detects which AZs support the AOSS endpoint service and filters your supplied subnets accordingly, so you never get an unsupported AZ error.

| Variable | Description | Default |
|---|---|---|
| `vpc_id` | VPC ID | required |
| `subnet_ids` | Private subnet IDs (one per AZ recommended) | required |
| `vpc_cidr` | VPC CIDR — used for general SG ingress rule | required |
| `lambda_security_group_id` | Compute SG for Bedrock/AOSS endpoint tighter ingress | `""` |
| `agentcore_security_group_id` | Additional compute SG (AgentCore runtime) | `""` |
| `name_prefix` | Prefix for all resource Name tags | required |
| `enable_s3_gateway_endpoint` | Create S3 gateway endpoint | `true` |
| `enable_dynamodb_gateway_endpoint` | Create DynamoDB gateway endpoint | `true` |
| `interface_endpoints` | Set of service suffixes for general interface endpoints | `[]` |
| `bedrock_endpoints` | Set of service suffixes for Bedrock interface endpoints | `["bedrock","bedrock-runtime","bedrock-agent","bedrock-agent-runtime"]` |

---

### `aoss`

Creates an OpenSearch Serverless vector collection with all three required AOSS policies:

- **Encryption policy** — ties the KMS customer-managed key to the collection
- **Network policy** — sets `AllowFromPublic = false` and locks access to the AOSS data-plane VPC endpoint ID when `allow_public = false`
- **Data access policy** — grants `aoss:CreateIndex`, `aoss:WriteDocument`, `aoss:ReadDocument`, and collection-level permissions to the KB role(s)

After the collection is active the module creates a **KNN vector index** using the `opensearch-project/opensearch` provider, with HNSW/faiss parameters tuned for Bedrock's default field mapping.

A `time_sleep` of 90 seconds waits for policies to propagate before creating the collection, and a further 60 seconds waits for the index to stabilize before Bedrock validates it.

| Variable | Description | Default |
|---|---|---|
| `collection_name` | AOSS collection name | required |
| `kms_key_arn` | KMS key ARN for encryption policy | required |
| `aws_region` | Region for SigV4 signing | required |
| `allow_public` | `false` = private/VPC mode | `true` |
| `vpc_endpoint_id` | AOSS data-plane VPC endpoint ID — required when `allow_public = false` | `""` |
| `indexes` | Map of vector indexes to create (one per KB) | required |
| `additional_principals` | Extra IAM ARNs for the data access policy | `[]` |

---

### `bedrock_kb`

Creates one **Bedrock Knowledge Base** per entry in the `knowledge_bases` map, each with its own S3 data source. Also attaches an inline IAM policy to each KB role scoping `aoss:APIAccessAll` to the specific collection ARN (narrowing the wildcard set during initial IAM creation).

Supports all four Bedrock chunking strategies via dynamic blocks: `DEFAULT`, `FIXED_SIZE`, `HIERARCHICAL`, and `SEMANTIC`.

| Variable | Description |
|---|---|
| `knowledge_bases` | Map of KB configurations (name, model, collection ARN, index, role, bucket, chunking) |

---

## Prerequisites

Before deploying, confirm the following:

- [ ] AWS CLI configured with credentials that can create IAM roles, S3 buckets, KMS keys, AOSS collections, and Bedrock resources
- [ ] Terraform `>= 1.12` installed locally (or use the GitHub Actions workflow)
- [ ] The target AWS account has **Amazon Bedrock model access** enabled for `amazon.titan-embed-text-v2:0` — enable it in the [Bedrock console](https://console.aws.amazon.com/bedrock/home#/modelaccess)
- [ ] An S3 bucket for Terraform remote state exists (matches `backend.tf`)
- [ ] Your VPC, private subnets, and their CIDR are known if deploying with `vpc_endpoints_enabled = true`
- [ ] (GitHub Actions only) A GitHub Actions OIDC IAM role exists in the target account

---

## Local deployment

### 1. Add your documents

Place the files you want indexed in `bedrock_knowledgebase_docs/`. Supported formats: PDF, CSV, TXT, HTML, Markdown, JSON, DOCX.

```
bedrock_knowledgebase_docs/
├── product-faq.pdf
├── user-guide.md
└── pricing.csv
```

### 2. Configure `terraform.tfvars`

Edit `environments/dev/us-east-1/terraform.tfvars`. Minimum required values:

```hcl
aws_region    = "us-east-1"
project_prefix = "myapp-dev"

# S3
buckets = {
  "bedrock_knowledgebase_bucket" = {
    bucket_name = "my-kb-docs-dev-us-east-1"
    versioning  = false
    use_kms     = true
  }
}
bedrock_knowledgebase_bucket = "bedrock_knowledgebase_bucket"

# Bedrock Knowledge Base
kb_name                = "my-knowledge-base"
kb_oss_collection_name = "my-kb-collection"
vector_index_name      = "my-kb-index"
bedrock_iam_role_name  = "MyBedrockKBRole"
kb_model_id            = "amazon.titan-embed-text-v2:0"
vector_dimension       = 1024
chunking_strategy      = "DEFAULT"
s3_folder_prefix       = "input"

# VPC Endpoints (private deployment)
vpc_endpoints_enabled   = true
lambda_vpc_id           = "vpc-0abc1234567890abc"
vpc_endpoint_vpc_cidr   = "10.0.0.0/16"
vpc_endpoint_subnet_ids = ["subnet-0aaa111222333", "subnet-0bbb444555666"]

vpc_endpoint_interface_services = [
  "ssm", "kms", "sqs", "logs", "monitoring",
  "secretsmanager", "ecr.api", "ecr.dkr", "xray", "execute-api"
]

vpc_endpoint_bedrock_services = [
  "bedrock", "bedrock-runtime", "bedrock-agent",
  "bedrock-agent-runtime", "bedrock-agentcore"
]

# Leave empty for KB-only deployment (falls back to VPC CIDR ingress on Bedrock endpoints).
# Set to your Lambda/ECS task SG ID to restrict Bedrock endpoint ingress to that SG only.
compute_security_group_id = ""

enable_s3_gateway_endpoint       = true
enable_dynamodb_gateway_endpoint = true

common_tags = {
  Environment = "dev"
  Project     = "my-rag-app"
}
```

### 3. Configure the S3 backend

Edit `environments/dev/us-east-1/backend.tf` to point at your state bucket:

```hcl
terraform {
  backend "s3" {
    bucket = "your-terraform-state-bucket"
    key    = "dev/us-east-1/bedrock-kb.tfstate"
    region = "us-east-1"
  }
}
```

### 4. Deploy

```bash
cd environments/dev/us-east-1

terraform init
terraform fmt -recursive -check
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

Expected apply time: **5–8 minutes** (AOSS policy propagation accounts for ~2.5 minutes of that).

### 5. Verify

```bash
# List Knowledge Bases in the account
aws bedrock-agent list-knowledge-bases --region us-east-1

# Check the AOSS collection status
aws opensearchserverless list-collections --region us-east-1

# Confirm VPC endpoints are available
aws ec2 describe-vpc-endpoints \
  --filters "Name=vpc-id,Values=<your-vpc-id>" \
  --query 'VpcEndpoints[*].{Service:ServiceName,State:State}' \
  --output table
```

---

## GitHub Actions deployment

The workflow at `.github/workflows/dev_bedrock_knowledgebase_workflow.yml` runs on a **self-hosted runner** and authenticates to AWS using OIDC (no long-lived credentials stored in secrets).

### Trigger conditions

| Event | Runs | Applies |
|---|---|---|
| Push to `main` touching `environments/dev/us-east-1/**`, `modules/**`, or `bedrock_knowledgebase_docs/**` | ✅ | ✅ auto-apply |
| Push to any other branch with the same path changes | ✅ | ❌ plan only |
| `workflow_dispatch` with `tf_apply = true` on `main` | ✅ | ✅ |
| `workflow_dispatch` with `tf_apply = false` | ✅ | ❌ plan only |

### Setup

#### Step 1 — Create the GitHub Actions OIDC IAM role

```bash
# Replace the placeholders
GITHUB_ORG="your-github-org"
GITHUB_REPO="your-repo-name"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

# Create the trust policy
cat > trust-policy.json << EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
        },
        "StringLike": {
          "token.actions.githubusercontent.com:sub": "repo:${GITHUB_ORG}/${GITHUB_REPO}:*"
        }
      }
    }
  ]
}
EOF

aws iam create-role \
  --role-name GitHubActions-BedrockKB-Role \
  --assume-role-policy-document file://trust-policy.json
```

Attach the permissions the role needs (scope these down in production):

```bash
aws iam attach-role-policy \
  --role-name GitHubActions-BedrockKB-Role \
  --policy-arn arn:aws:iam::aws:policy/AdministratorAccess
```

#### Step 2 — Add the GitHub Actions OIDC provider (once per account)

```bash
aws iam create-open-id-connect-provider \
  --url https://token.actions.githubusercontent.com \
  --client-id-list sts.amazonaws.com \
  --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1
```

#### Step 3 — Add the repository secret

In your GitHub repository go to **Settings → Secrets and variables → Actions → New repository secret**:

| Secret name | Value |
|---|---|
| `Actions_IAM_Role_Arn` | `arn:aws:iam::<account-id>:role/GitHubActions-BedrockKB-Role` |

#### Step 4 — Set up the self-hosted runner

The workflow uses `runs-on: self-hosted`. Register a runner that has network access to your AWS account:

1. Go to **Settings → Actions → Runners → New self-hosted runner**
2. Follow the GitHub instructions to install the runner on an EC2 instance inside your VPC (or any host with outbound HTTPS to AWS APIs)
3. Attach an instance profile to the EC2 runner with `sts:AssumeRoleWithWebIdentity` permission so OIDC token exchange works

#### Step 5 — Trigger the workflow

**Auto (push):** Merge a change to `main` that touches any file under `environments/dev/us-east-1/`, `modules/`, or `bedrock_knowledgebase_docs/`. The workflow will run `plan` → `apply`.

**Manual:**
1. Go to **Actions → dev_bedrock_knowledgebase_workflow → Run workflow**
2. Set `tf_apply` to `true` to apply, or `false` to plan only
3. Click **Run workflow**

### Workflow steps

```
Checkout  →  Configure AWS credentials (OIDC)  →  Setup Terraform  →  fmt check  →  init  →  plan  →  apply (main only)
```

The `apply` step only runs when:
- the branch is `main`, AND
- either the trigger was a push to `main` OR `workflow_dispatch` with `tf_apply = true`

This prevents accidental applies from feature branches.

---

## Updating KB documents

To add or replace documents after the initial deploy:

**Via Terraform (tracked in state):**

1. Add/replace files in `bedrock_knowledgebase_docs/`
2. Commit and push to `main` — the workflow detects the path change and re-runs `apply`
3. The `s3_object` module uploads new/changed files; the hash change propagates to trigger re-ingestion

**Via AWS CLI (ad-hoc, not tracked in state):**

```bash
aws s3 cp my-new-doc.pdf \
  s3://my-kb-docs-dev-us-east-1/input/my-new-doc.pdf \
  --sse aws:kms \
  --sse-kms-key-id <kms-key-id>

# Manually start an ingestion job
aws bedrock-agent start-ingestion-job \
  --knowledge-base-id <kb-id> \
  --data-source-id <data-source-id> \
  --region us-east-1
```

---

## Private connectivity — how the network policy works

When `vpc_endpoints_enabled = true`, the following happens:

1. The `vpc_endpoints` module creates an `aws_opensearchserverless_vpc_endpoint` (data-plane endpoint). Its ID looks like `vpce-0abc1234567890abc`.
2. That ID is passed to the `aoss` module as `vpc_endpoint_id`.
3. The AOSS network policy is rendered with `AllowFromPublic = false` and `SourceVPCEs = ["vpce-0abc..."]`.
4. AOSS will only accept requests that arrive through that specific VPC endpoint — all other traffic (including calls from the public internet) is rejected at the service boundary.
5. The Bedrock service role calls AOSS over the same VPC endpoint when it runs ingestion jobs and embedding lookups.

This means no NAT gateway is needed for Bedrock to reach AOSS, and no AOSS traffic leaves the AWS network.

---

## Destroy

```bash
cd environments/dev/us-east-1
terraform destroy
```

> **Note:** S3 objects uploaded by the `s3_object` module must be deleted before `terraform destroy` can remove the bucket. Either empty the bucket manually first or set `force_destroy = true` in the `s3_buckets` module before running destroy.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `Error: no matching subnets found` during AOSS endpoint creation | AOSS endpoint service not available in all your AZs | The module filters subnets automatically — ensure you pass subnets in at least one supported AZ |
| `AccessDeniedException` when Bedrock starts ingestion | KB role missing `aoss:APIAccessAll` or AOSS data access policy not propagated yet | Wait 2–3 minutes and retry; check the IAM inline policy on the KB role |
| AOSS collection stuck in `CREATING` | Encryption or network policy not yet propagated | The `time_sleep` resources handle this; if it persists check the policy documents for JSON errors |
| VPC endpoint in `pending` state | Subnet route table not associated | Confirm the subnets have route tables; the module uses `data.aws_route_tables` to find them automatically |
| GitHub Actions `Error: credentials` | OIDC provider not registered or trust policy mismatch | Re-check the OIDC provider thumbprint and the `sub` condition in the trust policy |
| `terraform fmt` fails in CI | Formatting inconsistency | Run `terraform fmt -recursive .` locally and commit the result |

---

## Requirements

| Tool | Version |
|---|---|
| Terraform | `~> 1.12` |
| AWS provider | `~> 6.0` |
| OpenSearch provider | `~> 2.3` |
| Time provider | `~> 0.11` |

---

## License

[MIT](LICENSE)
