terraform {
  required_version = "~> 1.17"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  backend "s3" {
    bucket       = "" # set by state.config
    region       = "" # set by state.config
    key          = "" # set by state.config
    use_lockfile = true
    encrypt      = true
  }
}
