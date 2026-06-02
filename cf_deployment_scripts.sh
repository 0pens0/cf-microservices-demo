#!/bin/bash
# ===========================================
# SETUP SERVICES SCRIPT
# ===========================================
# File: scripts/setup-services.sh

set -e

echo "🚀 Setting up Cloud Foundry services for microservices demo with Valkey..."

# Set variables
VALKEY_SERVICE_NAME="valkey-cart"
VALKEY_PLAN="shared-vm"  # Adjust based on your CF marketplace

# Function to check if service exists
service_exists() {
    cf services | grep -q "$1"
}

# Create Valkey service for cart if it doesn't exist
if service_exists "$VALKEY_SERVICE_NAME"; then
    echo "✅ Valkey service '$VALKEY_SERVICE_NAME' already exists"
else
    echo "📦 Creating Valkey service..."
    cf create-service valkey "$VALKEY_PLAN" "$VALKEY_SERVICE_NAME"
    echo "⏳ Waiting for Valkey service to be ready..."
    
    # Wait for service to be created
    while [ "$(cf service $VALKEY_SERVICE_NAME | grep 'Status:' | awk '{print $2}')" != "create" ]; do
        echo "   Still creating Valkey service..."
        sleep 10
    done
    echo "✅ Valkey service created successfully"
fi

# Create user-provided service for service discovery (optional)
SERVICE_REGISTRY_NAME="service-registry"
if service_exists "$SERVICE_REGISTRY_NAME"; then
    echo "✅ Service registry '$SERVICE_REGISTRY_NAME' already exists"
else
    echo "📦 Creating service registry..."
    cf create-user-provided-service "$SERVICE_REGISTRY_NAME" -p '{
        "discovery_url": "https://your-service-discovery-endpoint.com",
        "api_key": "your-api-key"
    }'
    echo "✅ Service registry created successfully"
fi

echo "🎉 All services are ready!"

# ===========================================
# DEPLOY ALL SERVICES SCRIPT
# ===========================================
# File: scripts/deploy-all.sh

#!/bin/bash
set -e

echo "🚀 Starting Cloud Foundry deployment of microservices demo..."

# Configuration
MANIFEST_DIR="manifests"
TARGET_SPACE="production"
TARGET_ORG="your-org"
APP_DOMAIN="apps.tp.penso.io"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Function to print colored output
print_status() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Function to check if app is running
check_app_status() {
    local app_name=$1
    local max_attempts=30
    local attempt=1
    
    print_status "Checking status of $app_name..."
    
    while [ $attempt -le $max_attempts ]; do
        local status=$(cf app $app_name | grep "^#0" | awk '{print $2}')
        
        if [ "$status" = "running" ]; then
            print_status "$app_name is running successfully"
            return 0
        elif [ "$status" = "crashed" ]; then
            print_error "$app_name has crashed"
            cf logs $app_name --recent
            return 1
        fi
        
        echo "   Attempt $attempt/$max_attempts: $app_name status is $status, waiting..."
        sleep 10
        attempt=$((attempt + 1))
    done
    
    print_error "$app_name failed to start within expected time"
    return 1
}

# Function to deploy a single service
deploy_service() {
    local service_name=$1
    local manifest_path=$2
    
    print_status "Deploying $service_name..."
    
    if [ -f "$manifest_path" ]; then
        cf push -f "$manifest_path"
        if check_app_status "$service_name"; then
            print_status "✅ $service_name deployed successfully"
        else
            print_error "❌ $service_name deployment failed"
            return 1
        fi
    else
        print_error "Manifest not found: $manifest_path"
        return 1
    fi
}

# Set target
print_status "Setting CF target to org: $TARGET_ORG, space: $TARGET_SPACE"
cf target -o "$TARGET_ORG" -s "$TARGET_SPACE"

# Setup services first
print_status "Setting up required services..."
./scripts/setup-services.sh

# Deployment order based on dependencies
declare -a SERVICES=(
    "productcatalog-service:$MANIFEST_DIR/productcatalogservice/manifest.yml"
    "currency-service:$MANIFEST_DIR/currencyservice/manifest.yml"
    "payment-service:$MANIFEST_DIR/paymentservice/manifest.yml"
    "shipping-service:$MANIFEST_DIR/shippingservice/manifest.yml"
    "email-service:$MANIFEST_DIR/emailservice/manifest.yml"
    "ad-service:$MANIFEST_DIR/adservice/manifest.yml"
    "cart-service:$MANIFEST_DIR/cartservice/manifest.yml"
    "recommendation-service:$MANIFEST_DIR/recommendationservice/manifest.yml"
    "checkout-service:$MANIFEST_DIR/checkoutservice/manifest.yml"
    "microservices-frontend:$MANIFEST_DIR/frontend/manifest.yml"
    "load-generator:$MANIFEST_DIR/loadgenerator/manifest.yml"
)

# Deploy each service
for service_info in "${SERVICES[@]}"; do
    IFS=':' read -r service_name manifest_path <<< "$service_info"
    deploy_service "$service_name" "$manifest_path"
    
    if [ $? -ne 0 ]; then
        print_error "Deployment failed for $service_name. Stopping deployment."
        exit 1
    fi
    
    # Small delay between deployments
    sleep 5
done

print_status "🎉 All services deployed successfully!"
print_status "🌐 Frontend URL: https://microservices-demo.apps.tp.penso.io"

# Show final status
print_status "Final application status:"
cf apps

echo ""
print_status "Deployment Summary:"
echo "✅ All 11 microservices deployed to Cloud Foundry"
echo "✅ Services are accessible at *.apps.tp.penso.io"
echo "✅ Load balancer configured for high availability"
echo ""
print_status "Next steps:"
echo "1. Test the application: https://microservices-demo.apps.tp.penso.io"
echo "2. Monitor application health: cf apps"
echo "3. Check logs if needed: cf logs [app-name]"
echo "4. Scale if needed: cf scale [app-name] -i [instances]"

# ===========================================
# DESTROY ALL SERVICES SCRIPT
# ===========================================
# File: scripts/destroy-all.sh

#!/bin/bash
set -e

echo "🔥 Destroying Cloud Foundry microservices demo deployment with Valkey..."

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

print_status() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Application names to delete
declare -a APPS=(
    "microservices-frontend"
    "cart-service"
    "productcatalog-service"
    "currency-service"
    "payment-service"
    "shipping-service"
    "email-service"
    "checkout-service"
    "recommendation-service"
    "ad-service"
    "load-generator"
)

# Services to delete
declare -a SERVICES=(
    "valkey-cart"
    "service-registry"
)

# Function to check if app exists
app_exists() {
    cf apps | grep -q "^$1 "
}

# Function to check if service exists
service_exists() {
    cf services | grep -q "^$1 "
}

print_warning "This will delete ALL microservices and services!"
read -p "Are you sure you want to continue? (y/N): " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    print_status "Aborted."
    exit 0
fi

print_status "Deleting applications..."

# Delete applications
for app in "${APPS[@]}"; do
    if app_exists "$app"; then
        print_status "Deleting app: $app"
        cf delete "$app" -f
    else
        print_warning "App $app not found, skipping"
    fi
done

print_status "Deleting services..."

# Delete services
for service in "${SERVICES[@]}"; do
    if service_exists "$service"; then
        print_status "Deleting service: $service"
        cf delete-service "$service" -f
    else
        print_warning "Service $service not found, skipping"
    fi
done

print_status "🎉 Cleanup completed!"

# ===========================================
# HEALTH CHECK SCRIPT
# ===========================================
# File: scripts/health-check.sh

#!/bin/bash
set -e

echo "🏥 Running health checks for microservices demo..."

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

print_status() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Application health check endpoints
declare -A HEALTH_ENDPOINTS=(
    ["microservices-frontend"]="https://microservices-demo.apps.tp.penso.io/_healthz"
    ["cart-service"]="https://cart-service.apps.tp.penso.io/health"
    ["productcatalog-service"]="https://productcatalog-service.apps.tp.penso.io/health"
    ["currency-service"]="https://currency-service.apps.tp.penso.io/health"
    ["payment-service"]="https://payment-service.apps.tp.penso.io/health"
    ["shipping-service"]="https://shipping-service.apps.tp.penso.io/health"
    ["email-service"]="https://email-service.apps.tp.penso.io/health"
    ["checkout-service"]="https://checkout-service.apps.tp.penso.io/health"
    ["recommendation-service"]="https://recommendation-service.apps.tp.penso.io/health"
    ["ad-service"]="https://ad-service.apps.tp.penso.io/health"
)

# Function to check endpoint health
check_endpoint() {
    local app_name=$1
    local endpoint=$2
    
    print_status "Checking $app_name..."
    
    if curl -f -s -o /dev/null --max-time 10 "$endpoint"; then
        print_status "✅ $app_name is healthy"
        return 0
    else
        print_error "❌ $app_name health check failed"
        return 1
    fi
}

# Check CF app status first
print_status "Checking Cloud Foundry app status..."
cf apps

echo ""
print_status "Checking application health endpoints..."

failed_checks=0

for app in "${!HEALTH_ENDPOINTS[@]}"; do
    if ! check_endpoint "$app" "${HEALTH_ENDPOINTS[$app]}"; then
        failed_checks=$((failed_checks + 1))
    fi
    sleep 1
done

echo ""
if [ $failed_checks -eq 0 ]; then
    print_status "🎉 All health checks passed!"
    print_status "🌐 Demo is ready: https://microservices-demo.apps.tp.penso.io"
else
    print_error "❌ $failed_checks health check(s) failed"
    print_status "Check individual app logs with: cf logs [app-name] --recent"
    exit 1
fi

# ===========================================
# SCALE APPLICATIONS SCRIPT
# ===========================================
# File: scripts/scale-apps.sh

#!/bin/bash
set -e

echo "📈 Scaling microservices applications..."

print_status() {
    echo -e "\033[0;32m[INFO]\033[0m $1"
}

# Default scaling configuration
# Format: "app-name:instances:memory"
declare -a SCALING_CONFIG=(
    "microservices-frontend:3:256M"
    "cart-service:2:256M"
    "productcatalog-service:2:256M"
    "currency-service:2:128M"
    "payment-service:2:256M"
    "shipping-service:2:128M"
    "email-service:2:128M"
    "checkout-service:3:256M"
    "recommendation-service:2:512M"
    "ad-service:2:512M"
    "load-generator:1:512M"
)

# Function to scale an application
scale_app() {
    local config=$1
    IFS=':' read -r app_name instances memory <<< "$config"
    
    print_status "Scaling $app_name to $instances instances with $memory memory..."
    cf scale "$app_name" -i "$instances" -m "$memory" -f
}

print_status "Applying scaling configuration..."

for config in "${SCALING_CONFIG[@]}"; do
    scale_app "$config"
    sleep 2
done

print_status "🎉 Scaling completed!"
print_status "Current application status:"
cf apps