output "bootstrap_bucket_name" {
  description = "Bootstrap tfstate bucket name"
  value       = aws_s3_bucket.bootstrap.id
}

output "ecr_repository_url" {
  description = "Outline app repo URL"
  value       = aws_ecr_repository.app_repo.repository_url
}
