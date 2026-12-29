module "eks" {
  source             = "terraform-aws-modules/eks/aws"
  version            = "21.31.0"
  name               = local.cluster_name
  kubernetes_version = var.kubernetes_version
  subnet_ids         = module.vpc.private_subnets

  enable_irsa = true

  addons = {
    # CoreDNS is pinned to EC2 by default. Without computeType = "Fargate" its pods
    # stay Pending on a Fargate-only cluster and the add-on never becomes ACTIVE.
    coredns = {
      configuration_values = jsonencode({
        computeType = "Fargate"
      })
    }
    # These are DaemonSets, which don't run on Fargate (each Fargate pod gets its own
    # networking and kube-proxy), so they show 0 pods. Kept so EC2 nodes can be added later.
    kube-proxy = {}
    vpc-cni    = {}
  }

  tags = {
    cluster = "demo-fargate"
  }

  vpc_id = module.vpc.vpc_id

  endpoint_public_access = true

  # Gives cluster admin to whichever IAM identity runs `terraform apply`.
  enable_cluster_creator_admin_permissions = true

  # Fargate pods use the cluster primary security group that EKS creates, so the extra
  # cluster and node security groups this module would otherwise create go unused.
  create_security_group      = false
  create_node_security_group = false

  # A pod runs on Fargate only if its namespace matches a profile selector; pods in any
  # other namespace stay Pending. Profiles use the private subnets above (Fargate requires
  # private subnets; images are pulled through the NAT gateway).
  fargate_profiles = {
    kube-system = {
      selectors = [{ namespace = "kube-system" }]
    }
    default = {
      selectors = [{ namespace = "default" }]
    }
  }
}
