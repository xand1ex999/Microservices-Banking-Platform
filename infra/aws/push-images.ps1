param(
    [string]$Tag = (git rev-parse --short HEAD),
    [string]$Profile = "deployed",
    [string]$Region = "eu-west-2"
)

$ErrorActionPreference = "Stop"
if (-not (Get-Command aws -ErrorAction SilentlyContinue)) {
    $env:Path += ";C:\Program Files\Amazon\AWSCLIV2"
}
$services = "api-gateway", "auth-service", "banking-service", "notification-service"

$account = aws sts get-caller-identity --profile $Profile --query Account --output text
$registry = "$account.dkr.ecr.$Region.amazonaws.com"

aws ecr get-login-password --profile $Profile --region $Region |
    docker login --username AWS --password-stdin $registry
if ($LASTEXITCODE -ne 0) { throw "docker login to ECR failed" }

Push-Location (git rev-parse --show-toplevel)
try {
    foreach ($svc in $services) {
        $image = "$registry/deployed/${svc}:$Tag"
        Write-Host "==> $image"
        docker build --provenance=false -f "$svc/Dockerfile" -t $image .
        if ($LASTEXITCODE -ne 0) { throw "build failed: $svc" }
        docker push $image
        if ($LASTEXITCODE -ne 0) { throw "push failed: $svc" }
    }
}
finally {
    Pop-Location
}
