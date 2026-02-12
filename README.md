# Agnos DevOps Candidate Assignment

A production-ready DevOps implementation featuring a microservices architecture with high availability, reliability, and observability.

## Table of Contents

1. [Overview](#overview)
2. [Architecture](#architecture)
3. [System Components](#system-components)
4. [Setup Instructions](#setup-instructions)
5. [Deployment](#deployment)
6. [Monitoring & Observability](#monitoring--observability)
7. [Failure Scenarios & Handling](#failure-scenarios--handling)
8. [Security Considerations](#security-considerations)
9. [Troubleshooting](#troubleshooting)

## Overview

This assignment demonstrates a complete DevOps setup with:
- **API Service**: Simple HTTP service with health checks
- **Background Worker**: Asynchronous task processing with built-in retry logic
- **Docker**: Multi-stage builds optimized for DEV, UAT, and PROD environments
- **Kubernetes**: High-availability deployment with auto-scaling and resilience patterns
- **CI/CD**: Automated pipeline with linting, testing, security scanning, and deployment
- **Monitoring**: Structured JSON logging for observability and alerting
- **Reliability**: Comprehensive error handling, graceful degradation, and failure scenarios

## Architecture

### System Design

```
┌─────────────────────────────────────────────────────────────┐
│                    External Load Balancer                     │
└──────────────────────────┬──────────────────────────────────┘
                           │
        ┌──────────────────┴──────────────────┐
        │                                     │
┌───────▼────────────────────┐   ┌──────────▼─────────────────┐
│   API Service (Replicas)   │   │  Background Worker (Reps)   │
│  ┌────────────────────┐    │   │  ┌──────────────────┐      │
│  │ Pod 1: 5000/HTTP  │    │   │  │ Pod 1: Worker    │      │
│  └────────────────────┘    │   │  └──────────────────┘      │
│  ┌────────────────────┐    │   │  ┌──────────────────┐      │
│  │ Pod 2: 5000/HTTP  │    │   │  │ Pod 2: Worker    │      │
│  └────────────────────┘    │   │  └──────────────────┘      │
│  ┌────────────────────┐    │   │                            │
│  │ Pod 3: 5000/HTTP  │    │   └────────────────────────────┘
│  └────────────────────┘    │
└────────────────────────────┘

Features:
- HPA (Horizontal Pod Autoscaler) scales based on CPU/Memory
- Pod Anti-Affinity spreads pods across nodes
- Pod Disruption Budgets ensure minimum availability
- Liveness & Readiness probes for health management
- Network Policies for security
```

### Component Interactions

1. **API Service**
   - Exposes `/health` endpoint for health checks
   - Exposes `/metrics` endpoint for monitoring metrics
   - Structured JSON logging to stdout and `/var/log/app.log`

2. **Background Worker**
   - Runs continuously in background
   - Updates timestamps of today's records every 60 seconds
   - Implements exponential backoff retry logic (up to 3 attempts)
   - Structured JSON logging to stdout and `/var/log/worker.log`

3. **Kubernetes Orchestration**
   - Manages Service discovery via Kubernetes Services
   - Auto-scaling via HPA based on metrics
   - Self-healing via auto-restart on failure
   - Rolling updates for zero-downtime deployments

## System Components

### API Service (`src/api.py`)

**Purpose**: Handles HTTP requests and provides health checks

**Key Features**:
- Flask-based REST API
- Environment-aware configuration (DEV/UAT/PROD)
- Structured JSON logging with timestamps
- Health check endpoint: `GET /health`
- Metrics endpoint: `GET /metrics`
- Graceful error handling with appropriate HTTP status codes
- Rotating log files to prevent disk space issues

**Endpoints**:
```
GET /health
  Response: {
    "status": "healthy",
    "timestamp": "2024-02-11T10:30:45.123456",
    "environment": "PROD",
    "service": "api"
  }

GET /metrics
  Response: {
    "timestamp": "2024-02-11T10:30:45.123456",
    "requests_total": 0,
    "error_count": 0,
    "average_latency_ms": 0.0
  }
```

### Background Worker (`src/worker.py`)

**Purpose**: Processes asynchronous background tasks

**Key Features**:
- Configurable worker interval (default: 60 seconds)
- Built-in retry logic with exponential backoff
- Structured JSON logging with task tracking
- Graceful shutdown handling
- Task failure tracking and logging

**Behavior**:
- Runs continuously processing batches of tasks
- Retries failed tasks up to 3 times with exponential backoff
- Logs detailed information about each task attempt
- Handles graceful shutdown on SIGTERM

### Dockerfiles

#### `Dockerfile` (API Service)
- **Multi-stage build**: Reduces image size
- **Environment-specific builds**: DEV, UAT, PROD with different configurations
- **Security**: Non-root user in PROD, read-only filesystem where possible
- **Health checks**: Built-in Docker HEALTHCHECK command

Build targets:
```bash
# DEV environment (with debug logging)
docker build --target dev -t agnos-api:dev .

# UAT environment (normal logging)
docker build --target uat -t agnos-api:uat .

# PROD environment (minimal logging, security hardened)
docker build --target prod -t agnos-api:prod .
```

#### `Dockerfile.worker` (Background Worker)
- Optimized for background processing
- No health check exposed (appropriate for background service)
- Minimal runtime dependencies

### Docker Compose (Optional for local testing)

```yaml
version: '3.8'

services:
  api:
    build:
      context: .
      dockerfile: Dockerfile
      target: dev
    ports:
      - "5000:5000"
    environment:
      ENV: DEV
      LOG_LEVEL: DEBUG
    volumes:
      - ./logs:/var/log

  worker:
    build:
      context: .
      dockerfile: Dockerfile.worker
      args:
        ENV: DEV
    environment:
      ENV: DEV
      LOG_LEVEL: DEBUG
      WORKER_INTERVAL: 30
```

## Kubernetes Components (`k8s/manifest.yaml`)

### 1. Namespace
- `agnos-app`: Isolated namespace for all application resources

### 2. ConfigMap & Secrets
- **ConfigMap**: Environment variables (ENV, LOG_LEVEL, etc.)
- **Secret**: Sensitive data (API keys, tokens)

### 3. Deployments

#### API Deployment
- 3 replicas for high availability
- CPU/Memory requests and limits
- Liveness probe (restarts unhealthy pods)
- Readiness probe (removes unhealthy pods from traffic)
- Pod anti-affinity spreads pods across nodes
- Graceful shutdown period: 30 seconds

#### Worker Deployment
- 2 replicas for load distribution
- Background task processing
- Same resource management and affinity rules as API

### 4. Services
- **ClusterIP Service**: Internal service discovery for API
- Exposes port 80 → 5000 internally

### 5. Horizontal Pod Autoscaler (HPA)
- **API HPA**: Scales 3-10 replicas based on CPU (70%) and Memory (80%)
- **Worker HPA**: Scales 2-5 replicas based on CPU (75%)
- Gradual scale-up and conservative scale-down

### 6. Network Policies
- Restricts ingress traffic to API pods
- Controls egress (DNS, specific ports)
- Pod-to-pod communication within namespace

### 7. Pod Disruption Budgets (PDB)
- **API PDB**: Minimum 2 available pods during maintenance
- **Worker PDB**: Minimum 1 available pod during maintenance
- Prevents accidental downtime during cluster operations

## Setup Instructions

### Prerequisites

- **Docker**: v20.10+
- **Kubernetes**: v1.20+ (for testing) or kubectl configured
- **Git**: for version control
- **Python**: v3.11+ (for local testing)
- **Docker Compose**: v1.29+ (optional, for local container testing)

### Local Development Setup

#### 1. Clone Repository
```bash
git clone <repository-url>
cd Assignment_1
```

#### 2. Install Python Dependencies
```bash
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate
pip install -r requirements.txt
pip install pytest pytest-cov pylint flake8 black isort
```

#### 3. Run Locally (Without Docker)
```bash
# Terminal 1: Run API service
export ENV=DEV
export LOG_LEVEL=DEBUG
python src/api.py

# Terminal 2: Run worker service
export ENV=DEV
export LOG_LEVEL=DEBUG
export WORKER_INTERVAL=30
python src/worker.py
```

#### 4. Test the API
```bash
# Check health
curl http://localhost:5000/health

# Check metrics
curl http://localhost:5000/metrics
```

### Docker Setup

#### 1. Build Images

```bash
# Build API image
docker build --target prod -t agnos-api:latest .

# Build Worker image
docker build -f Dockerfile.worker --build-arg ENV=PROD -t agnos-worker:latest .
```

#### 2. Verify Images
```bash
docker images | grep agnos
```

#### 3. Run Containers
```bash
# Run API container
docker run -d \
  --name agnos-api \
  -p 5000:5000 \
  -e ENV=PROD \
  -e LOG_LEVEL=INFO \
  agnos-api:latest

# Run Worker container
docker run -d \
  --name agnos-worker \
  -e ENV=PROD \
  -e LOG_LEVEL=INFO \
  -e WORKER_INTERVAL=60 \
  agnos-worker:latest

# Verify containers
docker ps
```

#### 4. Check Logs
```bash
# API logs
docker logs agnos-api

# Worker logs
docker logs agnos-worker

# Follow logs
docker logs -f agnos-api
```

### Kubernetes Setup

#### 1. Create Namespace
```bash
kubectl apply -f k8s/manifest.yaml
```

#### 2. Verify Deployment
```bash
# Check namespace
kubectl get namespace agnos-app

# Check deployments
kubectl get deployments -n agnos-app

# Check pods
kubectl get pods -n agnos-app

# Check services
kubectl get svc -n agnos-app

# Check HPA status
kubectl get hpa -n agnos-app
```

#### 3. Port Forward for Testing
```bash
# API service
kubectl port-forward -n agnos-app svc/api-service 8080:80

# Test from another terminal
curl http://localhost:8080/health
```

#### 4. Monitor Deployment
```bash
# Watch pod status
kubectl get pods -n agnos-app --watch

# Check HPA scaling
kubectl get hpa -n agnos-app --watch

# View events
kubectl get events -n agnos-app --sort-by='.lastTimestamp'
```

#### 5. Check Logs
```bash
# API logs
kubectl logs -n agnos-app deployment/api-deployment

# Follow API logs
kubectl logs -n agnos-app deployment/api-deployment -f

# Worker logs
kubectl logs -n agnos-app deployment/worker-deployment

# Previous logs (after crash)
kubectl logs -n agnos-app <pod-name> --previous
```

#### 6. Debugging
```bash
# Describe pod (shows events, conditions, resource usage)
kubectl describe pod -n agnos-app <pod-name>

# Exec into pod
kubectl exec -it -n agnos-app <pod-name> -- /bin/bash

# Check resource usage
kubectl top pods -n agnos-app
kubectl top nodes
```

## Deployment

### CI/CD Pipeline `.github/workflows/ci-cd.yaml`

The pipeline includes:

1. **Lint Stage**
   - flake8: Code style and error checking
   - black: Code formatting
   - isort: Import sorting

2. **Test Stage**
   - pytest: Unit tests
   - Coverage reporting

3. **Build Stage**
   - Docker build for API and Worker images
   - Multi-stage builds for size optimization
   - Environment-specific builds

4. **Security Scan Stage**
   - Trivy: Container image vulnerability scanning
   - Bandit: Python security check

5. **Deploy Stages**
   - DEV deployment on develop branch
   - PROD deployment on main branch

### Manual Deployment

#### To Kubernetes Cluster
```bash
# Apply manifest to cluster
kubectl apply -f k8s/manifest.yaml

# Update image after build
kubectl set image deployment/api-deployment \
  -n agnos-app \
  api=agnos-api:v1.2.3 \
  --record

# Verify rollout
kubectl rollout status deployment/api-deployment -n agnos-app

# Rollback if needed
kubectl rollout undo deployment/api-deployment -n agnos-app
```

## Monitoring & Observability

### Structured JSON Logging

All services output structured JSON logs for easy parsing and analysis:

```json
{
  "timestamp": "2024-02-11T10:30:45.123456",
  "level": "INFO",
  "logger": "api-service",
  "message": "Health check successful",
  "environment": "PROD"
}
```

### Metrics Collection

Prometheus-compatible metrics endpoint:
- Request total count
- Error count
- Average latency

### Log Locations
- **API**: `/var/log/app.log` (rotated)
- **Worker**: `/var/log/worker.log` (rotated)
- **Docker**: stdout/stderr accessible via `docker logs`
- **Kubernetes**: Pod logs via `kubectl logs`

### Monitoring Setup (Recommended)

#### Prometheus Configuration
```yaml
# Add to prometheus.yml
scrape_configs:
  - job_name: 'agnos-api'
    kubernetes_sd_configs:
      - role: pod
        namespaces:
          names:
            - agnos-app
    relabel_configs:
      - source_labels: [__meta_kubernetes_pod_label_app]
        action: keep
        regex: api
```

#### Alerting Rules (Example)
```yaml
groups:
  - name: agnos-alerts
    rules:
      - alert: APIUnhealthy
        expr: up{job="agnos-api"} == 0
        for: 5m
        
      - alert: HighErrorRate
        expr: rate(errors_total[5m]) > 0.05
        
      - alert: HighLatency
        expr: histogram_quantile(0.95, request_latency) > 1000
```

## Failure Scenarios & Handling

### Scenario 1: API Crashes During Peak Hours

**Problem**: API service fails due to high load or resource exhaustion

**Handling Mechanisms**:

1. **Deployment Replicas**
   - Multiple API replicas (3 in production)
   - Other replicas continue serving traffic
   - Failed pod is automatically restarted

2. **Liveness Probe**
   ```yaml
   livenessProbe:
     httpGet:
       path: /health
       port: 5000
     initialDelaySeconds: 15
     periodSeconds: 20
     failureThreshold: 3  # Restart after 3 failures
   ```

3. **Readiness Probe**
   ```yaml
   readinessProbe:
     httpGet:
       path: /health
       port: 5000
     initialDelaySeconds: 10
     periodSeconds: 10
     failureThreshold: 2  # Stop routing traffic after 2 failures
   ```

4. **Horizontal Pod Autoscaler**
   - Automatically scales API replicas when CPU > 70%
   - Can scale up to 10 replicas
   - Handles sustained load gracefully

5. **Resource Limits**
   - Memory: 512Mi limit (requests: 256Mi)
   - CPU: 500m limit (requests: 250m)
   - Prevents single pod from consuming all cluster resources

**Recovery**:
- Failed pods are restarted automatically
- Traffic is rerouted to healthy pods
- HPA scales up additional replicas
- Cluster stabilizes as new pods become ready

### Scenario 2: Worker Fails and Infinitely Retries

**Problem**: Worker task fails and retry logic causes infinite loop

**Handling Mechanisms**:

1. **Bounded Retry Logic**
   ```python
   max_retries = 3  # Configurable
   retry_count = 0
   while retry_count < max_retries:
       try:
           execute_task()
           status = 'completed'
           return True
       except Exception as e:
           retry_count += 1
           if retry_count < max_retries:
               wait_time = 2 ** retry_count  # Exponential backoff
               time.sleep(wait_time)
           else:
               status = 'failed'
               return False
   ```

2. **Exponential Backoff**
   - 1st retry: 2 seconds
   - 2nd retry: 4 seconds
   - 3rd retry: 8 seconds
   - Reduces load on failing resource

3. **Task Tracking**
   - Each task has unique ID
   - Status tracked as: pending → completed/failed
   - Failed tasks logged with full context

4. **Graceful Degradation**
   - After max retries, task is marked as failed
   - Worker continues with next batch
   - No infinite loops or resource exhaustion

5. **Monitoring**
   - Failed tasks logged with error details
   - Alerts can be set on repeated failures
   - Structured logs enable troubleshooting

**Recovery**:
- Manual task replay via job execution
- Administrator intervention if systematic failures
- Dead-letter queue pattern (future enhancement)

### Scenario 3: Bad Deployment is Released

**Problem**: Buggy code deployed to production

**Prevention Mechanisms**:

1. **Linting & Testing**
   - Automated flake8, black, isort checks
   - Unit tests must pass
   - Code review before merge (if configured in GitHub)

2. **Security Scanning**
   - Trivy scans for container vulnerabilities
   - Bandit checks Python security issues
   - Scan results block merge if critical issues found

3. **Staged Deployment**
   - DEV environment on develop branch
   - PROD environment on main branch
   - Merge request process catches issues early

4. **Health Checks**
   - Liveness and readiness probes detect unhealthy deployments
   - Bad code fails health checks
   - Traffic is immediately rerouted

5. **Gradual Rollout**
   - Can use canary deployments (future enhancement)
   - Rolling updates ensure some pods remain healthy
   - Minimum replica availability enforced via PDB

**Recovery**:
```bash
# Immediate rollback
kubectl rollout undo deployment/api-deployment -n agnos-app

# Previous version resurfaces
kubectl rollout status deployment/api-deployment -n agnos-app

# Check rollback history
kubectl rollout history deployment/api-deployment -n agnos-app
```

### Scenario 4: Kubernetes Node Fails

**Problem**: Worker node crashes, taking all pods on it offline

**Handling Mechanisms**:

1. **Pod Disruption Budgets**
   - API: Minimum 2 replicas must stay available
   - Worker: Minimum 1 replica must stay available
   - Cluster scheduler respects these constraints

2. **Pod Anti-Affinity**
   ```yaml
   affinity:
     podAntiAffinity:
       preferredDuringSchedulingIgnoredDuringExecution:
         - weight: 100
           podAffinityTerm:
             labelSelector:
               matchExpressions:
                 - key: app
                   operator: In
                   values: [api]
             topologyKey: kubernetes.io/hostname
   ```
   - Spreads pods across different nodes
   - Even if one node fails, others remain online

3. **Self-Healing**
   - Kubernetes detects node failure (within 5 minutes typically)
   - Pods are rescheduled to healthy nodes
   - ReplicaSet ensures desired replica count

4. **Graceful Termination**
   - terminationGracePeriodSeconds: 30
   - Pods get time to finish requests
   - No abrupt disconnections

5. **Persistent State**
   - For stateless services, pod loss is acceptable
   - For stateful services (future): use StatefulSets + PVC

**Recovery**:
- Kubernetes automatically reschedules pods
- New pods are created on healthy nodes
- Service continues with reduced capacity temporarily
- HPA can scale up to compensate

### General Resilience Patterns

#### Circuit Breaker Pattern
```python
# In future version:
from pybreaker import CircuitBreaker

breaker = CircuitBreaker(fail_max=5, reset_timeout=60)

@breaker
def call_external_service():
    return requests.get('http://external-api')
```

#### Bulkhead Pattern
- Resource isolation via Pod limits
- Prevents one service from starving others

#### Timeout Strategy
- API requests: 10-30 second timeout
- Worker tasks: 5 minute timeout
- DB queries: 5 second timeout

#### Fallback Strategy
- Return cached data if service unavailable
- Graceful error messages to users
- Log failures for investigation

## Security Considerations

### Container Security

1. **Non-Root User (PROD)**
   ```dockerfile
   USER 1000  # Run all processes as non-root
   ```

2. **Minimal Base Image**
   - Using `python:3.11-slim` reduces attack surface
   - Only necessary dependencies included

3. **Security Scanning**
   - Trivy scans for CVEs
   - Bandit checks Python security
   - Regular dependency updates

### Network Security

1. **Network Policies**
   ```yaml
   kind: NetworkPolicy
   metadata:
     name: api-network-policy
   spec:
     podSelector:
       matchLabels:
         app: api
     policyTypes:
       - Ingress
       - Egress
   ```

2. **Service Isolation**
   - ClusterIP services (not NodePort/LoadBalancer)
   - DNS-based service discovery
   - Internal communication only

3. **TLS/HTTPS** (Future Enhancement)
   - Add Ingress controller with TLS
   - Kubernetes secret for certificates
   - Enforce HTTPS only

### Secrets Management

1. **Kubernetes Secrets**
   ```bash
   # Create secret
   kubectl create secret generic app-secrets \
     --from-literal=app-key=secret-value \
     -n agnos-app
   
   # Use in manifests
   envFrom:
     - secretRef:
         name: app-secrets
   ```

2. **Secret Rotation** (Future Enhancement)
   - Implement automatic secret rotation
   - Use sealed-secrets or external-secrets operator

### RBAC (Role-Based Access Control)

```yaml
# Future: Add RBAC rules
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: app-role
  namespace: agnos-app
rules:
- apiGroups: [""]
  resources: ["configmaps"]
  verbs: ["get", "list"]
- apiGroups: [""]
  resources: ["secrets"]
  verbs: ["get"]
```

## Troubleshooting

### Common Issues

#### 1. Pod Not Starting
```bash
# Check events
kubectl describe pod -n agnos-app <pod-name>

# Check logs
kubectl logs -n agnos-app <pod-name>

# Check resource limits
kubectl top pod -n agnos-app <pod-name>
```

#### 2. Readiness Probe Failing
- API service not responding to /health
- Check port mapping
- Check environment variables
- Verify network connectivity

```bash
# Test health endpoint from pod
kubectl exec -it -n agnos-app <pod-name> -- \
  curl http://localhost:5000/health
```

#### 3. HPA Not Scaling
```bash
# Check HPA status
kubectl describe hpa -n agnos-app api-hpa

# Check metrics availability
kubectl get hpa -n agnos-app
# Should show CPU and Memory % values

# Install metrics-server if missing
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
```

#### 4. Worker Tasks Failing
```bash
# Check worker logs
kubectl logs -n agnos-app deployment/worker-deployment -f

# Look for retry patterns
kubectl logs -n agnos-app deployment/worker-deployment | grep "retry"

# Check for cumulative errors
kubectl logs -n agnos-app deployment/worker-deployment | grep "ERROR"
```

#### 5. Resource Issues
```bash
# Check overall cluster resource usage
kubectl top nodes

# Check pod resource usage
kubectl top pods -n agnos-app

# Check if limits are being hit
kubectl describe deployment/api-deployment -n agnos-app
```

### Useful Debugging Commands

```bash
# Get detailed cluster info
kubectl cluster-info dump

# Get all resources in namespace
kubectl get all -n agnos-app

# Test service connectivity
kubectl run -it --rm debug --image=alpine -- sh
# Then: apk add curl && curl http://api-service:80/health

# Monitor real-time events
kubectl get events -n agnos-app --watch

# Check persistent data (none in this design)
kubectl get pvc -n agnos-app
```

---

## Implementation Checklist

- [x] API Service with /health and /metrics endpoints
- [x] Background Worker with retry logic
- [x] Docker multi-stage builds (DEV/UAT/PROD)
- [x] Kubernetes manifests with high availability
- [x] HPA configuration
- [x] Network policies
- [x] Pod Disruption Budgets
- [x] CI/CD pipeline (GitHub Actions)
- [x] Structured JSON logging
- [x] Failure scenario handling documentation
- [x] Security hardening

---

**Document Version**: 1.0  
**Last Updated**: January 2024  
**Assignment**: Agnos DevOps Candidate Assessment  
**Email Delivery**: Please send work to khoshapak@gmail.com and hr@agnoshealth.com
