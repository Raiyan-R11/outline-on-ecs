output "bootstrap_bucket_name" {
  description = "Bootstrap tfstate bucket name"
  value       = aws_s3_bucket.tfstate.id
}

output "ecr_repository_url" {
  description = "Outline app repo URL"
  value       = aws_ecr_repository.app.repository_url
}

output "github_app_role_arn" {
  description = "IAM app role"
  value       = aws_iam_role.github_app.arn
}

output "github_plan_role_arn" {
  description = "IAM plan role"
  value       = aws_iam_role.github_plan.arn
}

output "github_apply_role_arn" {
  description = "IAM apply role"
  value       = aws_iam_role.github_apply.arn
}
