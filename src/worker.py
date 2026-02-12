#!/usr/bin/env python3
"""
Background Worker Service - Processes background tasks with retry logic
"""

import os
import json
import time
import logging
from datetime import datetime
from logging.handlers import RotatingFileHandler

# Configuration
ENV = os.getenv('ENV', 'DEV')
LOG_LEVEL = os.getenv('LOG_LEVEL', 'INFO')
WORKER_INTERVAL = int(os.getenv('WORKER_INTERVAL', 60))
MAX_RETRIES = int(os.getenv('MAX_RETRIES', 3))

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
logger = logging.getLogger('worker-service')
logger.setLevel(getattr(logging, LOG_LEVEL))

# Console handler for stdout
console_handler = logging.StreamHandler()
console_handler.setFormatter(JSONFormatter())
logger.addHandler(console_handler)

# File handler for persistent logs
log_file = '/var/log/worker.log'
os.makedirs(os.path.dirname(log_file) or '.', exist_ok=True)
file_handler = RotatingFileHandler(log_file, maxBytes=10485760, backupCount=5)
file_handler.setFormatter(JSONFormatter())
logger.addHandler(file_handler)

class WorkerTask:
    """Represents a background worker task"""
    
    def __init__(self, task_id, max_retries=MAX_RETRIES):
        self.task_id = task_id
        self.max_retries = max_retries
        self.retry_count = 0
        self.status = 'pending'
    
    def execute(self):
        """Execute the task with retry logic"""
        while self.retry_count < self.max_retries:
            try:
                self._update_timestamps()
                self.status = 'completed'
                logger.info(f'Task {self.task_id} completed successfully')
                return True
            except Exception as e:
                self.retry_count += 1
                if self.retry_count < self.max_retries:
                    wait_time = 2 ** self.retry_count  # Exponential backoff
                    logger.warning(
                        f'Task {self.task_id} failed (attempt {self.retry_count}), '
                        f'retrying in {wait_time}s: {str(e)}'
                    )
                    time.sleep(wait_time)
                else:
                    self.status = 'failed'
                    logger.error(f'Task {self.task_id} failed after {self.max_retries} retries: {str(e)}')
                    return False
        return False
    
    def _update_timestamps(self):
        """Update timestamps of today's records (simulated)"""
        # In a real scenario, this would update a database
        # For now, simulate the work
        current_time = datetime.utcnow().isoformat()
        logger.debug(f'Updating timestamps. Current time: {current_time}')
        # Simulate some processing time
        time.sleep(0.1)

def main():
    """Main worker loop"""
    logger.info(f'Starting Worker Service in {ENV} environment')
    logger.info(f'Worker interval: {WORKER_INTERVAL}s, Max retries: {MAX_RETRIES}')
    
    task_counter = 0
    
    try:
        while True:
            task_counter += 1
            logger.info(f'Processing batch {task_counter}')
            
            task = WorkerTask(f'batch-{task_counter}', max_retries=MAX_RETRIES)
            success = task.execute()
            
            if success:
                logger.info(f'Batch {task_counter} completed successfully')
            else:
                logger.error(f'Batch {task_counter} failed after all retries')
            
            # Wait before next batch
            logger.debug(f'Sleeping for {WORKER_INTERVAL} seconds')
            time.sleep(WORKER_INTERVAL)
            
    except KeyboardInterrupt:
        logger.info('Worker service shutting down')
    except Exception as e:
        logger.error(f'Unexpected error in worker: {str(e)}', exc_info=True)
        raise

if __name__ == '__main__':
    main()
