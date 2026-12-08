terraform {
  required_version = "= 1.11.4"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.69.1"
    }
  }
  # Same state bucket as Slussen, own key. Bucket name only at init (D8.13 in Slussen):
  # terraform init -backend-config="bucket=%TF_STATE_BUCKET%"
  backend "s3" {
    key          = "kompass/aws-bootstrap.tfstate"
    region       = "eu-north-1"
    use_lockfile = true
  }
}

provider "aws" {
  region = "eu-north-1"
}
