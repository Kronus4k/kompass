# GitHub Actions -> AWS without stored keys (OIDC). Applied once by a human with SSO.
# The role only reads and locks Kompass Terraform state; it cannot touch Slussen's state or data.

variable "state_bucket_name" {
  type        = string
  description = "Existing Terraform state bucket (set TF_VAR_state_bucket_name; never committed)"
}

variable "github_repo" {
  type    = string
  default = "Kronus4k/kompass"
}

# GitHub now puts immutable owner and repository IDs in the OIDC subject
# (repo:<owner>@<owner_id>/<repo>@<repo_id>:...). Both forms are accepted, each matched exactly,
# so a renamed or re-created repository with the same name cannot assume the role.
variable "github_repo_with_ids" {
  type    = string
  default = "Kronus4k@92534408/kompass@1475997387"
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  tags           = { project = "kompass" }
}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    # Only pull requests and main of this one repository.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = flatten([
        for r in [var.github_repo, var.github_repo_with_ids] : [
          "repo:${r}:pull_request",
          "repo:${r}:ref:refs/heads/main",
        ]
      ])
    }
  }
}

resource "aws_iam_role" "terraform_plan" {
  name                 = "kompass-terraform-plan"
  description          = "GitHub Actions in ${var.github_repo}: terraform plan for Kompass (state read and lock only)"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600
  tags                 = { project = "kompass" }
}

data "aws_iam_policy_document" "state" {
  statement {
    sid       = "ListKompassPrefix"
    actions   = ["s3:ListBucket"]
    resources = ["arn:${data.aws_partition.current.partition}:s3:::${var.state_bucket_name}"]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["kompass/*"]
    }
  }
  statement {
    sid       = "ReadStateAndLock"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:${data.aws_partition.current.partition}:s3:::${var.state_bucket_name}/kompass/*"]
  }
  # If the bucket encrypts with a KMS key, S3 needs these on the role's behalf; only via S3.
  statement {
    sid       = "KmsViaS3Only"
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
    resources = ["arn:${data.aws_partition.current.partition}:kms:eu-north-1:${data.aws_caller_identity.current.account_id}:key/*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["s3.eu-north-1.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "state" {
  name   = "kompass-terraform-state"
  role   = aws_iam_role.terraform_plan.id
  policy = data.aws_iam_policy_document.state.json
}

output "role_arn" {
  description = "Put this in the GitHub secret AWS_ROLE_ARN (do not commit it)"
  value       = aws_iam_role.terraform_plan.arn
}
