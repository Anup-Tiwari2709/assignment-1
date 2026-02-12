# Quick Start Guide

Get started with the Agnos DevOps assignment in minutes.

## 1. Prerequisites

- **Docker** (v20.10+): [Install Docker](https://docs.docker.com/get-docker/)
- **Python** (v3.11+): [Install Python](https://www.python.org/downloads/)
- **Git**: [Install Git](https://git-scm.com/downloads/)
- **kubectl** (optional, for Kubernetes): [Install kubectl](https://kubernetes.io/docs/tasks/tools/)

## 2. Quick Start (5 minutes)

### Option A: Run Locally (No Docker)

```bash
# 1. Navigate to project directory
cd Assignment_1

# 2. Create and activate Python environment
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate

# 3. Install dependencies
pip install -r requirements.txt

# 4. Terminal 1: Run API service
export ENV=DEV
python src/api.py

# 5. Terminal 2: Run worker service
export ENV=DEV
export WORKER_INTERVAL=30
python src/worker.py

# 6. Test from Terminal 3
curl http://localhost:5000/health
```

### Option B: Run with Docker Compose (Easiest)

```bash
# 1. Navigate to project
cd Assignment_1

# 2. Build and start containers
docker-compose up

# 3. In another terminal, test
curl http://localhost:5000/health

# 4. Stop services
docker-compose down
```

### Option C: Manual Docker Build & Run

```bash
# 1. Build images
docker build --target prod -t agnos-api:latest .
docker build -f Dockerfile.worker --build-arg ENV=PROD -t agnos-worker:latest .

# 2. Run API
docker run -d -p 5000:5000 -e ENV=PROD --name agnos-api agnos-api:latest

# 3. Run Worker
docker run -d -e ENV=PROD --name agnos-worker agnos-worker:latest

# 4. Test
curl http://localhost:5000/health

# 5. Check logs
docker logs agnos-api
docker logs -f agnos-worker

# 6. Cleanup
docker stop agnos-api agnos-worker
docker rm agnos-api agnos-worker
```

## 3. Project Structure

```
Assignment_1/
├── src/
│   ├── api.py            # API service
│   └── worker.py         # Background worker
├── k8s/
│   └── manifest.yaml     # Kubernetes deployment manifests
├── .github/workflows/
│   └── ci-cd.yaml        # GitHub Actions pipeline
├── tests/
│   └── test_api.py       # Simple unit tests
├── Dockerfile            # Multi-stage API image
├── Dockerfile.worker     # Worker image
├── requirements.txt      # Python dependencies
├── docker-compose.yml    # Docker Compose configuration
├── prometheus.yml        # Prometheus monitoring config
├── README.md             # Comprehensive documentation
├── FAILURE_SCENARIOS.md  # Detailed failure handling
└── QUICK_START.md        # This file
```

## 4. Key Endpoints

### API Service (Port 5000)
```
GET /health      - Health check
  Response: { "status": "healthy", "timestamp": "...", "environment": "PROD" }

GET /metrics     - Metrics
  Response: { "timestamp": "...", "requests_total": 0, "error_count": 0 }
```

### Testing
```bash
# Health check
curl http://localhost:5000/health | json_pp

# Metrics
curl http://localhost:5000/metrics | json_pp

# Logs
docker logs agnos-api
docker logs agnos-worker
```

## 5. Common Tasks

### View Logs
```bash
# Docker
docker logs agnos-api
docker logs agnos-worker
docker logs -f agnos-api  # Follow logs

# Docker Compose
docker-compose logs api
docker-compose logs -f worker

# Kubernetes
kubectl logs -n agnos-app deployment/api-deployment
kubectl logs -n agnos-app deployment/worker-deployment -f
```

### Update Configuration
```bash
# Edit docker-compose.yml environment variables
# Then restart services
docker-compose restart

# Or set environment variables in shell
export ENV=PROD
export LOG_LEVEL=INFO
python src/api.py
```

### Scale Services
```bash
# Docker: Edit docker-compose.yml replicas (not natively supported)
# Or run multiple containers manually

# Kubernetes: HPA scales automatically, but can force
kubectl scale deployment/api-deployment -n agnos-app --replicas=5
```

### Deploy to Kubernetes
```bash
# Assuming you have a Kubernetes cluster (minikube, EKS, GKE, etc.)

# Load images into cluster (if using local images)
docker build -t agnos-api:latest .
docker build -f Dockerfile.worker -t agnos-worker:latest .

# Apply manifests
kubectl apply -f k8s/manifest.yaml

# Check status
kubectl get pods -n agnos-app
kubectl get svc -n agnos-app
kubectl logs -n agnos-app deployment/api-deployment

# Port forward to test
kubectl port-forward -n agnos-app svc/api-service 8080:80

# In another terminal
curl http://localhost:8080/health
```

## 6. Testing

### Run Unit Tests
```bash
# Install test dependencies
pip install pytest pytest-cov

# Run tests
pytest tests/ -v

# With coverage
pytest tests/ -v --cov=src --cov-report=html
```

### Manual Testing
```bash
# Test health endpoint
curl -v http://localhost:5000/health

# Test metrics
curl -v http://localhost:5000/metrics

# Test 404 error
curl -v http://localhost:5000/nonexistent

# Load testing (requires Apache Bench)
ab -n 1000 -c 10 http://localhost:5000/health
```

## 7. Kubernetes Essentials

```bash
# Check cluster status
kubectl cluster-info

# View namespace
kubectl get namespace agnos-app

# Check deployments
kubectl get deployment -n agnos-app

# Check pods
kubectl get pods -n agnos-app

# Check services
kubectl get service -n agnos-app

# Check HPA (autoscaling)
kubectl get hpa -n agnos-app

# Describe resource (detailed info)
kubectl describe pod -n agnos-app <pod-name>

# Execute command in pod
kubectl exec -it -n agnos-app <pod-name> -- /bin/bash

# View resource usage
kubectl top pods -n agnos-app
kubectl top nodes

# Delete everything
kubectl delete namespace agnos-app
```

## 8. Troubleshooting

### API not responding
```bash
# Check if service is running
docker ps | grep agnos
ps aux | grep api.py

# Check logs for errors
docker logs agnos-api
tail -f /var/log/app.log

# Test port
curl -v http://localhost:5000/health
netstat -tuln | grep 5000  # Linux/Mac
```

### Worker not running
```bash
# Check if service is running
docker ps | grep agnos-worker
ps aux | grep worker.py

# Check logs
docker logs agnos-worker
tail -f /var/log/worker.log

# Check if retrying
docker logs agnos-worker | grep retry
```

### Kubernetes pod not starting
```bash
# Check pod status
kubectl get pods -n agnos-app

# Get detailed info
kubectl describe pod -n agnos-app <pod-name>

# Check logs
kubectl logs -n agnos-app <pod-name>

# Check events
kubectl get events -n agnos-app

# Check resource limits
kubectl top pods -n agnos-app
```

### Docker image not found
```bash
# List images
docker images | grep agnos

# Rebuild image
docker build --target prod -t agnos-api:latest .
docker build -f Dockerfile.worker -t agnos-worker:latest .

# Tag for registry (if pushing)
docker tag agnos-api:latest myregistry/agnos-api:latest
docker push myregistry/agnos-api:latest
```

## 9. Next Steps

1. **Read the full README.md** for comprehensive documentation
2. **Review FAILURE_SCENARIOS.md** to understand resilience mechanisms
3. **Setup CI/CD**: Push to GitHub and enable GitHub Actions
4. **Deploy to cluster**: Use `kubectl apply -f k8s/manifest.yaml`
5. **Setup monitoring**: Configure Prometheus and alerting
6. **Run load tests**: Verify HPA scaling works as expected

## 10. Key Files to Understand

| File | Purpose |
|------|---------|
| `src/api.py` | Main API service with Flask |
| `src/worker.py` | Background worker with retry logic |
| `Dockerfile` | Multi-stage container image for API |
| `Dockerfile.worker` | Container image for worker |
| `k8s/manifest.yaml` | Complete Kubernetes deployment |
| `.github/workflows/ci-cd.yaml` | GitHub Actions CI/CD pipeline |
| `README.md` | Full documentation |
| `FAILURE_SCENARIOS.md` | Failure handling details |

## 11. Support

- Check `README.md` for detailed architecture and setup
- Review `FAILURE_SCENARIOS.md` for problem handling
- Look at logs for error details: `docker logs` or `kubectl logs`
- Create issues in GitHub for bugs
- Email: khoshapak@gmail.com, hr@agnoshealth.com

---

**Happy coding!** 🚀
