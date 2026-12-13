output "bootstrap_bucket_name" {
  description = "Bootstrap tfstate bucket name"
  value       = aws_s3_bucket.bootstrap.id
}
