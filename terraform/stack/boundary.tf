# ---------------------------------------------------------------------------
# Fleet-wide permissions boundary, attached to every per-project IAM role
# (not to platform-admin itself -- platform-admin creates and heals this
# boundary and every bounded role, so bounding it too would be circular).
# No per-project role, however its own policy is written, can ever exceed
# what this boundary allows.
#
# Fixed monthly cost: $0 -- IAM policies are free.
# ---------------------------------------------------------------------------

locals {
  project_role_boundary_name = "fleet-project-role-boundary"
  project_role_boundary_arn  = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/${local.project_role_boundary_name}"
}

#tfsec:ignore:aws-iam-no-policy-wildcards
data "aws_iam_policy_document" "project_role_boundary" {
  #checkov:skip=CKV_AWS_356:AllowBaseline intentionally grants the ceiling; every statement below narrows it, and the boundary's safety comes from the Deny statements, not from avoiding Allow "*".

  statement {
    sid       = "AllowBaseline"
    effect    = "Allow"
    actions   = ["*"]
    resources = ["*"]
  }

  statement {
    sid    = "DenyAccountAndOrgLevel"
    effect = "Deny"
    actions = [
      "organizations:*",
      "account:*",
      "iam:CreateUser",
      "iam:*VirtualMFADevice",
      "iam:*AccountPasswordPolicy",
      "iam:Create*OpenIDConnectProvider",
      "iam:*SAMLProvider",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "DenyEscapingTheBoundary"
    effect = "Deny"
    actions = [
      "iam:CreateRole",
      "iam:PutRolePolicy",
      "iam:AttachRolePolicy",
      "iam:DeleteRolePermissionsBoundary",
    ]
    resources = ["*"]
    condition {
      test     = "StringNotEquals"
      variable = "iam:PermissionsBoundary"
      values   = [local.project_role_boundary_arn]
    }
  }

  statement {
    sid    = "DenyUnscopableDestruction"
    effect = "Deny"
    actions = [
      "s3:DeleteBucket",
      "s3:PutBucketPolicy",
      "dynamodb:DeleteTable",
      "rds:Delete*",
      "ec2:TerminateInstances",
      "iam:DeleteRole*",
      "cloudtrail:DeleteTrail",
      "cloudtrail:StopLogging",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "DenyMutatingOtherProjectsTaggedResources"
    effect = "Deny"
    actions = [
      "dynamodb:PutItem",
      "dynamodb:UpdateItem",
      "dynamodb:DeleteItem",
      "lambda:UpdateFunctionCode",
      "lambda:DeleteFunction",
      "s3:DeleteObject*",
    ]
    resources = ["*"]
    condition {
      test     = "StringNotEqualsIfExists"
      variable = "aws:ResourceTag/Project"
      values   = ["$${aws:PrincipalTag/Project}"]
    }
  }
}

resource "aws_iam_policy" "project_role_boundary" {
  name        = local.project_role_boundary_name
  description = "Permissions boundary attached to every per-project IAM role. Defense in depth: caps what a role can do even if its own policy is too broad."
  policy      = data.aws_iam_policy_document.project_role_boundary.json

  tags = module.tags.tags
}
