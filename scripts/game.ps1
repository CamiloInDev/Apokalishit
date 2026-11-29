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
    [switch]$AB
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
    foreach ($suite in @('test_combat.gd', 'test_retiming.gd', 'test_model.gd', 'test_arm.gd', 'test_bone_clip.gd', 'test_damage.gd', 'test_fighter.gd', 'test_feint.gd', 'test_equipment.gd', 'test_combat_mods.gd', 'test_body_parts.gd', 'test_faction.gd', 'test_armor_slots.gd', 'test_ai_director.gd', 'test_clip_selector.gd', 'test_economy.gd', 'test_squad_arena.gd', 'test_world_map.gd', 'test_clip_downward.gd', 'test_arena_loot.gd', 'test_armor_grades.gd', 'test_dialogue.gd', 'test_treatment.gd', 'test_fighter_equipment.gd', 'test_inventory.gd', 'test_game_state.gd', 'test_enemy_ai.gd', 'test_npc_talk.gd', 'test_dialogue_effects.gd', 'test_world_positions.gd', 'test_faction_profile.gd', 'test_clip_heavy.gd', 'test_clip_bigchop.gd', 'test_clip_combo.gd', 'test_text_pack.gd', 'test_clip_fit.gd', 'test_acceptance_clips.gd', 'test_soak_arena.gd', 'test_budget_perf.gd')) {
        Write-Host "`n=== $suite ==="
        & $Godot --headless --path $Game -s "scripts/$suite"
        if ($LASTEXITCODE -ne 0) { $failed++ }
    }
    if ($failed -gt 0) { Write-Host "`n$failed suite(s) con fallos" -ForegroundColor Red }
    exit $failed
}

if ($Play) {
    if (-not (Test-Path $Editor)) { throw "Falta el ejecutable GUI: $Editor" }
    if ($AB) {
        Start-Process -FilePath $Editor -ArgumentList "--path", "`"$Game`"", "scenes/ab_test.tscn"
    } elseif ($Model) {
        Start-Process -FilePath $Editor -ArgumentList "--path", "`"$Game`"", "scenes/arena_model.tscn"
    } else {
        Start-Process -FilePath $Editor -ArgumentList "--path", "`"$Game`""
    }
    return
}

if (-not (Test-Path $Editor)) { throw "Falta el ejecutable GUI: $Editor" }
Start-Process -FilePath $Editor -ArgumentList "--editor", "--path", "`"$Game`""
Write-Host "Godot editor abierto en: $Game"
