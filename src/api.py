#!/usr/bin/env python3
"""
API Service - Handles HTTP requests and health checks
"""

import os
import json
import logging
from datetime import datetime
from flask import Flask, jsonify
from logging.handlers import RotatingFileHandler

app = Flask(__name__)

# Configuration
ENV = os.getenv('ENV', 'DEV')
LOG_LEVEL = os.getenv('LOG_LEVEL', 'INFO')
PORT = int(os.getenv('PORT', 5000))

# Setup structured JSON logging
class JSONFormatter(logging.Formatter):
    def format(self, record):
        log_data = {
            'timestamp': datetime.utcnow().isoformat(),
            'level': record.levelname,
            'logger': record.name,
            'message': record.getMessage(),
            'environment': ENV,
        }
        if record.exc_info:
            log_data['exception'] = self.formatException(record.exc_info)
        return json.dumps(log_data)

# Configure logging
logger = logging.getLogger('api-service')
logger.setLevel(getattr(logging, LOG_LEVEL))

# Console handler for stdout
console_handler = logging.StreamHandler()
console_handler.setFormatter(JSONFormatter())
logger.addHandler(console_handler)

# File handler for persistent logs
log_file = '/var/log/app.log'
os.makedirs(os.path.dirname(log_file) or '.', exist_ok=True)
file_handler = RotatingFileHandler(log_file, maxBytes=10485760, backupCount=5)
file_handler.setFormatter(JSONFormatter())
logger.addHandler(file_handler)

@app.route('/health', methods=['GET'])
def health():
    """Health check endpoint"""
    try:
        response = {
            'status': 'healthy',
            'timestamp': datetime.utcnow().isoformat(),
            'environment': ENV,
            'service': 'api'
        }
        logger.info('Health check successful')
        return jsonify(response), 200
    except Exception as e:
        logger.error(f'Health check failed: {str(e)}')
        return jsonify({'status': 'unhealthy', 'error': str(e)}), 500

@app.route('/metrics', methods=['GET'])
def metrics():
    """Metrics endpoint"""
    try:
        metrics_data = {
            'timestamp': datetime.utcnow().isoformat(),
            'requests_total': 0,
            'error_count': 0,
            'average_latency_ms': 0.0
        }
        logger.info('Metrics retrieved')
        return jsonify(metrics_data), 200
    except Exception as e:
        logger.error(f'Metrics retrieval failed: {str(e)}')
        return jsonify({'error': str(e)}), 500

@app.errorhandler(404)
def not_found(error):
    """Handle 404 errors"""
    logger.warning(f'404 Not Found: {request.path}')
    return jsonify({'error': 'Not Found'}), 404

@app.errorhandler(500)
def internal_error(error):
    """Handle 500 errors"""
    logger.error(f'Internal Server Error: {str(error)}')
    return jsonify({'error': 'Internal Server Error'}), 500

if __name__ == '__main__':
    logger.info(f'Starting API Service on port {PORT} in {ENV} environment')
    app.run(host='0.0.0.0', port=PORT, debug=(ENV == 'DEV'))
