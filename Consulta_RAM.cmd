@echo off
for /f "tokens=2 delims==" %%a in ('wmic OS get FreePhysicalMemory /value') do set FreeMemKB=%%a
for /f "tokens=2 delims==" %%b in ('wmic OS get TotalVisibleMemorySize /value') do set TotalMemKB=%%b

set /a FreeMemMB=%FreeMemKB% / 1024
set /a TotalMemMB=%TotalMemKB% / 1024

echo FreePhysicalMemory: %FreeMemMB% MB
echo TotalVisibleMemorySize: %TotalMemMB% MB