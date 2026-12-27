# Knobs for the single DOKS cluster this repository owns and for the Cloudflare
# tunnel in front of it. The defaults are the live configuration; nothing
# overrides them (no tfvars, no CI variables), so a change here is the change.
# Anything not listed is fixed policy in main.tf / cloudflare.tf.

variable "region" {
  type        = string
  description = "DigitalOcean region slug. DO has no Tokyo region; sgp1 is the closest one to Japan."
  default     = "sgp1"
}

variable "cluster_name" {
  type        = string
  description = "DOKS cluster name. doctl derives the kubeconfig context from it: do-<region>-<name>."
  default     = "boykush-cluster"
}

variable "kubernetes_version_prefix" {
  type        = string
  description = "Minor release to pin, trailing dot included. The patch is resolved from DO's supported list at plan time."
  default     = "1.36."

  validation {
    condition     = endswith(var.kubernetes_version_prefix, ".")
    error_message = "kubernetes_version_prefix must end with a dot (e.g. \"1.36.\"), otherwise 1.3 would also match 1.30."
  }
}

variable "node_size" {
  type        = string
  description = "Droplet size slug for the default node pool. s-2vcpu-4gb is the smallest that fits Argo CD plus the DOKS system pods."
  default     = "s-2vcpu-4gb"
}

variable "node_count" {
  type        = number
  description = "Nodes the default node pool is created with. Each is billed at the Droplet rate (s-2vcpu-4gb = $24/month); the control plane is free. After creation the count belongs to the schedule workflow, not to this value."
  default     = 1

  validation {
    condition     = var.node_count >= 1
    error_message = "node_count must be at least 1."
  }
}

variable "domain" {
  type        = string
  description = "Zone the tunnel publishes under. Also how zone_id and account_id are resolved, so it has to match the zone name in Cloudflare exactly."
  default     = "boykush.com"
}

variable "tunnel_routes" {
  type = list(object({
    subdomain = string
    service   = string
  }))
  description = "Public hostnames the tunnel serves, one per entry. service is the in-cluster URL cloudflared dials; it crosses namespaces, so it has to be the FQDN form http://<svc>.<namespace>.svc.cluster.local:<port>."

  default = [
    # The MCP servers are reached through agentgateway, which tells them apart
    # by Host (applications/agentgateway/config.yaml).
    {
      subdomain = "wiki-mcp"
      service   = "http://agentgateway.agentgateway.svc.cluster.local:3000"
    },
    {
      subdomain = "adr-mcp"
      service   = "http://agentgateway.agentgateway.svc.cluster.local:3000"
    },
    {
      subdomain = "livt-mcp"
      service   = "http://agentgateway.agentgateway.svc.cluster.local:3000"
    },
    {
      subdomain = "backstage"
      service   = "http://backstage.backstage.svc.cluster.local:7007"
    },
    {
      subdomain = "argocd"
      service   = "http://argocd-server.argocd.svc.cluster.local:80"
    },
    {
      subdomain = "jaeger"
      service   = "http://jaeger.jaeger.svc.cluster.local:16686"
    },
    # Not public: Access is in front of these (access.tf), and agentgateway
    # checks the JWT it adds.
    {
      subdomain = "finlake-mcp"
      service   = "http://agentgateway.agentgateway.svc.cluster.local:3000"
    },
    {
      subdomain = "jaeger-mcp"
      service   = "http://agentgateway.agentgateway.svc.cluster.local:3000"
    },
    {
      subdomain = "catalog-mcp"
      service   = "http://agentgateway.agentgateway.svc.cluster.local:3000"
    },
    # The way in for a workflow, which has no browser to log in with. Access is
    # not in front of it: agentgateway checks the run's own OIDC token.
    {
      subdomain = "catalog-mcp-ci"
      service   = "http://agentgateway.agentgateway.svc.cluster.local:3000"
    },
  ]

  validation {
    condition     = length(var.tunnel_routes) == length(distinct([for route in var.tunnel_routes : route.subdomain]))
    error_message = "Each subdomain can appear once: a second entry would collide on the DNS record."
  }
}

variable "access_owner_email" {
  type        = string
  sensitive   = true
  description = "The owner's address: the one Cloudflare Access lets through (access.tf), and where the AWS budget alerts go (aws.tf). Kept out of this public repository: it sits in Parameter Store at /secrets/owner/email, which CI reads into TF_VAR_access_owner_email."

  # An empty value would plan cleanly into a policy that admits no one.
  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+$", var.access_owner_email))
    error_message = "access_owner_email must be an email address; check /secrets/owner/email."
  }
}

# Lands in the state, as the provider has no write-only form of it. Unlike what
# aws.tf keeps out of state, it opens nothing alone (GitHub hands its codes only
# to the Access callback), and whoever can read state or CI already holds more:
# the tunnel token, or an API token that rewrites Access outright.
variable "access_github_client_secret" {
  type        = string
  sensitive   = true
  description = "Client secret of the GitHub OAuth App that Access logs in through (access.tf). It sits in Parameter Store at /secrets/github/access-login, which CI reads into TF_VAR_access_github_client_secret."

  # An empty value or a pasted line break would plan cleanly and fail only at
  # login.
  validation {
    condition     = can(regex("^\\S+$", var.access_github_client_secret))
    error_message = "access_github_client_secret must be one word with no whitespace; check /secrets/github/access-login."
  }
}

variable "aws_region" {
  type        = string
  description = "Region the Claude Code token and the IAM identities live in. IAM is global; the region only decides where Parameter Store keeps the value."
  default     = "ap-northeast-1"
}

variable "github_owner" {
  type        = string
  description = "Account the trusted repositories belong to. It is the owner half of the sub claim (repo:<owner>/<repo>:*), so it has to match GitHub exactly."
  default     = "boykush"
}

variable "github_owner_id" {
  type        = number
  description = "Numeric id of the owner, as GitHub writes it into the immutable sub claim. Unlike the name it never changes, so pinning it is what keeps a recycled name from matching."
  default     = 23194090
}

variable "claude_code_parameter_name" {
  type        = string
  description = "Parameter Store path holding the Claude Code OAuth token. The value is written with the CLI, never by Terraform."
  default     = "/claude-code/oauth-token"

  validation {
    condition     = startswith(var.claude_code_parameter_name, "/")
    error_message = "claude_code_parameter_name must start with a slash: the ARN is built by appending it to :parameter."
  }
}

variable "claude_code_repositories" {
  type        = list(string)
  description = "Repositories whose workflows may read the Claude Code token. Adding one here is the whole of onboarding it; nothing is set on the repository itself."

  default = [
    "adr",
    "backstage-app",
    "boykush",
    "chrome-spaces",
    "dotfiles",
    "finlake",
    "infrastructure-as-code",
    "livt",
    "livw",
    "renovate-runner",
    "scraps",
    "wiki",
    "workflows",
  ]

  validation {
    condition     = length(var.claude_code_repositories) == length(distinct(var.claude_code_repositories))
    error_message = "Each repository can appear once: a duplicate only lengthens the trust policy."
  }
}

variable "secrets_parameter_path" {
  type        = string
  description = "Parameter Store path holding secrets, as <path>/<issuer>/<name> (e.g. digitalocean/cluster). The values are written with `mise run secret:write`, never by Terraform."
  default     = "/secrets"

  validation {
    condition     = startswith(var.secrets_parameter_path, "/") && !endswith(var.secrets_parameter_path, "/")
    error_message = "secrets_parameter_path must start with a slash and not end with one: the ARN is built by appending it to :parameter."
  }
}

variable "secret_readers" {
  type = map(object({
    repository = string
    # Trust main only. Right for anything that runs on schedule or dispatch; a
    # reader a pull request needs (a plan) must leave it false.
    main_only = bool
    # Names under secrets_parameter_path; none for a role that only needs the state.
    secrets = list(string)
  }))
  description = "Workflows other than this repository's Terraform that read secrets, each through a role of its own named github-actions-secrets-<key>. This repository's Terraform reads with the role it applies with."
  default = {
    github-management-terraform = {
      repository = "github-management"
      main_only  = false
      secrets    = []
    }
    # Node pool park, resume and status, and finlake sync: doctl on schedule or
    # dispatch, never on a pull request.
    infrastructure-as-code-doctl = {
      repository = "infrastructure-as-code"
      main_only  = true
      secrets    = ["digitalocean/cluster"]
    }
  }
}

variable "cluster_secrets_parameter_path" {
  type        = string
  description = "Parameter Store path External Secrets Operator may read. Each ExternalSecret names its parameters in full; by convention they are <path>/<namespace>/<secret>/<key>. The values are written with the CLI, never by Terraform."
  default     = "/cluster-secrets"

  validation {
    condition     = startswith(var.cluster_secrets_parameter_path, "/") && !endswith(var.cluster_secrets_parameter_path, "/")
    error_message = "cluster_secrets_parameter_path must start with a slash and not end with one: the ARN is built by appending it to :parameter."
  }
}

variable "external_secrets_credential_parameter_path" {
  type        = string
  description = "Parameter Store path holding the operator's own access key, as <path>/access-key-id and <path>/secret-access-key. Outside cluster_secrets_parameter_path, so the key cannot read itself."
  default     = "/external-secrets"

  validation {
    condition     = startswith(var.external_secrets_credential_parameter_path, "/") && !endswith(var.external_secrets_credential_parameter_path, "/")
    error_message = "external_secrets_credential_parameter_path must start with a slash and not end with one: the ARN is built by appending it to :parameter."
  }
}

variable "github_apps" {
  type = list(object({
    name         = string
    repositories = list(string)
    # Trusts only runs of each repository's main branch. A run a pull request
    # wakes executes that branch's own copy of the workflows, so trusting every
    # ref hands the signature to whatever can push a branch there.
    main_only = optional(bool, false)
    # Trusts these repositories too, each only from its main branch, whatever main_only
    # says of the others.
    main_repositories = optional(list(string), [])
    # Also trusts a run Dependabot wakes in any of the owner's repositories, but only
    # inside this reusable workflow of boykush/workflows, which neither checks out nor
    # runs the pull request's code. Its path in that repository; null for none.
    dependabot_workflow = optional(string)
    # Also trusts a run of this workflow file, by its path, on the main branch of any
    # of the owner's repositories: only what was merged there runs. null for none.
    main_workflow = optional(string)
  }))
  description = "GitHub Apps whose private key is imported into KMS, each with the repositories whose workflows may sign as it. What a repository is trusted with is the signature, never the key."

  default = [
    {
      name         = "boykush-github-management"
      repositories = ["github-management"]
    },
    {
      name         = "boykush-renovate-app"
      repositories = ["renovate-runner"]
    },
    # renovate-runner, whose sweep approves Renovate's automerge-labelled PRs
    # across the owner's repositories, and livt, whose collect station approves
    # the report PR it has just opened; each only from its main branch. The
    # owner's own PRs get their approval from ai-review as the Claude GitHub
    # App, or go in through the owner's bypass.
    # Dependabot's security updates are approved by dependabot-merge.
    {
      name                = "boykush-pr-approver"
      repositories        = ["renovate-runner", "livt"]
      main_only           = true
      dependabot_workflow = ".github/workflows/dependabot-merge.yml"
    },
    # Writes to a repository its workflow is not running in — pushing a branch
    # and opening a pull request that, unlike one from GITHUB_TOKEN, starts the
    # checks a ruleset requires. Its permissions stay at contents and
    # pull-requests: a shared write credential that accretes them is a master
    # key. The list is who may sign; where a write lands is where it is installed.
    # dependabot-merge turns on auto-merge with it too. livw's gh-aw implementer opens
    # its pull request with it, from main, where an issue's label starts it.
    {
      name                = "boykush-repo-writer"
      repositories        = ["livt", "scraps"]
      main_repositories   = ["livw"]
      dependabot_workflow = ".github/workflows/dependabot-merge.yml"
      # Tells github-management that a Dependabot pull request was merged; the
      # caller is fanned out by github-management.
      main_workflow = ".github/workflows/dependabot-merged.yml"
    },
    # Unlike the others, owned by the boykush-org organization, not the boykush
    # account, and installed only there: a user's Project cannot be written from a
    # workflow without a PAT. livw's workflows add issues to the organization's
    # Project and set their Status. Its permissions stay at organization projects,
    # like the other single-purpose Apps here.
    {
      name         = "boykush-projects"
      repositories = ["livw"]
      main_only    = true
    },
  ]

  validation {
    condition     = length(var.github_apps) == length(distinct([for app in var.github_apps : app.name]))
    error_message = "Each app name can appear once: it names the key, its alias and the role."
  }
}

variable "anthropic_organization_id" {
  type        = string
  description = "Claude Console organization the Anthropic resources belong to, and whose API credits they spend."
  default     = "6d74971d-2f41-4bd7-83d8-a9ce4749f08a"
}

variable "anthropic_terraform_rule_id" {
  type        = string
  description = "Federation rule this repository's CI applies with (org:admin). Made by hand in the Console, the only place that can; .github/workflows/terraform.yml names it too."
  default     = "fdrl_01H2NjbAtaqh9XgyJztVnY3h"
}

variable "livw_repository_id" {
  type        = number
  description = "Numeric id of boykush/livw, as GitHub writes it into the repository_id claim."
  default     = 1499400001
}
