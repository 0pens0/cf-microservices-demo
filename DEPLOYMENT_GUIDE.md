# Cloud Foundry Deployment Guide
## Microservices Demo on apps.tp.penso.io

This guide provides step-by-step instructions for deploying the Google Cloud microservices demo to your Cloud Foundry environment at `apps.tp.penso.io`.

## Prerequisites

### 1. Cloud Foundry CLI Setup
```bash
# Install CF CLI (if not already installed)
# Download from: https://github.com/cloudfoundry/cli/releases

# Login to your CF environment
cf login -a https://api.tp.penso.io
# Enter your credentials when prompted

# Target your org and space
cf target -o your-org -s production
```

### 2. Docker Access
Ensure your CF environment supports Docker deployments:
```bash
# Check if Docker is enabled
cf feature-flags | grep diego_docker
```

### 3. Verify Repository Contents
Your repository should contain:
```
cf-microservices-demo/
├── cf_manifests.yaml          # All service manifests
├── cf_deployment_scripts.sh   # Deployment automation scripts
└── DEPLOYMENT_GUIDE.md        # This guide
```

## Architecture Overview

The deployment includes 11 microservices:

| Service | Purpose | Memory | Instances | Port |
|---------|---------|--------|-----------|------|
| microservices-frontend | Web UI | 128M | 2 | 8080 |
| cart-service | Shopping cart | 128M | 2 | - |
| productcatalog-service | Product catalog | 128M | 2 | 3550 |
| currency-service | Currency conversion | 128M | 2 | 7000 |
| payment-service | Payment processing | 128M | 2 | 50051 |
| shipping-service | Shipping calculations | 128M | 2 | 50051 |
| email-service | Email notifications | 128M | 2 | 8080 |
| checkout-service | Order processing | 128M | 2 | 5050 |
| recommendation-service | Product recommendations | 450M | 2 | 8080 |
| ad-service | Advertisements | 300M | 2 | 9555 |
| load-generator | Traffic simulation | 512M | 1 | - |

## Deployment Steps

### Step 1: Prepare the Deployment Scripts
```bash
# Make the deployment script executable
chmod +x cf_deployment_scripts.sh

# Extract individual scripts (the main script contains multiple embedded scripts)
# You can run sections of the script or extract them into separate files
```

### Step 2: Create Required Services

Before deploying applications, create the Valkey service for the cart service:

```bash
# Check your CF marketplace for Valkey services
cf marketplace | grep valkey

# Create Valkey service (adjust based on your marketplace)
# Common options:
cf create-service valkey shared-vm valkey-cart        # For Valkey tile
cf create-service valkey standard valkey-cart        # For standard Valkey plan
cf create-service valkey cache-small valkey-cart     # For small cache plan

# Wait for service creation to complete
cf services

# Alternative: Create user-provided service for external Valkey
cf create-user-provided-service valkey-cart -p '{
  "host": "your-valkey-host.com",
  "port": "6379",
  "password": "your-valkey-password"
}'
```

### Step 3: Deploy Applications

#### Option A: Deploy Using the All-in-One Manifest
```bash
# Deploy all services at once using the combined manifest
cf push -f cf_manifests.yaml
```

#### Option B: Deploy in Dependency Order (Recommended)
```bash
# 1. Deploy independent services first
cf push productcatalog-service -f <(sed -n '47,63p' cf_manifests.yaml)
cf push currency-service -f <(sed -n '65,81p' cf_manifests.yaml)
cf push payment-service -f <(sed -n '83,99p' cf_manifests.yaml)
cf push shipping-service -f <(sed -n '101,117p' cf_manifests.yaml)
cf push email-service -f <(sed -n '119,135p' cf_manifests.yaml)
cf push ad-service -f <(sed -n '179,194p' cf_manifests.yaml)

# 2. Deploy services with dependencies
cf push cart-service -f <(sed -n '28,45p' cf_manifests.yaml)
cf push recommendation-service -f <(sed -n '161,177p' cf_manifests.yaml)

# 3. Deploy business logic services
cf push checkout-service -f <(sed -n '137,158p' cf_manifests.yaml)

# 4. Deploy frontend
cf push microservices-frontend -f <(sed -n '5,26p' cf_manifests.yaml)

# 5. Deploy load generator (optional)
cf push load-generator -f <(sed -n '196,212p' cf_manifests.yaml)
```

#### Option C: Use Individual Service Manifests
Create individual manifest files and deploy:

```bash
# Extract frontend manifest
cat > frontend-manifest.yml << 'EOF'
---
applications:
- name: microservices-frontend
  memory: 128M
  instances: 2
  docker:
    image: us-central1-docker.pkg.dev/google-samples/microservices-demo/frontend:v0.10.3
  env:
    PORT: 8080
    PRODUCT_CATALOG_SERVICE_ADDR: productcatalog-service.apps.tp.penso.io:443
    CURRENCY_SERVICE_ADDR: currency-service.apps.tp.penso.io:443
    CART_SERVICE_ADDR: cart-service.apps.tp.penso.io:443
    RECOMMENDATION_SERVICE_ADDR: recommendation-service.apps.tp.penso.io:443
    SHIPPING_SERVICE_ADDR: shipping-service.apps.tp.penso.io:443
    CHECKOUT_SERVICE_ADDR: checkout-service.apps.tp.penso.io:443
    AD_SERVICE_ADDR: ad-service.apps.tp.penso.io:443
    ENABLE_PROFILER: "0"
  routes:
  - route: microservices-demo.apps.tp.penso.io
  - route: frontend-service.apps.tp.penso.io
  health-check-type: http
  health-check-http-endpoint: /_healthz
EOF

cf push -f frontend-manifest.yml
```

### Step 4: Verify Deployment
```bash
# Check application status
cf apps

# Expected output should show all apps as "started":
# microservices-frontend    started  2/2     128M   microservices-demo.apps.tp.penso.io
# cart-service             started  2/2     128M   cart-service.apps.tp.penso.io
# productcatalog-service   started  2/2     128M   productcatalog-service.apps.tp.penso.io
# ...

# Check service bindings
cf services

# Verify routes
cf routes
```

### Step 5: Run Health Checks
```bash
# Manual health check
curl -I https://microservices-demo.apps.tp.penso.io/_healthz
curl -I https://cart-service.apps.tp.penso.io/health
curl -I https://productcatalog-service.apps.tp.penso.io/health

# Test the frontend
open https://microservices-demo.apps.tp.penso.io
```

## Configuration Customization

### Environment-Specific Settings

#### Custom Domain Configuration
If you want to use a different domain:

```bash
# Update the service addresses in cf_manifests.yaml
# Replace apps.tp.penso.io with your domain
sed -i '' 's/apps\.tp\.penso\.io/yourdomain.com/g' cf_manifests.yaml
```

#### Resource Optimization
Adjust memory and instance counts based on your needs:

```yaml
# Example modifications in cf_manifests.yaml
- name: microservices-frontend
  memory: 256M      # Increased from 128M
  instances: 3      # Increased from 2
```

### Service Dependencies Configuration

#### Valkey Configuration
The cart service requires Valkey. Update the Valkey address if using external Valkey:

```yaml
# In cart-service configuration
env:
  REDIS_ADDR: your-valkey-host:6379  # Update if using external Valkey
```

#### Service Discovery
All services are configured to communicate via HTTPS on port 443:

```yaml
# Service addresses follow this pattern:
PRODUCT_CATALOG_SERVICE_ADDR: productcatalog-service.apps.tp.penso.io:443
CURRENCY_SERVICE_ADDR: currency-service.apps.tp.penso.io:443
```

## Monitoring and Maintenance

### Application Monitoring
```bash
# Real-time application status
watch cf apps

# View application details
cf app microservices-frontend

# Check application events
cf events microservices-frontend
```

### Logging
```bash
# View real-time logs for all services
cf logs microservices-frontend &
cf logs cart-service &
cf logs productcatalog-service &
# ... for other services

# View recent logs
cf logs microservices-frontend --recent

# Filter logs by source
cf logs microservices-frontend | grep "APP/PROC/WEB"
```

### Scaling Operations
```bash
# Scale individual services
cf scale microservices-frontend -i 3 -m 256M
cf scale checkout-service -i 3 -m 256M
cf scale recommendation-service -i 2 -m 512M

# Check current scaling
cf app microservices-frontend
```

### Health Monitoring Setup
Create a monitoring script:

```bash
cat > health-monitor.sh << 'EOF'
#!/bin/bash
echo "🏥 Checking microservices health..."

declare -a ENDPOINTS=(
    "https://microservices-demo.apps.tp.penso.io/_healthz"
    "https://cart-service.apps.tp.penso.io"
    "https://productcatalog-service.apps.tp.penso.io"
    "https://currency-service.apps.tp.penso.io"
    "https://payment-service.apps.tp.penso.io"
    "https://shipping-service.apps.tp.penso.io"
    "https://email-service.apps.tp.penso.io"
    "https://checkout-service.apps.tp.penso.io"
    "https://recommendation-service.apps.tp.penso.io"
    "https://ad-service.apps.tp.penso.io"
)

for endpoint in "${ENDPOINTS[@]}"; do
    if curl -f -s -o /dev/null --max-time 10 "$endpoint"; then
        echo "✅ $endpoint is healthy"
    else
        echo "❌ $endpoint health check failed"
    fi
done
EOF

chmod +x health-monitor.sh
./health-monitor.sh
```

## Troubleshooting

### Common Issues

#### 1. Docker Image Pull Failures
```bash
# Check if Docker is enabled
cf feature-flags | grep diego_docker

# Verify image names in manifest
# Images should be accessible from:
# us-central1-docker.pkg.dev/google-samples/microservices-demo/
```

#### 2. Service Binding Issues
```bash
# Check Valkey service status
cf service valkey-cart

# Rebind service if needed
cf unbind-service cart-service valkey-cart
cf bind-service cart-service valkey-cart
cf restage cart-service
```

#### 3. Inter-Service Communication Failures
```bash
# Test connectivity from within an app
cf ssh microservices-frontend
# Inside container:
curl -I https://cart-service.apps.tp.penso.io

# Check environment variables
cf env microservices-frontend | grep SERVICE_ADDR
```

#### 4. Memory Issues
```bash
# Check memory usage
cf app microservices-frontend

# Increase memory if needed
cf scale microservices-frontend -m 256M

# Check for memory-related crashes
cf logs microservices-frontend --recent | grep -i "memory\|oom"
```

#### 5. Route Conflicts
```bash
# List all routes
cf routes

# Delete conflicting routes
cf delete-route apps.tp.penso.io --hostname microservices-demo

# Re-map routes
cf map-route microservices-frontend apps.tp.penso.io --hostname microservices-demo
```

### Performance Issues

#### High Response Times
```bash
# Scale horizontally
cf scale microservices-frontend -i 4
cf scale checkout-service -i 3

# Scale vertically
cf scale recommendation-service -m 1024M

# Check application metrics
cf app microservices-frontend
```

#### Load Testing
The load generator is included in the deployment:
```bash
# Check load generator status
cf app load-generator

# Adjust load parameters by updating environment variables
cf set-env load-generator USERS 20
cf set-env load-generator RATE 2
cf restage load-generator
```

## Security Considerations

### 1. HTTPS Configuration
All inter-service communication is configured for HTTPS on port 443:

```yaml
# Service addresses use HTTPS
CART_SERVICE_ADDR: cart-service.apps.tp.penso.io:443
```

### 2. Service Isolation
Services are deployed as separate CF applications with individual routes and security groups.

### 3. Secrets Management
For production deployments, use CF user-provided services for secrets:

```bash
# Create secrets service
cf create-user-provided-service app-secrets -p '{
  "redis_password": "secure-redis-password",
  "api_keys": "your-api-keys"
}'

# Bind to applications
cf bind-service cart-service app-secrets
cf restage cart-service
```

### 4. Network Policies (if supported)
```bash
# Add network policies to restrict service-to-service communication
cf add-network-policy microservices-frontend cart-service --protocol tcp --port 8080
cf add-network-policy checkout-service payment-service --protocol tcp --port 50051
```

## Production Readiness

### Pre-Production Checklist
- [ ] Valkey service is created and accessible
- [ ] All applications are deployed and started
- [ ] Health checks are passing for all services
- [ ] Inter-service communication is working
- [ ] Frontend is accessible via browser
- [ ] Load balancing is configured (multiple instances)
- [ ] Logging is centralized
- [ ] Monitoring and alerting are set up
- [ ] Scaling policies are defined
- [ ] Backup procedures are documented

### Production Configuration
```bash
# Recommended production scaling
cf scale microservices-frontend -i 3 -m 256M
cf scale checkout-service -i 3 -m 256M
cf scale cart-service -i 2 -m 256M
cf scale recommendation-service -i 2 -m 512M
cf scale ad-service -i 2 -m 512M

# Disable load generator in production
cf stop load-generator
```

## Backup and Recovery

### Configuration Backup
```bash
# Backup current application configuration
cf curl /v3/apps > apps-backup.json
cf curl /v3/services > services-backup.json

# Backup manifest file
cp cf_manifests.yaml cf_manifests.backup.yaml
```

### Service Data Backup
```bash
# Valkey data backup (depends on service provider)
# Consult your CF provider's documentation for Valkey backup procedures

# For external Valkey, implement your own backup strategy
```

### Disaster Recovery
```bash
# Quick recovery procedure:
# 1. Recreate Valkey service
cf create-service valkey shared-vm valkey-cart

# 2. Deploy applications
cf push -f cf_manifests.yaml

# 3. Verify deployment
./health-monitor.sh
```

## Cleanup

### Remove All Applications and Services
```bash
# Delete applications
cf delete microservices-frontend -f
cf delete cart-service -f
cf delete productcatalog-service -f
cf delete currency-service -f
cf delete payment-service -f
cf delete shipping-service -f
cf delete email-service -f
cf delete checkout-service -f
cf delete recommendation-service -f
cf delete ad-service -f
cf delete load-generator -f

# Delete services
cf delete-service valkey-cart -f

# Delete routes (if needed)
cf delete-route apps.tp.penso.io --hostname microservices-demo -f
cf delete-route apps.tp.penso.io --hostname cart-service -f
# ... delete other routes if needed
```

### Quick Cleanup Script
```bash
cat > cleanup.sh << 'EOF'
#!/bin/bash
echo "🧹 Cleaning up microservices deployment..."

# Delete applications
for app in microservices-frontend cart-service productcatalog-service currency-service payment-service shipping-service email-service checkout-service recommendation-service ad-service load-generator; do
    if cf app $app > /dev/null 2>&1; then
        echo "Deleting $app..."
        cf delete $app -f
    fi
done

# Delete services
cf delete-service valkey-cart -f

echo "✅ Cleanup completed!"
EOF

chmod +x cleanup.sh
./cleanup.sh
```

## Next Steps

### Development and Customization
1. **Fork the Application**: Modify services for your specific business needs
2. **CI/CD Integration**: Set up automated deployment pipelines
3. **API Gateway**: Add an API gateway for external API management
4. **Service Mesh**: Consider Istio or similar for advanced traffic management

### Advanced Monitoring
1. **APM Integration**: Integrate with New Relic, Dynatrace, or Datadog
2. **Custom Metrics**: Add application-specific metrics
3. **Distributed Tracing**: Implement request tracing across services

### Scaling and Performance
1. **Auto-Scaling**: Set up auto-scaling policies based on metrics
2. **Caching**: Implement Valkey caching for frequently accessed data
3. **CDN**: Use a CDN for static assets

## Support and Resources

- **Cloud Foundry Documentation**: [docs.cloudfoundry.org](https://docs.cloudfoundry.org)
- **CF CLI Reference**: [cli.cloudfoundry.org](https://cli.cloudfoundry.org)
- **Original Project**: [GitHub - GoogleCloudPlatform/microservices-demo](https://github.com/GoogleCloudPlatform/microservices-demo)
- **Docker Images**: [Google Cloud Artifact Registry](https://console.cloud.google.com/artifacts/browse/google-samples)

For environment-specific issues with `apps.tp.penso.io`, contact your Cloud Foundry platform administrator.

---

## Quick Reference

### Service URLs (after deployment)
- **Frontend**: https://microservices-demo.apps.tp.penso.io
- **Cart Service**: https://cart-service.apps.tp.penso.io
- **Product Catalog**: https://productcatalog-service.apps.tp.penso.io
- **Currency Service**: https://currency-service.apps.tp.penso.io
- **Payment Service**: https://payment-service.apps.tp.penso.io
- **Shipping Service**: https://shipping-service.apps.tp.penso.io
- **Email Service**: https://email-service.apps.tp.penso.io
- **Checkout Service**: https://checkout-service.apps.tp.penso.io
- **Recommendation Service**: https://recommendation-service.apps.tp.penso.io
- **Ad Service**: https://ad-service.apps.tp.penso.io

### Common Commands
```bash
# Check all app status
cf apps

# Check all services
cf services

# Quick health check
curl -I https://microservices-demo.apps.tp.penso.io/_healthz

# View frontend logs
cf logs microservices-frontend

# Scale frontend
cf scale microservices-frontend -i 3 -m 256M
```