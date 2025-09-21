# llm_rag_deploy
This project implements a Retrieval-Augmented Generation system deployed on AWS, following best practices and industry standards. It integrates a vector database for semantic search with an LLM to provide accurate and context-aware responses.

## Infrastructure
The project infrastructure will be deployed by code, using Terraform.

The following script is used to deploy resources.
```cmd
terraform apply
```
The following script is used understand our resources deployment status.
```cmd
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=llm-rag-deploy --region sa-east-1 --output text > infrastructure.txt
```

### Tagging
The tagging strategy is based in relevant categories to track resources and costs without effort.

```terraform
locals {
  common_tags = {
    Environment = var.environment
    Owner = var.owner
    Project = var.project
    Terraform = var.isterraform
  }
}
```
All modules will have the same tags for general purpose classification, such as the project name, terraform control,  owner and deployed environment. Besides these four, we'll have a specific tag so we can even track costs/resources per module, like the following:
```terraform
module "network" {
    source = "../infrastructure/modules/network"
    tags = merge(local.common_tags, {Component = "network"})
}
```
With the example above in mind, we'll also track every module resources, suck as network, compute and storage.

### Networking
Project Connectivity Foundation is based in two private subnets inside a vpc, each private subnet have an EC2 instance inside it so our ECS task definition can have high availability if one az is down.

**VPC**
After running the deploy and the audit command, we have the following result:
- RESOURCETAGMAPPINGLIST	arn:aws:ec2:sa-east-1:<account_id>:vpc/vpc-099edb5d976c765f4
    - TAGS	Project	llm-rag-deploy
    - TAGS	Owner	machine-learning-squad
    - TAGS	Terraform	true
    - TAGS	Environment	prd
    - TAGS	Component	network
    - TAGS	Name	vpc-llm-rag-deploy-prd

**Subnets**
After running the deploy and the audit command, we have the following result:
- RESOURCETAGMAPPINGLIST	arn:aws:ec2:sa-east-1:<account_id>:subnet/subnet-0892d651176fd9b7d
    - TAGS	Project	llm-rag-deploy
    - TAGS	Owner	machine-learning-squad
    - TAGS	Terraform	true
    - TAGS	Environment	prd
    - TAGS	Component	network
    - TAGS	Name	private-subnet-llm-rag-deploy-prd-a

- RESOURCETAGMAPPINGLIST	arn:aws:ec2:sa-east-1:<account_id>:subnet/subnet-0f6ccf7d7df3f63fa
    - TAGS	Project	llm-rag-deploy
    - TAGS	Owner	machine-learning-squad
    - TAGS	Terraform	true
    - TAGS	Environment	prd
    - TAGS	Component	network
    - TAGS	Name	private-subnet-llm-rag-deploy-prd-b
