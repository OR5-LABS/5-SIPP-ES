# build.ps1 — Build & run the 5-SIPP-ES SoC on Windows (Icarus Verilog 12+)
# Usage:  .\build.ps1            -> build and simulate
#         .\build.ps1 trace      -> build and simulate with +TRACE=1
#         .\build.ps1 clean      -> delete build artifacts

param([string]$Action = "sim")

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

$IVL = "C:\iverilog\bin\iverilog.exe"
$VVP = "C:\iverilog\bin\vvp.exe"

if ($Action -eq "clean") {
    if (Test-Path "sim")            { Remove-Item -Recurse -Force "sim" }
    if (Test-Path "programs\build") { Remove-Item -Recurse -Force "programs\build" }
    Get-ChildItem -Filter "*.vcd"   -ErrorAction SilentlyContinue | Remove-Item
    Write-Host "Cleaned."
    return
}

New-Item -ItemType Directory -Force -Path "sim" | Out-Null
New-Item -ItemType Directory -Force -Path "programs\build" | Out-Null

# Generate test program
python programs\build_smoke.py
if ($LASTEXITCODE -ne 0) { throw "build_smoke.py failed" }

# Source list (order matters: package first)
$srcs = @(
    "rtl\core\five_sipp_es_pkg.sv",
    "rtl\core\five_sipp_es_alu.sv",
    "rtl\core\five_sipp_es_regfile.sv",
    "rtl\core\five_sipp_es_decode.sv",
    "rtl\core\five_sipp_es_compress.sv",
    "rtl\core\five_sipp_es_hazard.sv",
    "rtl\core\five_sipp_es_pmp.sv",
    "rtl\core\five_sipp_es_csr.sv",
    "rtl\core\five_sipp_es_core.sv",
    "rtl\soc\five_sipp_es_bram.sv",
    "rtl\soc\five_sipp_es_uart.sv",
    "rtl\soc\five_sipp_es_clint.sv",
    "rtl\soc\five_sipp_es_plic.sv",
    "rtl\soc\five_sipp_es_clic.sv",
    "rtl\soc\five_sipp_es_keccak.sv",
    "rtl\soc\five_sipp_es_trng.sv",
    "rtl\soc\five_sipp_es_gpio.sv",
    "rtl\soc\five_sipp_es_pwm.sv",
    "rtl\soc\five_sipp_es_wdt.sv",
    "rtl\soc\five_sipp_es_spi.sv",
    "rtl\soc\five_sipp_es_soc.sv",
    "rtl\core\five_sipp_es_assertions.sv",
    "tb\tb_five_sipp_es.sv"
)

Write-Host "Compiling with Icarus Verilog..."
& $IVL -g2012 -I rtl\core -I rtl\soc -o sim\tb_five_sipp_es @srcs
if ($LASTEXITCODE -ne 0) { throw "iverilog failed" }

Write-Host "Running simulation..."
$plusargs = @("+IMEM=programs\build\smoke.hex")
if ($Action -eq "trace") { $plusargs += "+TRACE=1" }

$log = & $VVP sim\tb_five_sipp_es @plusargs 2>&1 | ForEach-Object { "$_" }
$log | Write-Host
# The testbench ends with $finish (exit 0) whatever the verdict, so check the
# log: require the PASS line and no assertion error ("ERROR:" from $error).
if (-not ($log -match '^\[TB\] PASS') -or ($log -match '^ERROR')) {
    Write-Host "SMOKE: FAIL"
    exit 1
}
Write-Host "SMOKE: PASS"
exit 0
