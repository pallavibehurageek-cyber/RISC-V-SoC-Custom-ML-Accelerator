param(
    [string]$VivadoBin = ""
)

$ErrorActionPreference = "Stop"

if ($VivadoBin -ne "") {
    if (-not (Test-Path $VivadoBin)) {
        throw "VivadoBin path does not exist: $VivadoBin"
    }
    $env:PATH = "$VivadoBin;$env:PATH"
}

foreach ($tool in @("xvlog", "xelab", "xsim")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Cannot find $tool. Add the Vivado bin directory to PATH or pass -VivadoBin."
    }
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
$sources = @(
    (Join-Path $repoRoot "rtl/hw/ddr3/ddr3_arbiter.v"),
    (Join-Path $repoRoot "rtl/hw/ddr3/axi_ddr3_adapter.v"),
    (Join-Path $PSScriptRoot "mig_ui_model.sv"),
    (Join-Path $PSScriptRoot "tb_axi_ddr3_adapter.sv")
)

foreach ($source in $sources) {
    if (-not (Test-Path $source)) {
        throw "Required source not found: $source"
    }
}

$tempRoot = if ($env:TEMP) { $env:TEMP } else { [System.IO.Path]::GetTempPath() }
$workDir = Join-Path $tempRoot "axi_ddr3_adapter_xsim"
New-Item -ItemType Directory -Force -Path $workDir | Out-Null

Push-Location $workDir
try {
    & xvlog --nolog -sv $sources
    if ($LASTEXITCODE -ne 0) {
        throw "xvlog compilation failed"
    }

    & xelab --nolog -timescale 1ns/1ps work.tb_axi_ddr3_adapter -s axi_ddr3_adapter_sim
    if ($LASTEXITCODE -ne 0) {
        throw "xelab elaboration failed"
    }

    $simulationOutput = & xsim --nolog axi_ddr3_adapter_sim -R 2>&1 | Out-String
    Write-Output $simulationOutput

    if ($LASTEXITCODE -ne 0 -or $simulationOutput -notmatch "TEST PASSED") {
        throw "AXI DDR3 adapter verification did not report TEST PASSED"
    }
}
finally {
    Pop-Location
}

Write-Output "AXI DDR3 adapter verification passed."
