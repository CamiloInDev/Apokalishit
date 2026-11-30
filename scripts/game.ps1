# game.ps1 — abre Godot, corre la arena o los tests headless.
#
#   re game            -> editor de Godot
#   re game -Play      -> jugar la arena (ESC para salir)
#   re game -Play -Model -> arena con el modelo low-poly propio (.glb)
#   re game -Play -AB    -> test A/B ciego (measured vs uniform)
#   re game -Test      -> tests headless (combate + retiming + modelo + brazo + clip de hueso + dano + luchador + amago + instancias + tecnicas de mods + zonas + facciones + armadura + ia + selector de clip + economia + escuadra + mundo + descendente + botin + calidades de armadura + dialogo + tratamiento + equipo instanciado + inventario + guardado + ia enemiga + saludo de PNJ + efectos de dialogo + posiciones + perfiles de faccion + pack de texto propio)
#
# No toca nada del proyecto: solo lanza el ejecutable de %USERPROFILE%\rea-tools.

[CmdletBinding()]
param(
    [switch]$Play,
    [switch]$Test,
    [switch]$Model,
    [switch]$AB,
    [switch]$Gallery,
    [switch]$Camp,
    [switch]$Plaza,
    [switch]$Mods,
    [int]$Rounds = 0,
    [switch]$DryRun,
    # Argumentos extra para la escena (p. ej. `--mods --rounds=3` en -AB).
    # Llegan tras `--`, que es donde Godot expone `OS.get_cmdline_user_args()`.
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Extra
)

$ErrorActionPreference = 'Stop'
$Root   = Split-Path -Parent $PSScriptRoot
$Game   = Join-Path $Root 'game'
$Godot  = Join-Path $env:USERPROFILE 'rea-tools\godot\Godot_v4.7.2-stable_win64_console.exe'
$Editor = Join-Path $env:USERPROFILE 'rea-tools\godot\Godot_v4.7.2-stable_win64.exe'

if (-not (Test-Path $Godot)) {
    throw "Falta Godot. Ejecuta: .\re.cmd get-tools"
}

if ($Test) {
    $failed = 0
    foreach ($suite in @('test_combat.gd', 'test_retiming.gd', 'test_model.gd', 'test_arm.gd', 'test_bone_clip.gd', 'test_damage.gd', 'test_fighter.gd', 'test_feint.gd', 'test_equipment.gd', 'test_combat_mods.gd', 'test_body_parts.gd', 'test_faction.gd', 'test_armor_slots.gd', 'test_ai_director.gd', 'test_clip_selector.gd', 'test_economy.gd', 'test_squad_arena.gd', 'test_world_map.gd', 'test_clip_downward.gd', 'test_arena_loot.gd', 'test_armor_grades.gd', 'test_dialogue.gd', 'test_treatment.gd', 'test_fighter_equipment.gd', 'test_inventory.gd', 'test_game_state.gd', 'test_enemy_ai.gd', 'test_npc_talk.gd', 'test_dialogue_effects.gd', 'test_world_positions.gd', 'test_faction_profile.gd', 'test_clip_heavy.gd', 'test_clip_bigchop.gd', 'test_clip_combo.gd', 'test_text_pack.gd', 'test_clip_fit.gd', 'test_acceptance_clips.gd', 'test_soak_arena.gd', 'test_budget_perf.gd', 'test_ab_ui.gd', 'test_clip_gallery.gd', 'test_limb_visual.gd', 'test_prosthetics.gd', 'test_auto_combat.gd', 'test_run_state.gd', 'test_clip_visual.gd', 'test_progression.gd', 'test_travel.gd', 'test_walk_cycle.gd', 'test_weapon_meshes.gd', 'test_weapon_visual.gd', 'test_plaza.gd', 'test_integration.gd', 'test_armor_meshes.gd', 'test_armor_visual.gd', 'test_guard_pose.gd')) {
        Write-Host "`n=== $suite ==="
        & $Godot --headless --path $Game -s "scripts/$suite"
        if ($LASTEXITCODE -ne 0) { $failed++ }
    }
    if ($failed -gt 0) { Write-Host "`n$failed suite(s) con fallos" -ForegroundColor Red }
    exit $failed
}

if ($Play) {
    $list = @("--path", "`"$Game`"")
    if ($Camp) {
        $list += "scenes/new_run.tscn"
    } elseif ($Plaza) {
        $list += "scenes/plaza.tscn"
    } elseif ($AB) {
        $list += "scenes/ab_test.tscn"
    } elseif ($Gallery) {
        $list += "scenes/clip_gallery.tscn"
    } elseif ($Model) {
        $list += "scenes/arena_model.tscn"
    }
    # Argumentos de escena: los switches propios y los que lleguen por la cola.
    # PowerShell puede partir `--rounds=3` en `--rounds 3`: se vuelve a unir.
    $scene = @()
    if ($Extra) { $scene += $Extra }
    if ($Mods) { $scene += "--mods" }
    if ($Rounds -gt 0) { $scene += "--rounds=$Rounds" }
    $norm = @()
    $i = 0
    while ($i -lt $scene.Count) {
        $a = [string]$scene[$i]
        if ($a -eq "--rounds" -and ($i + 1) -lt $scene.Count -and
                ([string]$scene[$i + 1]) -match '^\d+$') {
            $norm += "--rounds=" + [string]$scene[$i + 1]
            $i += 2
            continue
        }
        $norm += $a
        $i += 1
    }
    if ($norm.Count -gt 0) {
        $list += "--"
        $list += $norm
    }
    $line = ($list -join ' ')
    if ($DryRun) {
        Write-Host "$Editor $line"
        return
    }
    if (-not (Test-Path $Editor)) { throw "Falta el ejecutable GUI: $Editor" }
    Start-Process -FilePath $Editor -ArgumentList $list
    return
}

if ($DryRun) {
    Write-Host "$Editor --editor --path `"$Game`""
    return
}

if (-not (Test-Path $Editor)) { throw "Falta el ejecutable GUI: $Editor" }
Start-Process -FilePath $Editor -ArgumentList "--editor", "--path", "`"$Game`""
Write-Host "Godot editor abierto en: $Game"
