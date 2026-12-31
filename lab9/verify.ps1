$ErrorActionPreference = "Stop"
$project = "invcheck" + [guid]::NewGuid().ToString("N")
function Invoke-CheckDocker {
    docker @args
    if ($LASTEXITCODE) { throw "Docker verification failed" }
}
if (!(Test-Path .lab9-tls)) { python lab9/certs.py }
if (!(Test-Path .lab9-tls/foreign)) { python lab9/certs.py .lab9-tls/foreign }
$env:DB_PASSWORD = [guid]::NewGuid().ToString("N")
$env:AUTH_JWT_SECRET = [guid]::NewGuid().ToString("N")
$env:INVENTORY_PORT = "0"
try {
    Invoke-CheckDocker compose -p $project up -d --wait --no-build
    Invoke-CheckDocker compose -p $project exec -T inventory-db psql -U inventory -c "INSERT INTO inventory(product_id,quantity_available,quantity_reserved) VALUES(1,10,0)"
    Invoke-CheckDocker compose -p $project run --rm probe
} finally {
    docker compose -p $project --profile test down -v
}
