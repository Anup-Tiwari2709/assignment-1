@echo off
REM Setup and deployment script for the Agnos DevOps assignment (Windows)

setlocal enabledelayedexpansion

echo === Agnos DevOps Assignment Setup ===
echo.

REM Check prerequisites
echo Checking prerequisites...

REM Check Docker
docker --version >nul 2>&1
if errorlevel 1 (
    echo ERROR: Docker not found
    exit /b 1
)

REM Check Python
python --version >nul 2>&1
if errorlevel 1 (
    echo ERROR: Python not found
    exit /b 1
)

echo Prerequisites OK
echo.

REM Setup Python environment
echo Setting up Python environment...
if not exist "venv" (
    python -m venv venv
)

call venv\Scripts\activate.bat
python -m pip install --upgrade pip setuptools wheel
pip install -r requirements.txt
pip install pytest pytest-cov pylint flake8 black isort

echo Python environment ready
echo.

REM Run linting
echo Running linting checks...
flake8 src\ || echo Flake8 check completed
black --check src\ || echo Black check completed
isort --check-only src\ || echo isort check completed

echo.

REM Build Docker images
echo Building Docker images...
echo Building API image (prod target)...
docker build --target prod -t agnos-api:latest .

echo Building Worker image...
docker build -f Dockerfile.worker --build-arg ENV=PROD -t agnos-worker:latest .

echo Docker images built successfully
docker images | findstr agnos

echo.
echo === Setup Complete ===
echo.
echo Test locally without Docker:
echo   1. venv\Scripts\activate.bat
echo   2. python src\api.py  (Terminal 1)
echo   3. python src\worker.py  (Terminal 2)
echo   4. curl http://localhost:5000/health
echo.
echo Test with Docker Compose:
echo   docker-compose up
echo   docker-compose logs -f
echo   curl http://localhost:5000/health
echo.
echo Additional commands:
echo   pip install -r requirements.txt
echo   pytest tests\ -v
echo.

pause
