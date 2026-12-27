#!/bin/bash
# Bootstrap for app instances: Nginx (static frontend + /api/ proxy)
# in front of the Flask API, which runs as a systemd service on
# 127.0.0.1:5000, plus the CloudWatch Agent for metrics and logs.
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive

install_packages() {
  apt-get update -y
  apt-get install -y nginx curl python3 python3-venv
}

deploy_app_files() {
  mkdir -p /opt/cloudops-app

  cat > /opt/cloudops-app/app.py <<'PYEOF'
${app_py}
PYEOF

  cat > /opt/cloudops-app/requirements.txt <<'REQEOF'
${requirements_txt}
REQEOF

  cat > /var/www/html/index.html <<'HTMLEOF'
${index_html}
HTMLEOF
}

setup_nginx() {
  cat > /etc/nginx/sites-available/default <<EOF
server {
    listen ${app_port} default_server;
    server_name _;
    root /var/www/html;
    index index.html;

    location / {
        try_files \$uri \$uri/ =404;
    }

    location /api/ {
        proxy_pass http://127.0.0.1:5000;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF

  systemctl enable nginx
  systemctl restart nginx
 
}

setup_app_service() {
  python3 -m venv /opt/cloudops-app/venv
  /opt/cloudops-app/venv/bin/pip install --quiet -r /opt/cloudops-app/requirements.txt

  # Database connection settings. The password itself is never here
  # the app reads it from Secrets Manager using the instance profile.
  cat > /etc/cloudops-app.env <<EOF
DB_HOST=${db_host}
DB_PORT=${db_port}
DB_NAME=${db_name}
DB_SECRET_ARN=${db_secret_arn}
AWS_REGION=${aws_region}
EOF
  chmod 600 /etc/cloudops-app.env

  # Dedicated unprivileged user for the Flask service
  id -u cloudops >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin cloudops
  chown -R cloudops:cloudops /opt/cloudops-app

  cat > /etc/systemd/system/cloudops-app.service <<'EOF'
[Unit]
Description=cloudops-platform Flask API
After=network.target

[Service]
User=cloudops
Group=cloudops
EnvironmentFile=/etc/cloudops-app.env
Environment=HOME=/opt/cloudops-app
WorkingDirectory=/opt/cloudops-app
ExecStart=/opt/cloudops-app/venv/bin/gunicorn --bind 127.0.0.1:5000 --workers 2 app:app
Restart=always
RestartSec=5
StandardOutput=append:/var/log/cloudops-app.log
StandardError=append:/var/log/cloudops-app.log

[Install]
WantedBy=multi-user.target
EOF

  touch /var/log/cloudops-app.log
  chown cloudops:cloudops /var/log/cloudops-app.log

  cat > /etc/logrotate.d/cloudops-app <<'EOF'
/var/log/cloudops-app.log {
    daily
    rotate 7
    compress
    missingok
    notifempty
    copytruncate
}
EOF

  systemctl daemon-reload
  systemctl enable cloudops-app
  systemctl start cloudops-app
}

setup_cloudwatch_agent() {
  # Sends system metrics (CPU, memory, disk) and the Nginx/app logs to CloudWatch. Permissions come from the instance profile
  curl -fsSL https://amazoncloudwatch-agent.s3.amazonaws.com/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb \
    -o /tmp/amazon-cloudwatch-agent.deb
  dpkg -i -E /tmp/amazon-cloudwatch-agent.deb

  cat > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json <<EOF
{
  "agent": {
    "metrics_collection_interval": 60,
    "run_as_user": "root"
  },
  "metrics": {
    "namespace": "${name_prefix}",
    "aggregation_dimensions": [["AutoScalingGroupName"]],
    "append_dimensions": {
      "InstanceId": "\$${aws:InstanceId}",
      "AutoScalingGroupName": "\$${aws:AutoScalingGroupName}"
    },
    "metrics_collected": {
      "cpu": {
        "measurement": ["cpu_usage_active"],
        "totalcpu": true
      },
      "mem": {
        "measurement": ["mem_used_percent"]
      },
      "disk": {
        "measurement": ["used_percent"],
        "resources": ["/"]
      }
    }
  },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "/var/log/nginx/access.log",
            "log_group_name": "/${name_prefix}/nginx/access",
            "log_stream_name": "{instance_id}"
          },
          {
            "file_path": "/var/log/nginx/error.log",
            "log_group_name": "/${name_prefix}/nginx/error",
            "log_stream_name": "{instance_id}"
          },
          {
            "file_path": "/var/log/cloudops-app.log",
            "log_group_name": "/${name_prefix}/app",
            "log_stream_name": "{instance_id}"
          }
        ]
      }
    }
  }
}
EOF

  /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
    -a fetch-config \
    -m ec2 \
    -s \
    -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
}

install_packages
deploy_app_files
setup_nginx
setup_app_service
setup_cloudwatch_agent
