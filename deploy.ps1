param(
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [switch]$Promote
)
$ErrorActionPreference = 'Stop'
function Invoke-Checked {
    $command, $parameters = $args
    & $command @parameters
    if ($LASTEXITCODE -ne 0) { throw "Command failed: $args" }
}
function Test-Service([int]$Port) {
    $url = "http://127.0.0.1:$Port"
    Invoke-Checked curl.exe -fsS --retry 10 --retry-all-errors --retry-delay 1 --max-time 5 "$url/health"
    $health = Invoke-RestMethod "$url/health" -TimeoutSec 5
    $index = Invoke-RestMethod "$url/" -TimeoutSec 5
    $index | ConvertTo-Json -Compress
    if ($health.status -cne 'ok' -or $index.version -cne $Version) { throw 'Unexpected response' }
}
$timer = [Diagnostics.Stopwatch]::StartNew()
$source = "localhost:8081/docker/kobrijk/pipeline-lab:$Version"
$stage = "localhost:8081/docker-staging-local/pipeline-lab:$Version"
$env:APP_VERSION = $Version
$compose = Join-Path $PSScriptRoot 'docker-compose.deploy.yml'
if ($Promote) {
    Invoke-Checked docker pull $source
    Invoke-Checked docker tag $source $stage
    Invoke-Checked docker push $stage
    Invoke-Checked docker run -d --name pipeline-stage-check -p 127.0.0.1:18080:8000 $stage
    try { Test-Service 18080 }
    finally { Invoke-Checked docker rm -f pipeline-stage-check }
    Invoke-Checked jf rt docker-promote pipeline-lab docker-staging-local docker-release-local "--source-tag=$Version" --copy
    Invoke-Checked jf rt s "docker-release-local/pipeline-lab/$Version/*"
}
Invoke-Checked docker compose -f $compose pull
Invoke-Checked docker compose -f $compose up -d --no-build
Invoke-Checked docker compose -f $compose ps
Test-Service 8080
"Elapsed seconds: {0:N2}" -f $timer.Elapsed.TotalSeconds
