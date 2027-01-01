variable "vpc_cidr" {
  description = "VPC CIDR"
  type        = string
}

variable "availability_zones" {
  description = "VPC availability zones"
  type        = map(number)

  validation {
    condition     = length(var.availability_zones) == 2
    error_message = "Number of availability_zones must be equal to 2"
  }
}

variable "environment" {
  description = "Deployment environment"
  type        = string
}
