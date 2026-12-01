locals {
  common_tags = merge(
    {
      ManagedBy = "Terraform"
      Project   = var.name_prefix
      Solution  = "deepseek-personal-site"
    },
    var.tags
  )
}
