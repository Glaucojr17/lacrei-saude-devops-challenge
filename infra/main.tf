terraform {
  required_version = ">= 1.8, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
  default_tags {
    tags = {
      Project     = "lacrei-devops-challenge"
      Environment = "demo"
    }
  }
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "alb_dimension" {
  description = "Sufixo ARN do ALB: app/nome/id. Vazio desabilita o alarme."
  type        = string
  default     = ""
}

resource "aws_ecr_repository" "api" {
  name                 = "lacrei-health"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false
  image_scanning_configuration {
    scan_on_push = true
  }
  encryption_configuration {
    encryption_type = "AES256"
  }
}

resource "aws_cloudwatch_log_group" "api" {
  name              = "/ecs/lacrei-health"
  retention_in_days = 14
}

resource "aws_sns_topic" "alerts" {
  name = "lacrei-health-alerts"
}

resource "aws_cloudwatch_metric_alarm" "target_errors" {
  count               = var.alb_dimension == "" ? 0 : 1
  alarm_name          = "lacrei-health-target-5xx"
  alarm_description   = "Cinco ou mais erros 5xx de targets em dois períodos de um minuto"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 2
  datapoints_to_alarm = 2
  threshold           = 5
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  dimensions = {
    LoadBalancer = var.alb_dimension
  }
  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

output "repository_url" {
  value = aws_ecr_repository.api.repository_url
}

output "log_group" {
  value = aws_cloudwatch_log_group.api.name
}

output "alerts_topic_arn" {
  value = aws_sns_topic.alerts.arn
}
