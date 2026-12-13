data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

resource "aws_s3_bucket" "bootstrap" {
  bucket           = format("bootstrap-tfstate-%s-%s-an", data.aws_caller_identity.current.account_id, data.aws_region.current.region)
  bucket_namespace = "account-regional"

  tags = {
    Name = "bootstrap tfstate bucket"
  }

  lifecycle {
    prevent_destroy = true
  }
}

#---

resource "aws_s3_bucket_versioning" "bootstrap" {
  bucket = aws_s3_bucket.bootstrap.id
  versioning_configuration {
    status = "Enabled"
  }
}

#---

resource "aws_s3_bucket_server_side_encryption_configuration" "bootstrap" {
  bucket = aws_s3_bucket.bootstrap.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

#---

resource "aws_s3_bucket_public_access_block" "bootstrap" {
  bucket = aws_s3_bucket.bootstrap.id

  block_public_acls       = true # PUT Bucket ACL and PUT Object ACL calls fail even if public access allowed.
  block_public_policy     = true # calls to PUT Bucket policy rejected even if public access allowed.
  ignore_public_acls      = true # ignores public ACLs on this bucket and any objects that it contains.
  restrict_public_buckets = true # only the bucket owner and AWS services can access this bucket if it has a public policy.
}
