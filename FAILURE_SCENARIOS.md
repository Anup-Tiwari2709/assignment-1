# Failure Scenarios & Handling

## Overview

This document details how the system handles critical failure scenarios and the mechanisms in place to maintain reliability, availability, and graceful degradation.

---

## Scenario 1: API Crashes During Peak Hours

### Description
The API service crashes or becomes unresponsive under high load or due to a bug, potentially affecting many users.

### Root Causes
- Memory leak causing OOM (Out of Memory)
- CPU exhaustion from inefficient algorithms
- Uncaught exception in request handler
- Database connection pool exhaustion
- External service timeout blocking all requests

### Detection
```
Liveness Probe: Detects dead process
- Timeout: 5 seconds
- Check Interval: 20 seconds
- Failure Threshold: 3 consecutive failures

Readiness Probe: Detects unhealthy pod
- Timeout: 3 seconds
- Check Interval: 10 seconds
- Failure Threshold: 2 consecutive failures
- Result: Pod removed from load balancer within 20-30 seconds
```

### Response Mechanisms

#### 1. Automatic Pod Restart (Within 1-3 minutes)
```yaml
spec:
  containers:
    - name: api
      image: agnos-api:latest
      livenessProbe:
        httpGet:
          path: /health
          port: 5000
        initialDelaySeconds: 15
        periodSeconds: 20
        timeoutSeconds: 5
        failureThreshold: 3  # Restart after 60 seconds of failures
```

**Timeline**:
- T+0s: Process crashes
- T+15s: Liveness probe starts (first probe delayed 15s)
- T+35s: First failure detected
- T+55s: Second failure detected
- T+75s: Third failure detected → Container restarted
- T+90s: New pod ready to serve traffic

#### 2. Traffic Rerouting (Within 10-30 seconds)
```yaml
readinessProbe:
  httpGet:
    path: /health
    port: 5000
  initialDelaySeconds: 10
  periodSeconds: 10
  timeoutSeconds: 3
  failureThreshold: 2
```

**Timeline**:
- T+0s: Pod becomes unhealthy
- T+10s: First readiness probe fails
- T+20s: Second readiness probe fails → Pod removed from service
- T+30s: All new traffic routed to healthy replicas

#### 3. Multi-Replica Availability
```yaml
spec:
  replicas: 3  # 3 API replicas in production
```

**Effect**:
- 1 replica fails → 2 continue serving
- 2 replicas continue is 66% capacity
- HPA scales up additional replicas
- Services remain available during single pod failure

#### 4. Horizontal Pod Autoscaler Activation
```yaml
spec:
  minReplicas: 3
  maxReplicas: 10
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 70
    - type: Resource
      resource:
        name: memory
        target:
          type: Utilization
          averageUtilization: 80
```

**Scaling Behavior**:
- If CPU utilization > 70%, new pods scale up
- Can scale from 3 to 10 replicas
- Scale-up stabilization: 30 seconds
- Each scale-up: 100% of current replicas (doubles replicas)

**Timeline for Peak Load**:
- T+0s: Traffic spike arrives
- T+30s: CPU utilization monitored
- T+60s: HPA detects sustained load (CPU > 70%)
- T+90s: New pods created
- T+120s: New pods become healthy
- T+150s: New pods added to load balancer
- Capacity doubled, load reduced to safe level

#### 5. Resource Limits Prevent Cascading Failures
```yaml
resources:
  requests:
    memory: "256Mi"
    cpu: "250m"
  limits:
    memory: "512Mi"
    cpu: "500m"
```

**Protection**:
- Each pod limited to 512Mi memory
- Prevents single pod from consuming all cluster memory
- Single pod limited to 500m CPU (0.5 CPU)
- Other services on node remain unaffected

### Recovery Timeline

| Time | Event | Impact |
|------|-------|--------|
| T+0s | API crash detected | Request fails, error returned |
| T+10s | Readiness probe starts failing | New requests routed to other pods |
| T+30s | Pod marked as not ready | 100% traffic on 2 remaining replicas |
| T+75s | Liveness probe triggers restart | Container restart begins |
| T+90s | New pod ready and healthy | Traffic restored to 3 replicas |
| T+150s | HPA scales additional pods | Load distributed across 6 pods |
| **Duration**: 2-3 minutes total recovery time |

### Monitoring & Alerting

#### Prometheus Alerts
```yaml
- alert: APIRestartingTooOften
  expr: rate(kube_pod_container_status_restarts_total[15m]) > 0.5
  for: 5m

- alert: APIAvailabilityLow
  expr: count(kube_pod_status_ready{namespace="agnos-app", pod=~"api.*"}) < 2
  for: 5m

- alert: HighAPIErrorRate
  expr: rate(http_requests_total{status=~"5.."}[5m]) > 0.05
```

#### Log Analysis
```
# Look for restart patterns
kubectl logs -n agnos-app deployment/api-deployment --previous

# Count restarts
kubectl get pods -n agnos-app -o jsonpath='{.items[].status.containerStatuses[].restartCount}'

# Check crash reasons
kubectl describe pod -n agnos-app <pod-name>
# Look for "Last State" section
```

### Prevention Strategies
1. **Load Testing**: Test at 1.5x expected peak load
2. **Memory Profiling**: Monitor memory growth over time
3. **Error Rate Monitoring**: Alert on error rate spikes
4. **Gradual Rollouts**: Use canary deployments for new code
5. **Code Review**: Ensure no memory leaks or infinite loops

---

## Scenario 2: Worker Fails and Infinitely Retries

### Description
Background worker task fails repeatedly, potentially causing infinite retry loops that consume resources and delay other tasks.

### Root Causes
- Transient error (network timeout, temporary service unavailability)
- Database lock preventing update
- Permission error accessing resource
- Invalid data in task payload
- Downstream service degradation

### Bounded Retry Implementation

```python
class WorkerTask:
    def __init__(self, task_id, max_retries=3):
        self.task_id = task_id
        self.max_retries = max_retries
        self.retry_count = 0
        self.status = 'pending'
    
    def execute(self):
        while self.retry_count < self.max_retries:
            try:
                self._update_timestamps()
                self.status = 'completed'
                logger.info(f'Task {self.task_id} completed')
                return True
            except Exception as e:
                self.retry_count += 1
                if self.retry_count < self.max_retries:
                    # Exponential backoff: 2^retry_count seconds
                    wait_time = 2 ** self.retry_count  # 2, 4, 8 seconds
                    logger.warning(
                        f'Task {self.task_id} failed (attempt {self.retry_count}), '
                        f'retrying in {wait_time}s'
                    )
                    time.sleep(wait_time)
                else:
                    # Final failure after max retries
                    self.status = 'failed'
                    logger.error(
                        f'Task {self.task_id} failed after {self.max_retries} retries'
                    )
                    return False
        return False
```

### Retry Strategy

#### Configuration
```yaml
# Environment variables
ENV: MAX_RETRIES=3
ENV: WORKER_INTERVAL=60

# In Kubernetes ConfigMap
data:
  MAX_RETRIES: "3"
  WORKER_INTERVAL: "60"
```

#### Exponential Backoff
```
Attempt 1: Fail → Wait 2 seconds
Attempt 2: Fail → Wait 4 seconds
Attempt 3: Fail → Wait 8 seconds
(No Attempt 4) → Task marked as FAILED
```

**Benefits**:
- Reduces load on failing resource
- Gives transient issues time to resolve
- Total delay: 14 seconds for transient failure recovery
- Prevents resource exhaustion from rapid retries

#### Retry Decision Logic
```
Is retry_count < max_retries?
  ├─ YES: Wait exponentially, retry
  └─ NO: Mark as FAILED, log error, move to next task
```

### Failure States

#### Task Completion States
```
pending → executing → {completed | failed}
```

#### State Machine
```yaml
States:
  pending:
    - Enter on: Task created
    - Exit on: First attempt starts
  
  executing:
    - Enter on: Attempt starts
    - Success branch: → completed
    - Failure + retries_remaining: → sleep(backoff) → executing
    - Failure + no_retries: → failed
  
  completed:
    - Enter on: Task successful
    - Actions: Log success, move to next task
  
  failed:
    - Enter on: All retries exhausted
    - Actions: Log failure, alert operator, possible DLQ
```

### Monitoring & Alerts

#### Structured Logging Example
```json
{
  "timestamp": "2024-02-11T10:30:45.123456",
  "level": "WARNING",
  "logger": "worker-service",
  "message": "Task batch-1 failed (attempt 1), retrying in 2s: Database connection timeout",
  "environment": "PROD",
  "task_id": "batch-1",
  "retry_count": 1,
  "max_retries": 3
}
```

#### Prometheus Metrics
```yaml
- alert: HighWorkerFailureRate
  expr: rate(worker_task_failures_total[5m]) > 0.1
  for: 5m
  annotations:
    summary: "Worker failure rate > 10% in last 5 minutes"

- alert: WorkerBacklogIncreasing
  expr: increase(worker_backlog[15m]) > 100
  for: 10m
  annotations:
    summary: "Worker task backlog increasing, possible cascading failures"
```

#### Log Queries
```bash
# Find failed tasks
kubectl logs -n agnos-app deployment/worker-deployment | grep "failed after"

# Count retries by error type
kubectl logs -n agnos-app deployment/worker-deployment | \
  grep "retry" | \
  grep -oE "Error: .+," | \
  sort | uniq -c

# Monitor worker health
kubectl logs -n agnos-app deployment/worker-deployment | \
  grep -E "completed|failed" | tail -20
```

### Recovery Mechanisms

#### 1. Automatic Restart on Fatal Error
```yaml
spec:
  restartPolicy: Always  # Always restart the worker pod
```

#### 2. Task Deduplication (Future Enhancement)
```python
# Prevent task re-processing
completed_tasks = set()

def should_process_task(task_id):
    if task_id in completed_tasks:
        logger.info(f"Task {task_id} already processed, skipping")
        return False
    return True
```

#### 3. Dead-Letter Queue Pattern (Future Enhancement)
```python
# Move permanently failed tasks to DLQ
class TaskProcessor:
    def __init__(self, dlq_topic='failed-tasks'):
        self.dlq = KafkaTopic(dlq_topic)
    
    def execute_with_dlq(self, task):
        try:
            return self.execute(task)
        except Exception as e:
            if task.retry_count >= task.max_retries:
                logger.error(f"Moving task {task.id} to DLQ: {e}")
                self.dlq.send({'task_id': task.id, 'error': str(e)})
                return False
            raise
```

#### 4. Circuit Breaker Pattern (For External Dependencies)
```python
from pybreaker import CircuitBreaker

db_breaker = CircuitBreaker(
    fail_max=5,           # Fail 5 times
    reset_timeout=60,     # Wait 60 seconds before retry
    exclude=[Connection]  # Don't count connection errors
)

@db_breaker
def update_database(record):
    # If external service is failing consistently,
    # circuit opens and fast-fails remaining requests
    return database.update(record)
```

### Prevention Strategies
1. **Testing**: Unit tests for failure scenarios
2. **Integration Tests**: Test with mocked external service failures
3. **Load Testing**: Verify worker handles sustained backlog
4. **Monitoring**: Alert on retry patterns early
5. **Documentation**: Clear retry policy in task queue

---

## Scenario 3: Bad Deployment is Released

### Description
Buggy or insecure code is deployed to production, causing errors or vulnerabilities that affect users.

### Root Causes
- Bug in code logic
- Untested code path
- Security vulnerability in dependency
- Breaking change to API contract
- Resource exhaustion in new code

### Prevention Layers

#### 1. Code Quality Gates (Pre-deployment)
```yaml
name: Lint & Security Checks
steps:
  - name: Lint with flake8
    run: flake8 src/ --max-complexity=10 --max-line-length=127
  
  - name: Type checking (future)
    run: mypy src/
  
  - name: Security scan with Bandit
    run: bandit -r src/ -f json
  
  - name: Dependency check
    run: safety check
```

**Blocks deployment if**:
- Linting errors found
- Security vulnerabilities in dependencies
- Type checking failures
- Complex functions (cyclomatic complexity > 10)

#### 2. Container Image Scanning
```yaml
- name: Scan with Trivy
  run: |
    trivy image agnos-api:latest
    trivy image agnos-worker:latest
```

**Blocks deployment if**:
- Critical CVEs found in base image
- High-severity vulnerabilities in dependencies

#### 3. Staged Deployment Strategy

```
develop branch → DEV environment → Manual testing
         ↓
main branch → PROD environment → Automated rollout
```

**Branch Protection Rules**:
```yaml
# GitHub Branch Protection
rules:
  - branch: main
    require_pull_request_reviews: true
    required_review_count: 1
    dismiss_stale_reviews: true
    require_status_checks_to_pass: true
    status_checks:
      - Lint
      - Test
      - Security Scan
      - Build
```

#### 4. Gradual Rollout (Canary Deployment - Future)
```yaml
apiVersion: flagger.app/v1beta1
kind: Canary
metadata:
  name: api-canary
spec:
  targetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: api-deployment
  progressDeadlineSeconds: 60
  service:
    port: 80
  analysis:
    interval: 1m
    threshold: 5
    maxWeight: 50
    stepWeight: 10
    metrics:
    - name: request-success-rate
      thresholdRange:
        min: 99
      interval: 1m
    webhooks:
    - name: accept-rate
      url: http://flagger-loadtester/
      timeout: 5s
      metadata:
        type: smoke
        cmd: "curl -sd 'test' http://api:80/health | grep healthy"
        logCmdOutput: "true"
  skipAnalysis: false
```

**Deployment Plan**:
- Deploy to 1 replica initially (10% traffic)
- Monitor for 1 minute
- If error rate < 1%, increase to 25%
- If error rate < 1%, increase to 50%
- If error rate < 1%, complete rollout
- If error rate > 1% at any point, rollback automatically

### Detection & Response

#### 1. Health Check Failure
```
Pod startup liveness probe fails:
├─ Container restart begins immediately
├─ Traffic routed to other healthy replicas
├─ Failed pod isolated from service
└─ Operator alerted within seconds
```

**Timeline**:
- T+10s: Pod starts, health check begins
- T+30s: Health check consistently fails
- T+45s: Container restarted
- T+60s: Traffic restored if pod becomes healthy

#### 2. Error Rate Spike Detection
```yaml
- alert: HighErrorRate
  expr: rate(http_requests_total{status=~"5.."}[5m]) > 0.05
  for: 2m
  annotations:
    severity: critical
    summary: "Error rate > 5% for 2 minutes - possible bad deployment"
    runbook: "Check recent deployments with: kubectl rollout history"
```

**Monitoring**:
```bash
# Watch error rates in real-time
kubectl logs -n agnos-app deployment/api-deployment -f | \
  grep -E '"level":"ERROR"|"status":5'

# Count 5xx errors
kubectl logs -n agnos-app deployment/api-deployment | \
  grep -oE '"status":[45][0-9]{2}' | \
  sort | uniq -c
```

#### 3. Automatic Rollback
```bash
# Manual rollback command
kubectl rollout undo deployment/api-deployment -n agnos-app

# Check rollback status
kubectl rollout status deployment/api-deployment -n agnos-app

# View revision history
kubectl rollout history deployment/api-deployment -n agnos-app

# Rollback to specific revision
kubectl rollout undo deployment/api-deployment -n agnos-app --to-revision=3
```

**Rollback Timeline**:
- T+0s: Decision to rollback made
- T+10s: Previous image pulled from registry
- T+20s: Pods gradually replaced with previous version
- T+60s: All pods running previous version
- **Recovery time**: 1 minute to complete rollback

#### 4. Immutable Deployments
```yaml
apiVersion: v1
kind: Pod
metadata:
  name: api
spec:
  securityContext:
    readOnlyRootFilesystem: true  # Prevent modification
  containers:
  - name: api
    image: agnos-api:v1.2.3@sha256:abc123...  # Immutable by digest
    securityContext:
      runAsNonRoot: true
      runAsUser: 1000
      allowPrivilegeEscalation: false
```

### Recovery Procedures

#### Scenario A: Bad code caught by tests
```
Action: Pipeline blocks merge
Impact: 0 users affected
Recovery: Developer fixes and resubmits
Duration: Depends on fix complexity
```

#### Scenario B: Bad code deployed to DEV
```
Action: DEV deployment fails health checks
Impact: DEV environment unusable
Recovery: Rollback via rollout undo
Duration: 1 minute
```

#### Scenario C: Bad code deployed to PROD
```
Timeline:
T+0: New version deployed via kubectl set image
T+10: New pods start, health check begins
T+30: Health check fails 3 times
T+45: Pods restarted but keep failing
T+60: Alert triggered "HighRestartRate"
T+90: Operator runs kubectl rollout undo
T+120: All pods back on previous version
T+180: Root cause analysis begins

Total Downtime: 90-120 seconds
Users Affected: Very few (other replicas still serving)
```

### Monitoring & Alerting

```yaml
alerts:
  - HighRestartRate:
      threshold: >0.5 restarts per minute
      action: Page on-call engineer
  
  - HighErrorRate:
      threshold: >5% errors for 2 minutes
      action: Trigger incident, consider auto-rollback
  
  - HealthCheckFailures:
      threshold: 3+ consecutive failures
      action: Auto-restart pod, alert if repeats

  - DeploymentRolloutFailure:
      threshold: Pods fail to become ready
      action: Block deployment, alert team
```

---

## Scenario 4: Kubernetes Node Fails

### Description
A worker node in the Kubernetes cluster crashes or becomes unavailable, potentially taking all pods on it offline.

### Failure Detection Timeline

```
T+0s:   Node hardware fails or loses network
T+5s:   Kubelet stops responding to API
T+30s:  API marks node as NotReady (timeout after 40s)
T+35s:  Pods marked for eviction by cluster controller
T+60s:  Pods begin rescheduling to healthy nodes
T+120s: Pods become ready on new nodes
```

### Pod Rescheduling

#### Pod Anti-Affinity Spread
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

**Effect**:
- 3 API replicas spread across 3 different nodes
- If node1 fails, pod1 loses (2 remain)
- If node2 fails, pod2 loses (2 remain)
- No single node failure causes service outage

#### Node Failure Impact
```
Initial State (3 nodes):
├─ node-1: api-pod-1, worker-pod-1
├─ node-2: api-pod-2, worker-pod-2
└─ node-3: api-pod-3, worker-pod-3

node-1 Fails:
├─ api-pod-1: Evicted, rescheduled to node-2 or node-3
├─ worker-pod-1: Evicted, rescheduled to node-2 or node-3
├─ node-2: api-pod-1 (new), api-pod-2, worker-pod-1 (new), worker-pod-2
└─ node-3: api-pod-3, worker-pod-3

Service Status: AVAILABLE (Pod anti-affinity may be temporarily violated)
```

#### Pod Disruption Budgets

```yaml
# PDB for API
spec:
  minAvailable: 2  # At least 2 API replicas must be available
  selector:
    matchLabels:
      app: api

# This means:
# - Can tolerate 1 replica going down voluntarily
# - Cannot voluntarily evict more pods if only 2 available
# - Protects against cascade failures during maintenance
```

**PDB Protection Timeline**:
```
Normal Operation (3 replicas):
├─ Kubectl drain node → PDB allows drain (3-1 = 2 ≥ minAvailable)
└─ Remaining pods: 2 replicas available ✓

Edge Case (2 replicas):
├─ 1 node fails → 1 pod evicted
├─ Now only 1 replica running (< minAvailable=2)
├─ Cluster cannot voluntarily evict another pod
└─ Manual intervention required
```

### Graceful Termination

```yaml
terminationGracePeriodSeconds: 30
```

**Timeline on Node Failure**:
```
T+0s:   Node fails
T+35s:  Pod eviction begins
T+35-65s: termination grace period (30s)
          Pod receives SIGTERM signal
          Pod finishes in-flight requests (up to 30s)
          Connections drain gracefully
T+65s:  SIGKILL sent if process still running
T+70s:  Pod removed from cluster
T+120s: Pod fully rescheduled on healthy node
```

**Code Handling**:
```python
import signal
import time

def handle_shutdown(signum, frame):
    logger.info("Received shutdown signal, closing gracefully...")
    # Finish current request
    # Close database connections
    # Flush logs
    sys.exit(0)

signal.signal(signal.SIGTERM, handle_shutdown)
```

### Automatic Recovery

#### 1. ReplicaSet Monitoring
```yaml
kind: ReplicaSet
metadata:
  name: api-deployment
spec:
  replicas: 3
  # If < 3 replicas exist:
  # ├─ Scheduler finds nodes with available capacity
  # ├─ New pod created on available node
  # └─ Pod becomes ready within 30 seconds
```

#### 2. Service Endpoint Updates
```
Old Endpoints (before node failure):
├─ api-pod-1: 10.0.1.5:5000 (node-1) ✓
├─ api-pod-2: 10.0.2.5:5000 (node-2) ✓
└─ api-pod-3: 10.0.3.5:5000 (node-3) ✓

Node-1 Fails:
├─ api-pod-1: 10.0.1.5:5000 (node-1) ✗ NotReady
├─ api-pod-2: 10.0.2.5:5000 (node-2) ✓
└─ api-pod-3: 10.0.3.5:5000 (node-3) ✓

Pod Rescheduled:
├─ api-pod-1: 10.0.2.6:5000 (node-2) ✓ (new IP)
├─ api-pod-2: 10.0.2.5:5000 (node-2) ✓
└─ api-pod-3: 10.0.3.5:5000 (node-3) ✓
```

### Recovery Timeline

| Time | Event | Service Status |
|------|-------|---|
| T+0s | Node failure | 3/3 pods normal |
| T+30s | Kubelet timeout detected | 3/3 pods still running |
| T+60s | Node marked NotReady | 2/3 pods healthy, 1 unreachable |
| T+90s | Pod eviction begins | 2/3 pods healthy |
| T+120s | New pod scheduled | 2/3 + new pod starting |
| T+150s | New pod becomes ready | 3/3 pods healthy |
| **Duration**: 2.5 minutes to full recovery |

### Monitoring Node Health

```bash
# Check node status
kubectl get nodes

# Detailed node information
kubectl describe node <node-name>

# Watch for NotReady status
kubectl get nodes --watch

# Check pod distribution
kubectl get pods -n agnos-app -o wide

# Find pods on specific node
kubectl get pods -n agnos-app --field-selector spec.nodeName=node-1
```

### Preventing Overload During Node Failure

#### Resource Requests Ensure Scheduling
```yaml
resources:
  requests:
    memory: "256Mi"
    cpu: "250m"
  limits:
    memory: "512Mi"
    cpu: "500m"
```

**Effect**:
- Scheduler checks node has 250m CPU available before scheduling
- Prevents >4 pods per node (minimum: 1000m available)
- Ensures new pods can be scheduled even during node loss

#### Pod Disruption Budgets for Multiple Failure Tolerance
```yaml
# Can tolerate 1 replica lost (2 min = 1 lost)
# Cannot tolerate 2 replicas lost
# Prevents cascade failure if multiple nodes die
```

### Disaster Recovery Procedures

#### Scenario A: Single Node Failure (Expected)
```bash
# Cluster recovers automatically
# Monitor recovery
kubectl get pods -n agnos-app --watch

# If recovery takes >5 minutes
kubectl describe nodes  # Look for Resource issues

# Force eviction if node unresponsive
kubectl drain <node-name> --ignore-daemonsets --delete-emptydir-data
```

#### Scenario B: Multiple Node Failures (Cluster Degradation)
```bash
# Cluster may lose quorum or min availability
# Manual intervention needed

# Check cluster status
kubectl cluster-info dump

# Check PDB status
kubectl get pdb -n agnos-app
# If minAvailable cannot be met, app will be degraded

# Add new nodes to cluster
kubeadm join <control-plane>:<port> --token <token>

# Monitor recovery
kubectl get nodes --watch
```

#### Scenario C: Complete Cluster Failure
```bash
# Requires full cluster restore from backup
# Estimated RTO: 30 minutes to 2 hours depending on backup strategy

# Restore from etcd backup
etcdctl snapshot restore backup.db --data-dir /var/lib/etcd

# Redeploy applications
kubectl apply -f k8s/manifest.yaml
```

### Prevention & Planning

1. **Node Redundancy**: 3+ nodes minimum (no single point of failure)
2. **Image Availability**: Images pulled quickly from registry
3. **Default Resource Quota**: Prevents over-provisioning
4. **Monitoring**: Alert on node NotReady status immediately
5. **Backup Strategy**: Regular etcd backups for cluster state

---

## Summary

### Response Matrix

| Scenario | Detection | Response | Recovery Time |
|----------|-----------|----------|---|
| API Crash | Liveness Probe | Auto-restart + Traffic reroute | 1-3 minutes |
| Worker Retry Loop | Logging threshold | Bounded retry + Backoff | 14 seconds |
| Bad Deployment | Health checks + Tests | Fast rollback | 1 minute |
| Node Failure | Pod eviction | Reschedule + Anti-affinity | 2-3 minutes |

### Key Principles
1. **Automatic Detection**: Probes and alerts catch issues fast
2. **Automatic Response**: Self-healing with restarts and rescheduling
3. **Graceful Degradation**: Service continues partially even during failures
4. **Monitoring**: Observable through logs and metrics
5. **Prevention**: Testing, linting, and security scanning before deployment

