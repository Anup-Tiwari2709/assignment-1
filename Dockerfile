# Multi-stage build for DEV, UAT, PROD environments
# Build stage
FROM python:3.11-slim as builder

WORKDIR /app

# Install build dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc \
    && rm -rf /var/lib/apt/lists/*

# Copy requirements and install dependencies
COPY requirements.txt .
RUN pip install --user --no-cache-dir -r requirements.txt

# Final stage - DEV
FROM python:3.11-slim as dev

ARG ENV=DEV
ENV ENV=${ENV}
ENV LOG_LEVEL=DEBUG
ENV FLASK_ENV=development

WORKDIR /app

# Copy Python dependencies from builder
COPY --from=builder /root/.local /root/.local
ENV PATH=/root/.local/bin:$PATH

# Copy application code
COPY src/ .

# Create log directory
RUN mkdir -p /var/log

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:5000/health').read()"

EXPOSE 5000

CMD ["python", "api.py"]

# Final stage - UAT
FROM python:3.11-slim as uat

ARG ENV=UAT
ENV ENV=${ENV}
ENV LOG_LEVEL=INFO

WORKDIR /app

# Copy Python dependencies from builder
COPY --from=builder /root/.local /root/.local
ENV PATH=/root/.local/bin:$PATH

# Copy application code
COPY src/ .

# Create log directory
RUN mkdir -p /var/log

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:5000/health').read()"

EXPOSE 5000

CMD ["python", "api.py"]

# Final stage - PROD
FROM python:3.11-slim as prod

ARG ENV=PROD
ENV ENV=${ENV}
ENV LOG_LEVEL=WARN

WORKDIR /app

# Install runtime dependencies only
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    && rm -rf /var/lib/apt/lists/*

# Copy Python dependencies from builder
COPY --from=builder /root/.local /root/.local
ENV PATH=/root/.local/bin:$PATH

# Copy application code
COPY src/ .

# Create log directory
RUN mkdir -p /var/log && \
    chown -R 1000:1000 /app /var/log

# Run as non-root user
USER 1000

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=15s --retries=3 \
    CMD curl -f http://localhost:5000/health || exit 1

EXPOSE 5000

CMD ["python", "api.py"]
