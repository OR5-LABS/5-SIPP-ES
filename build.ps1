# build.ps1 — Build & run the Vajra SoC on Windows (Icarus Verilog 12+)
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
    "rtl\core\vajra_pkg.sv",
    "rtl\core\vajra_alu.sv",
    "rtl\core\vajra_regfile.sv",
    "rtl\core\vajra_decode.sv",
    "rtl\core\vajra_compress.sv",
    "rtl\core\vajra_hazard.sv",
    "rtl\core\vajra_pmp.sv",
    "rtl\core\vajra_csr.sv",
    "rtl\core\vajra_core.sv",
    "rtl\soc\vajra_bram.sv",
    "rtl\soc\vajra_uart.sv",
    "rtl\soc\vajra_clint.sv",
    "rtl\soc\vajra_plic.sv",
    "rtl\soc\vajra_clic.sv",
    "rtl\soc\vajra_keccak.sv",
    "rtl\soc\vajra_trng.sv",
    "rtl\soc\vajra_gpio.sv",
    "rtl\soc\vajra_pwm.sv",
    "rtl\soc\vajra_wdt.sv",
    "rtl\soc\vajra_spi.sv",
    "rtl\soc\vajra_soc.sv",
    "rtl\core\vajra_assertions.sv",
    "tb\tb_vajra.sv"
)

Write-Host "Compiling with Icarus Verilog..."
& $IVL -g2012 -I rtl\core -I rtl\soc -o sim\tb_vajra @srcs
if ($LASTEXITCODE -ne 0) { throw "iverilog failed" }

Write-Host "Running simulation..."
$plusargs = @("+IMEM=programs\build\smoke.hex")
if ($Action -eq "trace") { $plusargs += "+TRACE=1" }

$log = & $VVP sim\tb_vajra @plusargs 2>&1 | ForEach-Object { "$_" }
$log | Write-Host
# The testbench ends with $finish (exit 0) whatever the verdict, so check the
# log: require the PASS line and no assertion error ("ERROR:" from $error).
if (-not ($log -match '^\[TB\] PASS') -or ($log -match '^ERROR')) {
    Write-Host "SMOKE: FAIL"
    exit 1
}
Write-Host "SMOKE: PASS"
exit 0
