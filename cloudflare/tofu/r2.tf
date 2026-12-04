# R2 buckets that the fleet uses. Other projects own their own buckets, see
# cloudflare/README.md. The wimpysworld-tofu-state bucket holds this state, so
# it is not managed here. The provider cannot import R2 custom domains, so
# cloudflare/README.md records them instead.
locals {
  r2_buckets = toset([
    # Test fixtures that the linuxmatters jive-* integration tests download.
    "jive-testdata",
    "wimpysworld-backups",
    "wimpysworld-gotosocial",
    "wimpysworld-gotosocial-media",
    "wimpysworld-owncast",
  ])
}

resource "cloudflare_r2_bucket" "bucket" {
  for_each   = local.r2_buckets
  account_id = var.account_id
  name       = each.key
}

# Owncast writes HLS segments to R2. Delete them after a day.
resource "cloudflare_r2_bucket_lifecycle" "owncast" {
  account_id  = var.account_id
  bucket_name = cloudflare_r2_bucket.bucket["wimpysworld-owncast"].name
  rules = [{
    id         = "Purge"
    enabled    = true
    conditions = { prefix = "hls/" }
    delete_objects_transition = {
      condition = { type = "Age", max_age = 86400 }
    }
    abort_multipart_uploads_transition = {
      condition = { type = "Age", max_age = 86400 }
    }
  }]
}

resource "cloudflare_r2_bucket_cors" "owncast" {
  account_id  = var.account_id
  bucket_name = cloudflare_r2_bucket.bucket["wimpysworld-owncast"].name
  rules = [{
    allowed = {
      origins = ["*"]
      methods = ["GET"]
    }
  }]
}
