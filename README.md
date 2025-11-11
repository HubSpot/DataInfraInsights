# DataInfraInsights

A collection of AI prompts and tools for analyzing and optimizing data infrastructure operations.

## Overview

This repository contains prompt templates and utilities for leveraging AI to gain insights into database performance, query optimization, and data infrastructure management.

## Structure

- `ai-prompts/` - Collection of AI prompt templates for various data infrastructure analysis tasks
- `demos/` - Practical demonstration environments for data infrastructure monitoring and analysis

## AI Prompts

### MySQL Slow Query Analysis

The `one-shot-slow-query-analysis-prompt-template.j2` provides a template for analyzing slow MySQL queries. This prompt helps engineers filter out non-actionable suggestions and focus on practical optimizations.

## Demos

### Vitess CH-benCHmark Demo

The `demos/vitess-chbench/` directory contains a complete demonstration environment for monitoring Vitess cluster performance with CH-benCHmark workloads. This demo includes:

- Vitess cluster deployment with performance_schema digest metrics collection
- Prometheus and Grafana monitoring stack with curated dashboards
- Automated CH-benCHmark load generation and schema initialization
- Complete testing and validation framework

See [demos/vitess-chbench/README.md](demos/vitess-chbench/README.md) for full documentation and deployment instructions.

## Usage

The prompt templates use Jinja2 syntax and can be integrated with AI-powered analysis tools to provide structured, actionable insights for database performance issues.
