# AWS bootstrap: GitHub OIDC and the Kompass plan role

Applied once by a human with AWS SSO; GitHub Actions then assumes `kompass-terraform-plan`
with a short-lived OIDC token, so no AWS keys are stored anywhere.

The role can only list, read and lock objects under `kompass/` in the Terraform state bucket
(the state of the Olist data platform, [Slussen](https://github.com/Kronus4k/slussen), is out of reach), and only from pull requests and `main` of this repository.

```bat
cd infra\aws-bootstrap
terraform init -backend-config="bucket=%TF_STATE_BUCKET%"
terraform plan
terraform apply
terraform output -raw role_arn
```

Then add two GitHub repository secrets: `AWS_ROLE_ARN` (the output) and `TF_STATE_BUCKET`.
