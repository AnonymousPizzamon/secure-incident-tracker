<!-- Rejected 2026-11-25. Kept for the costing work, not as a plan. -->

# Stage 5, AWS ECS Fargate (rejected)

Not the deployment target. The next stage is local Kubernetes instead.

Rejected 2026-11-25, two reasons:

1. Duplication. My team's shopping app (ShoppingWebAppTeam9) already provisions ECR, ECS Fargate,
   RDS, CloudWatch and a GitHub OIDC deploy role in Terraform, applied. Deploying this project the
   same way by hand would re-prove the same services and add little.
2. Cost, against a project whose default end state is torn down.

Pricing, checked against vendor pages that day rather than recalled:

- this stack left running: roughly $45-55/month (Fargate ~$10, RDS db.t4g.micro ~$14, ALB ~$17,
  public IPv4 ~$7-11)
- EKS: $0.10/cluster/hour, $73.00 for 730 hours in AWS's own example, no free control plane tier.
  The fee accrues while the cluster object exists, so there is no scaled-to-zero idle state the way
  ECS has. Fatal here
- AKS on Azure for Students: control plane free, $100 credit for 12 months, no card. Cheapest real
  public cluster found, declined anyway
- DigitalOcean: free control plane, $12/month node, $12/month load balancer, declined

The deployment evidence this would have produced already exists on the shopping app, where
the same services are provisioned in Terraform and were applied.
