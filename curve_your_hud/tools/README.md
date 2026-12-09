# Build the Curve Your HUD material

These steps rebuild `Custom/hud_curve_clean` for Darktide. Run them in PowerShell from the `curve_your_hud` mod folder.

## 1. Compile the HLSL with DXC

Set the paths to your DXC executable and Python 3.10 or newer. The Python path below uses the copy included with Blender, which runs directly from PowerShell.

```powershell
$dxcPath = 'C:\Game Tools\dxc\dxc.exe'
$pythonPath = 'C:\Program Files\Blender Foundation\Blender 5.2\5.2\python\bin\python.exe'
$darktidePath = (Resolve-Path '..\..').Path

& $dxcPath -T ps_6_0 -E main -O3 -Fo '.\tools\hud_curve_clean.dxbc' '.\tools\hud_curve_clean.hlsl'
if ($LASTEXITCODE -ne 0) { throw 'DXC shader compilation failed.' }
```

DXC writes Shader Model 6.0 DXIL inside a DXBC container. You can inspect it with `& $dxcPath -dumpbin '.\tools\hud_curve_clean.dxbc'`.

## 2. Package the shader as a Darktide material

The two `.material.stream` files in this folder are copies of the Darktide material streams. `hud_material_effect_no_curve.material.stream` provides the GUI shader setup. `hud_material.material.stream` provides the curvature parameters and the `source` sampler. The patcher reads the full streams referenced by the extracted `.material` headers.

```powershell
& $pythonPath '.\tools\patch_hud_material.py' `
    --base '.\tools\hud_material_effect_no_curve.material.stream' `
    --donor '.\tools\hud_material.material.stream' `
    --dxbc '.\tools\hud_curve_clean.dxbc' `
    --oodle (Join-Path $darktidePath 'binaries\oo2core_9_win64.dll') `
    --output '.\Custom\hud_curve_clean'
if ($LASTEXITCODE -ne 0) { throw 'Darktide material packaging failed.' }
```

The output folder contains `hud_curve_clean.material`, its stream under `data/am/`, and `build.json`. Custom Assets installs the package for the mod. The material resource name is `content/mods/curve_your_hud/hud_curve_clean`.
