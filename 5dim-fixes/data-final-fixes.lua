-- 5Dim Fixes
-- Four independent data-final-fixes bundled into one mod:
--   1. 5Dim fusion generator throughput
--   2. 5Dim main-menu simulation steering
--   3. Alien Biomes water-cane autoplace
--   4. 5Dim roboport recharge threshold
-- The mod declares optional dependencies on 5dim_core, 5dim_space_age,
-- 5dim_enemies, 5dim_yeters, 5dim_logistic and alien-biomes, so its
-- data-final-fixes runs after those mods whenever they are installed.

-- ===========================================================================
-- 1. 5Dim fusion generator throughput
-- ===========================================================================
-- 5Dim's fusion generators scale their nominal output with tier:
--
--     entity.energy_source.output_flow_limit = power .. "MW"
--
-- but leave max_fluid_usage at the vanilla 2/s. Plasma power is
--
--     watts = (units/second) * heat_capacity * temperature
--
-- and vanilla is exactly 50 MW at 2/s and 1,000,000 C:
--     2 * 25 * 1e6 = 50e6
--
-- so every 5Dim tier is stuck at the vanilla 50 MW no matter what the tooltip
-- says. A tier 10 generator needs 76.9/s to reach its 1922 MW, not 2/s.
--
-- Fix: restore the vanilla power/plasma ratio on every fusion generator by
-- deriving max_fluid_usage from output_flow_limit and the plasma's heat
-- capacity. Quality scales output_flow_limit and max_fluid_usage by the same
-- factor, so the ratio stays correct for every tier and quality, and the
-- vanilla 50 MW generator is a no-op because it already satisfies the relation.

do
    local enabled = settings.startup["5dim-fusion-flow-fix-enabled"].value
    local multiplier = settings.startup["5dim-fusion-flow-fix-multiplier"].value

    local function parse_power(value)
        if type(value) == "number" then
            return value
        end
        if type(value) ~= "string" then
            return nil
        end

        local amount, unit = value:match("^%s*([%d%.eE%+%-]+)%s*([kKmMgGtT]?)")
        local number = tonumber(amount)
        if not number then
            return nil
        end

        local scale = ({ k = 1e3, m = 1e6, g = 1e9, t = 1e12 })[(unit or ""):lower()] or 1
        return number * scale
    end

    local function get_thermal_params(fluid_box)
        local name = fluid_box and fluid_box.filter
        local fluid = name and data.raw.fluid and data.raw.fluid[name]
        if not fluid then
            return nil
        end

        local heat_capacity = parse_power(fluid.heat_capacity)
        local temperature = fluid.default_temperature

        if not heat_capacity or heat_capacity <= 0 then
            return nil
        end
        if not temperature or temperature <= 0 then
            return nil
        end

        return heat_capacity, temperature
    end

    if enabled then
        local fixed, names = 0, {}

        for name, generator in pairs(data.raw["fusion-generator"] or {}) do
            local energy_source = generator.energy_source
            local nominal_watts = energy_source and parse_power(energy_source.output_flow_limit)
            local heat_capacity, temperature = get_thermal_params(generator.input_fluid_box)

            if nominal_watts and nominal_watts > 0 and heat_capacity then
                -- units per second needed to reach the nominal output at the fluid's base temperature
                local units_per_second = nominal_watts / (heat_capacity * temperature)

                -- max_fluid_usage is measured per tick
                local new_usage = units_per_second / 60 * multiplier

                if new_usage ~= generator.max_fluid_usage then
                    generator.max_fluid_usage = new_usage
                    fixed = fixed + 1
                    names[#names + 1] = string.format("%s=%.4f/s", name, units_per_second * multiplier)
                end
            end
        end

        if fixed > 0 then
            log(string.format("5dim-fixes (fusion): rescaled %d fusion generator(s): %s",
                fixed, table.concat(names, ", ")))
        end
    end
end

-- ===========================================================================
-- 2. 5Dim main-menu simulation compatibility
-- ===========================================================================
-- Runtime errors fixed here:
--   "Cannot execute command. Error: LuaMapSettings: unknown path steering"
--   "LuaEntity doesn't contain key fluidbox."
--   "'inventory index': real number expected got nil."
--
-- In Factorio 2.1 the MapSettings::steering field was removed; steering data
-- now lives on each unit prototype (see base/prototypes/entity/enemies.lua,
-- where units define `steering = { move = ..., stay = ... }`).
--
-- 5dim_enemies still builds extra main-menu simulations whose `init` script
-- contains these two obsolete lines:
--
--     game.map_settings.steering.moving.force_unit_fuzzy_goto_behavior = true
--     game.map_settings.steering.moving.radius = 2
--
-- Assigning to an unknown path throws at runtime, the whole simulation aborts,
-- and the main menu shows the error instead of the animated background.
--
-- Factorio 2.1.28 also removed two more APIs used by the 5Dim simulations:
--
--   * LuaEntity.fluidbox no longer exists. Fluid is accessed through
--     get_fluid/set_fluid with a FluidStorageIndex. The 5Dim defense_line and
--     perimeter_breach simulations prime flamethrower turrets by reading
--     entity.fluidbox, which throws before the rest of the scenario runs.
--   * defines.inventory.furnace_source and furnace_result were replaced by
--     crafter_input and crafter_output. The dust_progress simulation passes
--     the old nil values to LuaEntity.get_inventory, which throws.
--
-- This block runs in data-final-fixes, after 5dim_core has registered those
-- simulations, and rewrites every menu simulation script. Units then use
-- their prototype steering values (like vanilla 2.1 menu simulations), the
-- turret priming uses the new fluid API when the old one is absent, and the
-- furnace inventory lookup works on both old and new 2.1 builds.

do
    local OBSOLETE = "map_settings.steering"

    -- Drop every line that touches the removed map_settings.steering field.
    -- Line based on purpose: Lua patterns have no \r or \n character escapes, so a
    -- pattern like "[^\r\n]*" would silently match nothing.
    local function strip_obsolete_steering(script)
        if type(script) ~= "string" then
            return script, 0
        end

        local removed = 0
        local kept = {}

        for line in (script:gsub("[\r\n]+$", "") .. "\n"):gmatch("([^\n]*)\n") do
            if line:find(OBSOLETE, 1, true) then
                removed = removed + 1
            else
                kept[#kept + 1] = line
            end
        end

        if removed == 0 then
            return script, 0
        end

        return table.concat(kept, "\n"), removed
    end

    -- Replace the removed LuaEntity.fluidbox table with a guarded old-API
    -- read, falling back to the 2.1.28 set_fluid method. The actual priming
    -- block is kept intact for older 2.1 builds.
    local function patch_fluidbox_api(script)
        if type(script) ~= "string" then
            return script, 0
        end

        local count = 0
        local patched = script:gsub(
            'elseif entity%.type == "fluid%-turret" and entity%.fluidbox then\n'
                .. '([ \t]*)entity%.fluidbox%[1%] = '
                .. '({name = "light%-oil", amount = %d+, temperature = 25})',
            function(indent, fluid)
                count = count + 1
                local inner = indent .. "  "
                return 'elseif entity.type == "fluid-turret" then\n'
                    .. indent .. "if pcall(function() return entity.fluidbox end) then\n"
                    .. inner .. "entity.fluidbox[1] = " .. fluid .. "\n"
                    .. indent .. "else\n"
                    .. inner .. "pcall(function() entity:set_fluid(" .. fluid .. ", 1) end)\n"
                    .. indent .. "end"
            end)

        return patched, count
    end

    -- Use the new crafter inventory names when present, keeping the old names
    -- as a fallback for 2.1 builds before the rename.
    local function patch_furnace_inventory_api(script)
        if type(script) ~= "string" then
            return script, 0
        end

        local total = 0
        script, total = script:gsub(
            "defines%.inventory%.furnace_source",
            "(defines.inventory.crafter_input or defines.inventory.furnace_source)")
        local result_count
        script, result_count = script:gsub(
            "defines%.inventory%.furnace_result",
            "(defines.inventory.crafter_output or defines.inventory.furnace_result)")
        total = total + result_count

        return script, total
    end

    local SCRIPT_FIELDS = { "init", "update", "update_effects" }

    local utility_constants = data.raw["utility-constants"]
    local constants = utility_constants and utility_constants["default"]
    local simulations = constants and constants.main_menu_simulations

    if simulations then
        local patched, total_removed = 0, 0
        local total_fluidbox, total_inventory = 0, 0

        for name, simulation in pairs(simulations) do
            if type(simulation) == "table" then
                for _, field in ipairs(SCRIPT_FIELDS) do
                    local original = simulation[field]
                    if type(original) == "string" then
                        local cleaned, steering_removed = strip_obsolete_steering(original)
                        local fluid_fixed, fluid_count = patch_fluidbox_api(cleaned)
                        local inventory_fixed, inventory_count = patch_furnace_inventory_api(fluid_fixed)

                        if steering_removed > 0 then
                            total_removed = total_removed + steering_removed
                            patched = patched + 1
                            log(string.format(
                                "5dim-fixes (menu): %s.%s - removed %d obsolete map_settings.steering line(s)",
                                tostring(name), field, steering_removed))
                        end
                        if fluid_count > 0 then
                            total_fluidbox = total_fluidbox + fluid_count
                            patched = patched + 1
                            log(string.format(
                                "5dim-fixes (menu): %s.%s - patched %d obsolete LuaEntity.fluidbox access(es)",
                                tostring(name), field, fluid_count))
                        end
                        if inventory_count > 0 then
                            total_inventory = total_inventory + inventory_count
                            patched = patched + 1
                            log(string.format(
                                "5dim-fixes (menu): %s.%s - patched %d obsolete furnace inventory reference(s)",
                                tostring(name), field, inventory_count))
                        end

                        if steering_removed > 0 or fluid_count > 0 or inventory_count > 0 then
                            simulation[field] = inventory_fixed
                        end
                    end
                end
            end
        end

        log(string.format(
            "5dim-fixes (menu): done - %d script(s) patched, %d steering line(s) removed, "
                .. "%d fluidbox access(es) patched, %d furnace inventory reference(s) patched",
            patched, total_removed, total_fluidbox, total_inventory))
    else
        log("5dim-fixes (menu): no main_menu_simulations found, nothing to do")
    end
end

-- ===========================================================================
-- 3. Alien Biomes water-cane autoplace
-- ===========================================================================
-- Fix for: "Error while running setup for space-location prototype "yeters"
--           (planet): water-cane (entity) does not have an autoplace
--           specification."
--
-- Alien Biomes 0.8.x removes the autoplace specification from every "tree"
-- prototype whose name is not in its whitelist (prototypes/entity/trees.lua,
-- the "Disabling tree ..." loop). Its Space Age whitelist covers the Gleba
-- trees cuttlepop, slipstack, funneltrunk, hairyclubnub, teflilly, lickmaw,
-- stingfrond, boompuff and sunnycomb -- but not "water-cane", so this vanilla
-- Space Age tree loses its autoplace and silently stops generating on Gleba.
--
-- 5Dim Yeters builds the map generation settings of planet "yeters" from the
-- Gleba name lists (5dim_yeters/prototypes/yeters-map-gen.lua,
-- glebaCollectableTreeNames), which do include water-cane, and marks that
-- autoplace group with treat_missing_as_default = false. A name listed there
-- without a specification is therefore a hard data-stage error, and the whole
-- mod set fails to load.
--
-- This block runs in data-final-fixes, i.e. after Alien Biomes has done its
-- stripping, and puts the vanilla specification back. The values below are
-- copied verbatim from data/space-age/prototypes/entity/plants.lua, so Gleba
-- generation is restored exactly as Wube shipped it.
--
-- It only acts when the specification is actually missing, so it stays
-- harmless if Alien Biomes fixes the whitelist later, and if either mod is not
-- installed.

do
    local water_cane = data.raw.tree and data.raw.tree["water-cane"]

    if water_cane and not water_cane.autoplace then
        water_cane.autoplace = {
            control = "gleba_plants",
            order = "a[tree]-d[decorative]-a[water-cane]",
            probability_expression = "min(0.8, (min(1, 1.5 * gleba_water_plant_ramp) + 0.5 * gleba_decal_noise - gleba_plants_noise - 0.5 * gleba_select(gleba_aux, 0.45, 0.55, 0.2, 0, 1) - 0.7) * control:gleba_plants:size)",
            richness_expression = 1
        }

        log("5dim-fixes (water-cane): autoplace specification restored")
    end
end

-- ===========================================================================
-- 4. 5Dim roboport recharge threshold
-- ===========================================================================
-- 5dim_core/lib/logistic/generation-roboport.lua clamps recharge_minimum
-- against energy_usage:
--
--     if rechargeMinimum < inputs.energyUsage then
--         rechargeMinimum = inputs.energyUsage
--     end
--
-- but rechargeMinimum is energy (MJ) while inputs.energyUsage is power (MW).
-- From tier 5 upward energy_usage outgrows the work-scaled threshold and is
-- copied into recharge_minimum as if it were MJ. The result can exceed the
-- roboport's whole buffer capacity (tier 10: 7697 MJ threshold vs 4108 MJ
-- buffer), so a roboport that enters "recharging after power outage" can
-- never reach the threshold and stays stuck in that status forever.
--
-- Restore the intended 40% recharge threshold (40 MJ of the vanilla 100 MJ
-- buffer) on every 5Dim roboport whose threshold is at or above its buffer.

do
    local function parse_energy_joules(value)
        if type(value) == "number" then
            return value
        end
        if type(value) ~= "string" then
            return nil
        end

        local amount, unit = value:match("^%s*([%d%.eE%+%-]+)%s*([kKmMgGtTpP]?)")
        local number = tonumber(amount)
        if not number then
            return nil
        end

        local scale = ({ k = 1e3, m = 1e6, g = 1e9, t = 1e12, p = 1e15 })[(unit or ""):lower()] or 1
        return number * scale
    end

    local fixed, names = 0, {}

    for name, roboport in pairs(data.raw.roboport or {}) do
        if name:match("^5d%-roboport%-") then
            local energy_source = roboport.energy_source
            local buffer = parse_energy_joules(energy_source and energy_source.buffer_capacity)
            local threshold = parse_energy_joules(roboport.recharge_minimum)

            if buffer and buffer > 0 and (not threshold or threshold >= buffer) then
                local target = buffer * 0.4
                roboport.recharge_minimum = string.format("%.3fMJ", target / 1e6)
                fixed = fixed + 1
                names[#names + 1] = string.format(
                    "%s=%.0f/%.0fMJ", name, target / 1e6, buffer / 1e6)
            end
        end
    end

    if fixed > 0 then
        log(string.format(
            "5dim-fixes (roboport): restored recharge threshold on %d roboport(s): %s",
            fixed, table.concat(names, ", ")))
    else
        log("5dim-fixes (roboport): no broken recharge thresholds found")
    end
end
