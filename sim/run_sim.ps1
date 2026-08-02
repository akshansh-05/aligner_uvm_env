# ==============================================================================
# Script:      run_sim.ps1 (PowerShell Simulation Runner for Windows)
# Description: Compiles and runs CFS Data Aligner UVM tests using QuestaSim
# ==============================================================================

param (
    [string]$Test = "cfs_algn_test_random",
    [string]$Verbosity = "UVM_MEDIUM",
    [string]$Seed = "random",
    [switch]$Clean,
    [switch]$Help
)

if ($Help) {
    Write-Host "=======================================================================" -ForegroundColor Cyan
    Write-Host " CFS Data Aligner UVM Simulation Runner (Windows / QuestaSim)" -ForegroundColor Cyan
    Write-Host "=======================================================================" -ForegroundColor Cyan
    Write-Host " Usage: .\run_sim.ps1 [-Test <testname>] [-Verbosity <UVM_NONE|LOW|MEDIUM|HIGH>]"
    Write-Host "                      [-Seed <random|number>] [-Clean] [-Help]"
    Write-Host ""
    Write-Host " Available Tests:"
    Write-Host "   - cfs_algn_test_base"
    Write-Host "   - cfs_algn_test_reg_access"
    Write-Host "   - cfs_algn_test_random"
    Write-Host "   - cfs_algn_test_random_rx_err"
    Write-Host ""
    Write-Host " Examples:"
    Write-Host "   .\run_sim.ps1 -Test cfs_algn_test_random"
    Write-Host "   .\run_sim.ps1 -Test cfs_algn_test_reg_access -Verbosity UVM_HIGH"
    Write-Host "   .\run_sim.ps1 -Clean"
    Write-Host "======================================================================="
    exit 0
}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ScriptDir

if ($Clean) {
    Write-Host "Cleaning up simulation artifacts..." -ForegroundColor Yellow
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue work, logs, *.log, *.wlf, *.vcd, transcript
    Write-Host "Clean complete." -ForegroundColor Green
    exit 0
}

New-Item -ItemType Directory -Force -Path "logs" | Out-Null
New-Item -ItemType Directory -Force -Path "work" | Out-Null

Write-Host "=======================================================================" -ForegroundColor Cyan
Write-Host " Compiling CFS Data Aligner RTL and UVM Testbench..." -ForegroundColor Cyan
Write-Host "=======================================================================" -ForegroundColor Cyan

vlib work
vmap work work
vlog -sv -timescale "1ns/1ps" +acc=all -f filelist.f -l logs/compile.log

if ($LASTEXITCODE -ne 0) {
    Write-Host "Compilation failed! Check logs/compile.log for details." -ForegroundColor Red
    exit 1
}

Write-Host "Compilation successful!" -ForegroundColor Green
Write-Host "=======================================================================" -ForegroundColor Cyan
Write-Host " Running Simulation: $Test (Verbosity: $Verbosity, Seed: $Seed)..." -ForegroundColor Cyan
Write-Host "=======================================================================" -ForegroundColor Cyan

$SeedArg = if ($Seed -eq "random") { "-sv_seed random" } else { "-sv_seed $Seed" }

vsim -c -do "run -all; quit -f" +UVM_TESTNAME=$Test +UVM_VERBOSITY=$Verbosity $SeedArg work.testbench -l "logs/sim_${Test}.log"

if ($LASTEXITCODE -eq 0) {
    Write-Host "Simulation completed successfully! Log: logs/sim_${Test}.log" -ForegroundColor Green
} else {
    Write-Host "Simulation failed or ended with errors. Log: logs/sim_${Test}.log" -ForegroundColor Red
}
