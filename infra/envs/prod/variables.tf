variable "vpc_cidr" {
  description = "VPC CIDR"
  type        = string
}

variable "availability_zones" {
  description = "VPC availability zones"
  type        = map(number)
}

variable "environment" {
  description = "Deployment environment"
  type        = string
}
