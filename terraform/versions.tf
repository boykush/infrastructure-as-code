terraform {
  # use_lockfile below needs 1.11.
  required_version = ">= 1.11"

  # The bucket, its versioning and who may read it belong to
  # `mise run tf:state-bucket`, not to this configuration: a role this state
  # describes could otherwise lock itself out of the state that repairs it.
  backend "s3" {
    bucket       = "boykush-terraform-state-509266991346"
    key          = "infrastructure-as-code/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "~> 2.0"
    }

    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.0"
    }

    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }

    # In beta: a minor release can change a resource's arguments.
    anthropic = {
      source  = "anthropics/anthropic"
      version = "~> 0.5.0"
    }
  }
}
