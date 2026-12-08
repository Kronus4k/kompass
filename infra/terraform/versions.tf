terraform {
  required_version = "= 1.11.4"
  required_providers {
    snowflake = {
      source  = "snowflakedb/snowflake"
      version = "= 2.22.0"
    }
  }
  # Same state bucket as Slussen, own key. Bucket name only at init:
  # terraform init -backend-config="bucket=$TF_STATE_BUCKET"
  backend "s3" {
    key          = "kompass/snowflake.tfstate"
    region       = "eu-north-1"
    use_lockfile = true
  }
}

# Account, user, role and passphrase come from SNOWFLAKE_* environment variables (CI secrets),
# so no identifier lives in the repository. Runs as KOMPASS_DEPLOYER, the owner of KOMPASS_DB.
provider "snowflake" {
  private_key = file(var.snowflake_private_key_path)
}

variable "snowflake_private_key_path" {
  type        = string
  description = "Path to the encrypted key of SVC_KOMPASS (written by CI to a temp file)"
}
