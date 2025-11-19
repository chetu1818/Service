# ========== CONFIG ==========
$port = 8080
$logFile = "C:\MonitoringService.log"
# ============================

function Write-Log($msg) {
    $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    Add-Content -Path $logFile -Value "$timestamp  $msg"
}

Write-Log "=== Monitoring Service Starting ==="

# Validate URL ACL (otherwise listener.Start crashes)
try {
    # Test ACL by opening a dummy listener (does not actually start)
    $test = netsh http show urlacl url="http://*:$port/" 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Log "URLACL missing — adding it now."
        netsh http add urlacl url="http://*:$port/" user="Everyone" >$null
    }
} catch {
    Write-Log "Failed to verify/add URLACL: $_"
}

# Create listener
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://*:$port/")

while ($true) {
    try {
        if (-not $listener.IsListening) {
            $listener.Start()
            Write-Log "Listener started on port $port"
        }

        # Wait for incoming request (blocking)
        $context = $listener.GetContext()

        # Services to report
        $services = @(
            "redis", "w3svc", "Spooler", "SQLSERVERAGENT", "MSSQLSERVER",
            "MongoDB", "TeamCity Server", "XYZ", "BrainPayrollWindowsServices",
            "TCBuildAgent", "grafana", "OctopusDeploy",
            "OctopusDeploy Tentacle", "OctopusDeploy Tentacle: Worker1"
        )

        $statusList = foreach ($s in $services) {
            try {
                $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
                [PSCustomObject]@{
                    ServiceName = $s
                    Status      = if ($svc) { $svc.Status.ToString() } else { "Not Found" }
                }
            } catch {
                [PSCustomObject]@{ ServiceName = $s; Status = "Error" }
            }
        }

        $json = $statusList | ConvertTo-Json -Depth 3
        $buffer = [System.Text.Encoding]::UTF8.GetBytes($json)

        $response = $context.Response
        $response.StatusCode = 200
        $response.ContentType = "application/json"
        $response.ContentLength64 = $buffer.Length
        $response.OutputStream.Write($buffer, 0, $buffer.Length)
        $response.OutputStream.Close()

    }
    catch {
        Write-Log "Error in loop: $_"
        Start-Sleep -Seconds 2   # Prevent immediate crash
    }
}

# Never reached, but kept for safety
try {
    if ($listener.IsListening) {
        $listener.Stop()
        Write-Log "Listener stopped."
    }
} catch {
    Write-Log "Failed to stop listener: $_"
}
