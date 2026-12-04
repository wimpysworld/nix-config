terraform {
  required_version = ">= 1.10"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.29"
    }
  }

  # State lives in the private wimpysworld-tofu-state R2 bucket. It holds
  # nothing that the API token cannot already read, so it is not encrypted
  # client-side. The endpoint needs the account ID, which stays out of the
  # repository, so `just cloudflare-plan` passes it in.
  backend "s3" {
    bucket                      = "wimpysworld-tofu-state"
    key                         = "cloudflare/terraform.tfstate"
    region                      = "auto"
    endpoints                   = { s3 = "https://${var.account_id}.r2.cloudflarestorage.com" }
    use_lockfile                = true
    use_path_style              = true
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_s3_checksum            = true
  }
}

provider "cloudflare" {}
