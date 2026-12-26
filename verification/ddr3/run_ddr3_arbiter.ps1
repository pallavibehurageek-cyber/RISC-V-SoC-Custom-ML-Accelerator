param(
    [int[]]$Seeds = @(1, 2, 3, 7, 42),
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
$arbiter  = Join-Path $repoRoot "rtl/hw/ddr3/ddr3_arbiter.v"
$migModel = Join-Path $PSScriptRoot "mig_ui_model.sv"
$testbench = Join-Path $PSScriptRoot "tb_ddr3_arbiter.sv"

foreach ($file in @($arbiter, $migModel, $testbench)) {
    if (-not (Test-Path $file)) {
        throw "Required simulation source not found: $file"
    }
}

$tempRoot = if ($env:TEMP) { $env:TEMP } else { [System.IO.Path]::GetTempPath() }
$workDir = Join-Path $tempRoot "ddr3_arbiter_xsim"
New-Item -ItemType Directory -Force -Path $workDir | Out-Null

Push-Location $workDir
$failedSeeds = @()

try {
    foreach ($seed in $Seeds) {
        Write-Output "===== DDR3 arbiter simulation: seed $seed ====="

        $seedHeader = Join-Path $workDir "ddr3_tb_seed.vh"
        $macroLine = [string][char]96 + "define DDR3_ARB_TB_SEED $seed"
        Set-Content -Path $seedHeader -Value $macroLine -Encoding ascii

        & xvlog --nolog -sv $seedHeader $arbiter $migModel $testbench
        if ($LASTEXITCODE -ne 0) {
            throw "xvlog compilation failed for seed $seed"
        }

        $snapshot = "ddr3_arbiter_sim_$seed"
        & xelab --nolog -timescale 1ps/1ps work.tb_ddr3_arbiter -s $snapshot
        if ($LASTEXITCODE -ne 0) {
            throw "xelab elaboration failed for seed $seed"
        }

        $simulationOutput = & xsim --nolog $snapshot -R 2>&1 | Out-String
        Write-Output $simulationOutput

        if ($LASTEXITCODE -ne 0 -or $simulationOutput -notmatch "TEST PASSED") {
            $failedSeeds += $seed
        }
    }
}
finally {
    Pop-Location
}

if ($failedSeeds.Count -gt 0) {
    Write-Output "DDR3 arbiter verification failed for seed(s): $($failedSeeds -join ', ')"
    exit 1
}

Write-Output "DDR3 arbiter verification passed for all seeds: $($Seeds -join ', ')"
