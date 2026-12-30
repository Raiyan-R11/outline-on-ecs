# Bootstrap
#  - S3 backend
#  - ECR repository
#  - OIDC setup

#-- S3 backend ---

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

resource "aws_s3_bucket" "tfstate" {
  bucket           = format("bootstrap-tfstate-%s-%s-an", data.aws_caller_identity.current.account_id, data.aws_region.current.region)
  bucket_namespace = "account-regional"

  tags = {
    Name = "bootstrap tfstate bucket"
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  block_public_acls       = true # PUT Bucket ACL and PUT Object ACL calls fail even if public access allowed.
  block_public_policy     = true # calls to PUT Bucket policy rejected even if public access allowed.
  ignore_public_acls      = true # ignores public ACLs on this bucket and any objects that it contains.
  restrict_public_buckets = true # only the bucket owner and AWS services can access this bucket if it has a public policy.
}

#-- ECR Repository ---

resource "aws_ecr_repository" "app" {
  name                 = "outline"
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = {
    Name = "Outline app ECR repo"
  }
}


resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name


  policy = jsonencode({
    "rules" : [
      {
        "rulePriority" : 1,
        "description" : "Expire untagged images",
        "selection" : {
          "tagStatus" : "untagged",
          "countType" : "sinceImagePushed",
          "countUnit" : "days",
          "countNumber" : 1
        },
        "action" : {
          "type" : "expire"
        }
      },
      {
        "rulePriority" : 2,
        "description" : "Keep last 30 images",
        "selection" : {
          "tagStatus" : "tagged",
          "tagPatternList" : ["*"],
          "countType" : "imageCountMoreThan",
          "countNumber" : 30
        },
        "action" : {
          "type" : "expire"
        }
      }
    ]
  })

}


#-- OIDC --

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region

  ecs_cluster_name      = "outline-cluster"
  ecs_service_name      = "outline-service"
  github_sub_prefix     = "repo:Raiyan-R11@107243017/outline-on-ecs@1444651749"
  task_family           = "outline-task-family"
  migration_task_family = "outline-migration-task-family"
  ecs_role_prefix       = "outline-app"
  infra_state_key       = "infra/prod/terraform.tfstate"
  s3_attachments_bucket = format("outline-attachments-%s-%s-an", data.aws_caller_identity.current.account_id, data.aws_region.current.region)
  secret_prefix         = "outline-secret"

}

resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = [
    "sts.amazonaws.com"
  ]
}

# repo:Raiyan-R11@107243017/outline-on-ecs@1444651749:environment:production-infra goes to the apply role.
# repo:Raiyan-R11@107243017/outline-on-ecs@1444651749:environment:production-app goes to the app role.
# repo:Raiyan-R11@107243017/outline-on-ecs@1444651749:environment:pr goes to the plan role.

# -- trust policy -- decides WHO can become the role
# app role
resource "aws_iam_role" "github_app" {
  name = "outline-github-app"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:sub" = "${local.github_sub_prefix}:environment:production-app"
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })
}

# -- permissions policy 
# ---- inline policy -  belongs to exactly one role and is deleted with it
# ---- managed policy [aws_iam_policy] worth it when many roles share the same policy
resource "aws_iam_role_policy" "github_app" {
  name = "outline-github-app"
  role = aws_iam_role.github_app.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EcrLogin"
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      },
      {
        Sid    = "EcrPushOutline"
        Effect = "Allow"
        Action = [
          "ecr:CompleteLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:InitiateLayerUpload",
          "ecr:BatchCheckLayerAvailability",
          "ecr:PutImage",
          "ecr:BatchGetImage"
        ]
        Resource = aws_ecr_repository.app.arn
      },
      {
        Sid    = "EcsReadTaskDef"
        Effect = "Allow"
        Action = [
          "ecs:DescribeTaskDefinition"
        ]
        Resource = "*"
      },
      {
        Sid    = "EcsRegisterTaskDef"
        Effect = "Allow"
        Action = [
          "ecs:RegisterTaskDefinition"
        ]
        Resource = [
          "arn:aws:ecs:${local.region}:${local.account_id}:task-definition/${local.task_family}:*",
          "arn:aws:ecs:${local.region}:${local.account_id}:task-definition/${local.migration_task_family}:*"
        ]
      },
      {
        Sid      = "EcsRunMigration"
        Effect   = "Allow"
        Action   = "ecs:RunTask"
        Resource = "arn:aws:ecs:${local.region}:${local.account_id}:task-definition/${local.migration_task_family}:*"
        Condition = {
          ArnEquals = { "ecs:cluster" = "arn:aws:ecs:${local.region}:${local.account_id}:cluster/${local.ecs_cluster_name}" }
        }
      },
      {
        Sid      = "EcsReadMigrationTask"
        Effect   = "Allow"
        Action   = "ecs:DescribeTasks"
        Resource = "arn:aws:ecs:${local.region}:${local.account_id}:task/${local.ecs_cluster_name}/*"
      },
      {
        Sid    = "EcsDeployService"
        Effect = "Allow"
        Action = [
          "ecs:UpdateService",
          "ecs:DescribeServices"
        ]
        Resource = "arn:aws:ecs:${local.region}:${local.account_id}:service/${local.ecs_cluster_name}/${local.ecs_service_name}"
      },
      {
        Sid      = "PassEcsTaskRoles"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = "arn:aws:iam::${local.account_id}:role/${local.ecs_role_prefix}*"
        Condition = {
          StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" }
        }
      }
    ]
  })
}

# plan role
resource "aws_iam_role" "github_plan" {
  name = "outline-github-plan"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:sub" = "${local.github_sub_prefix}:environment:pr"
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })
}

# plan policy
resource "aws_iam_role_policy" "github_plan" {
  name = "outline-github-plan"
  role = aws_iam_role.github_plan.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "S3ListBucket"
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = aws_s3_bucket.tfstate.arn
      },
      {
        Sid    = "S3GetObject"
        Effect = "Allow"
        Action = [
          "s3:GetObject"
        ]
        Resource = "${aws_s3_bucket.tfstate.arn}/${local.infra_state_key}"
      },
      {
        Sid    = "S3StateLock"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = "${aws_s3_bucket.tfstate.arn}/${local.infra_state_key}.tflock"
      },
      {
        Sid    = "ReadInfra"
        Effect = "Allow"
        Action = [
          "ec2:Describe*",
          "elasticloadbalancing:Describe*",
          "route53:Get*",
          "route53:List*",
          "acm:Describe*",
          "acm:Get*",
          "acm:List*",
          "ecs:Describe*",
          "ecs:List*",
          "ecr:DescribeRepositories",
          "ecr:ListTagsForResource",
          "rds:Describe*",
          "rds:List*",
          "elasticache:Describe*",
          "elasticache:List*",
          "secretsmanager:DescribeSecret",
          "secretsmanager:GetResourcePolicy",
          "logs:Describe*",
          "logs:List*",
          "iam:GetRole",
          "iam:GetRolePolicy",
          "iam:GetPolicy",
          "iam:GetPolicyVersion",
          "iam:List*"
        ]
        Resource = "*"
      },
      {
        Sid    = "ReadAttachmentsBucket"
        Effect = "Allow"
        Action = [
          "s3:Get*",
          "s3:ListBucket"
        ]
        Resource = "arn:aws:s3:::${local.s3_attachments_bucket}"
      }
    ]
  })
}

# apply role
resource "aws_iam_role" "github_apply" {
  name = "outline-github-apply"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:sub" = "${local.github_sub_prefix}:environment:production-infra"
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })
}

# apply policy
resource "aws_iam_role_policy" "github_apply" {
  name = "outline-github-apply"
  role = aws_iam_role.github_apply.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ManageEcsRolesWithBoundary"
        Effect = "Allow"
        Action = [
          "iam:CreateRole",
          "iam:AttachRolePolicy",
          "iam:PutRolePolicy"
        ]
        Resource = "arn:aws:iam::${local.account_id}:role/${local.ecs_role_prefix}*"
        Condition = {
          StringEquals = {
            "iam:PermissionsBoundary" = aws_iam_policy.ecs_boundary.arn
          }
        }
      },
      {
        Sid    = "S3ListBucket"
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = aws_s3_bucket.tfstate.arn
      },
      {
        Sid    = "S3StateReadWrite"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject"
        ]
        Resource = "${aws_s3_bucket.tfstate.arn}/${local.infra_state_key}"
      },
      {
        Sid    = "S3StateLock"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = "${aws_s3_bucket.tfstate.arn}/${local.infra_state_key}.tflock"
      },
      {
        Sid      = "PassEcsTaskRoles"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = "arn:aws:iam::${local.account_id}:role/${local.ecs_role_prefix}*"
        Condition = {
          StringEquals = {
            "iam:PassedToService" = "ecs-tasks.amazonaws.com"
          }
        }
      },
      {
        Sid    = "ManageEcsRoleLifecycle"
        Effect = "Allow"
        Action = [
          # read
          "iam:GetRole",                  # retrieve info: arn, role's path, trust policy, etc
          "iam:GetRolePolicy",            # retrieve inline policy doc 
          "iam:ListRolePolicies",         # list NAMES of INLINE policies 
          "iam:ListAttachedRolePolicies", # list all MANAGED policies 
          # remove
          "iam:DeleteRolePolicy", # delete specified inline policy 
          "iam:DetachRolePolicy", # detach a MANAGED policy 
          "iam:DeleteRole",
          # needed by Terraform when it deletes a role
          "iam:ListInstanceProfilesForRole",
          # change
          "iam:UpdateAssumeRolePolicy", # update policy that grants IAM entity permission to assume a role
          "iam:TagRole",
          "iam:UntagRole"
        ]
        Resource = "arn:aws:iam::${local.account_id}:role/${local.ecs_role_prefix}*"
      },
      {
        Sid    = "ManageGlobalInfra"
        Effect = "Allow"
        Action = [
          "route53:*"
        ]
        Resource = "*"
      },
      {
        Sid    = "ManageRegionalInfra"
        Effect = "Allow"
        Action = [
          "acm:*",
          "ec2:*",
          "elasticache:*",
          "elasticloadbalancing:*",
          "ecs:*",
          "logs:*",
          "rds:*",
          "kms:DescribeKey"
        ]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:RequestedRegion" = local.region }
        }
      },
      # service linked roles that allow a service to call other services
      {
        Sid      = "CreateServiceLinkedRoles"
        Effect   = "Allow"
        Action   = "iam:CreateServiceLinkedRole"
        Resource = "arn:aws:iam::${local.account_id}:role/aws-service-role/*"
        Condition = {
          StringEquals = {
            "iam:AWSServiceName" = [
              "elasticloadbalancing.amazonaws.com",
              "ecs.amazonaws.com",
              "rds.amazonaws.com",
              "elasticache.amazonaws.com"
            ]
          }
        }
      },
      {
        Sid    = "ManageAttachmentsBucket"
        Effect = "Allow"
        Action = "s3:*"
        Resource = [
          "arn:aws:s3:::${local.s3_attachments_bucket}",  # bucket level
          "arn:aws:s3:::${local.s3_attachments_bucket}/*" # object level
        ]
      },
      {
        Sid    = "ManageRdsSecret"
        Effect = "Allow"
        Action = [
          "secretsmanager:CreateSecret",
          "secretsmanager:TagResource"
        ]
        Resource = "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:rds!db-*"
      }
    ]
  })
}

# apply permissions boundary
resource "aws_iam_policy" "ecs_boundary" {
  name = "outline-ecs-boundary"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrLogin"
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Sid    = "EcrPullOutline"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage"
        ]
        Resource = aws_ecr_repository.app.arn
      },
      {
        Sid    = "WriteLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "*"
      },
      {
        Sid    = "GetSecrets"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
        ]
        Resource = [
          "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:${local.secret_prefix}/*",
          "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:rds!db-*"
        ]
      },
      {
        Sid    = "ListAttachmentsBucket"
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = "arn:aws:s3:::${local.s3_attachments_bucket}"
      },
      {
        Sid    = "ReadWriteAttachments"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:PutObjectAcl",
          "s3:DeleteObject"
        ]
        Resource = "arn:aws:s3:::${local.s3_attachments_bucket}/*"
      }
    ]
  })
}
