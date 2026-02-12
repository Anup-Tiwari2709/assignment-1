#!/bin/bash
# Setup and deployment script for the Agnos DevOps assignment

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "=== Agnos DevOps Assignment Setup ==="

# Check prerequisites
check_prerequisites() {
    echo -n "Checking prerequisites..."
    
    errors=0
    
    # Check Docker
    if ! command -v docker &> /dev/null; then
        echo "ERROR: Docker not found"
        errors=$((errors + 1))
    fi
    
    # Check Python
    if ! command -v python3 &> /dev/null; then
        echo "ERROR: Python 3 not found"
        errors=$((errors + 1))
    fi
    
    if [ $errors -eq 0 ]; then
        echo " OK"
    else
        echo "Failed with $errors error(s)"
        exit 1
    fi
}

# Setup Python environment
setup_python_env() {
    echo "Setting up Python environment..."
    
    if [ ! -d "venv" ]; then
        python3 -m venv venv
    fi
    
    source venv/bin/activate
    pip install --upgrade pip setuptools wheel
    pip install -r requirements.txt
    pip install pytest pytest-cov pylint flake8 black isort
    
    echo "Python environment ready"
}

# Run linting
run_linting() {
    echo "Running linting checks..."
    
    source venv/bin/activate
    flake8 src/ || true
    black --check src/ || true
    isort --check-only src/ || true
    
    echo "Linting done"
}

# Build Docker images
build_docker_images() {
    echo "Building Docker images..."
    
    echo "Building API image (prod target)..."
    docker build --target prod -t agnos-api:latest .
    
    echo "Building Worker image..."
    docker build -f Dockerfile.worker --build-arg ENV=PROD -t agnos-worker:latest .
    
    echo "Docker images built successfully"
    docker images | grep agnos
}

# Start containers with Docker Compose
start_docker_compose() {
    echo "Starting containers with Docker Compose..."
    
    docker-compose up -d
    
    echo "Waiting for services to be ready..."
    sleep 5
    
    # Test API
    echo "Testing API health..."
    if curl -f http://localhost:5000/health > /dev/null 2>&1; then
        echo "API is healthy ✓"
    else
        echo "API health check failed"
        return 1
    fi
}

# Deploy to Kubernetes
deploy_kubernetes() {
    echo "Deploying to Kubernetes..."
    
    # Check if kubectl is available
    if ! command -v kubectl &> /dev/null; then
        echo "kubectl not found, skipping Kubernetes deployment"
        return
    fi
    
    echo "Applying Kubernetes manifests..."
    kubectl apply -f k8s/manifest.yaml
    
    echo "Waiting for rollout..."
    kubectl rollout status deployment/api-deployment -n agnos-app --timeout=5m || true
    
    echo "Kubernetes deployment status:"
    kubectl get deployment -n agnos-app
    kubectl get pods -n agnos-app
}

# Show usage instructions
show_usage() {
    echo ""
    echo "=== Setup Complete ==="
    echo ""
    echo "Test locally without Docker:"
    echo "  1. source venv/bin/activate"
    echo "  2. python src/api.py  # Terminal 1"
    echo "  3. python src/worker.py  # Terminal 2"
    echo "  4. curl http://localhost:5000/health"
    echo ""
    echo "Test with Docker Compose:"
    echo "  docker-compose up"
    echo "  docker-compose logs -f"
    echo "  curl http://localhost:5000/health"
    echo "  docker-compose down"
    echo ""
    echo "Deploy to Kubernetes:"
    echo "  kubectl apply -f k8s/manifest.yaml"
    echo "  kubectl get pods -n agnos-app"
    echo "  kubectl port-forward -n agnos-app svc/api-service 8080:80"
    echo "  curl http://localhost:8080/health"
    echo ""
}

# Main execution
main() {
    check_prerequisites
    setup_python_env
    run_linting
    build_docker_images
    
    # Optional: start services
    echo ""
    echo "Do you want to start services with Docker Compose? (y/n)"
    read -r start_services
    if [ "$start_services" = "y" ]; then
        start_docker_compose
    fi
    
    show_usage
}

main "$@"
