-- height_gui_final_v2.lua
-- ИСПРАВЛЕНИЕ ПЕРЕВОРОТА (Инверсия Roll + Усиленная мощность)
-- CC:Tweaked + Create Modpack

local monitor = peripheral.find("monitor")
local altSensor = peripheral.wrap("altitude_sensor_1")
local gimbal = peripheral.wrap("gimbal_sensor_0")

local controllers = {}
for i = 1, 4 do
    controllers[i] = peripheral.wrap("Create_RotationSpeedController_" .. i)
    end

    if not monitor then print("Monitor not found!"); return end
        if not altSensor then print("Altitude Sensor not found!"); return end

            monitor.setTextScale(1)
            local w, h = monitor.getSize()

            -- === КОНФИГУРАЦИЯ ===
            local targetHeight = 100  -- ЦЕЛЕВАЯ ВЫСОТА
            local running = true

            -- Высота (Z) - более плавная
            local Kp_h = 2.0; local Kd_h = 0.3; local Kp_v = 0.8; local Ki_v = 0.15
            local alpha_v = 0.2; local v_max = 2.0
            local minSpeed, maxSpeed = 30, 180; local domega_max = 40.0; local hoverSpeed = 60

            -- Стабилизация (Pitch/Roll) - ИСПРАВЛЕНО v3
            local Kp_att = 0.8        -- Ещё уменьшено
            local Kd_att = 0.4        -- Ещё уменьшено
            local angle_alpha = 0.15  -- Сильнее сглаживание
            local rate_alpha = 0.1    -- Сильнее сглаживание
            local max_att_corr = 15   -- Ещё уменьшено

            -- Инверсия осей (ИСПРАВЛЕНО)
            local invert_pitch_sign = true   -- Инвертировать Pitch
            local invert_roll_sign = false    -- НЕ инвертировать Roll

            -- Логирование
            local log_file = "hover_fixed_v4.log"
            local log_enabled = true
            local last_log_time = 0

            -- === СОСТОЯНИЕ ===
            local stab_enabled = true
            local start_time = os.clock()
            local stab_ramp_time = 5.0

            local h_est, v_est = 0, 0
            local h_cmd = 0
            local integral_v = 0
            local last_h_meas = 0
            local last_t = os.clock()

            local pitch, roll = 0, 0
            local pitch_rate, roll_rate = 0, 0
            local last_angles = {0, 0}
            local lastSpeeds = {hoverSpeed, hoverSpeed, hoverSpeed, hoverSpeed}
            local integral_p, integral_r = 0, 0  -- Интеграл для attitude

            local function log(msg)
            if not log_enabled then return end
                local file = fs.open(log_file, "a")
                if file then file.write(msg .. "\n"); file.close() end
                    end

local function initLog()
                    local file = fs.open(log_file, "w")
                    if file then
                        file.write("=== FINAL Log V4 ===\n")
                        file.write("TargetHeight: " .. targetHeight .. "\n")
                        file.write("Config: Kp_att="..Kp_att.." Kd_att="..Kd_att.." MaxCorr="..max_att_corr.." Ramp="..stab_ramp_time.."\n")
                        file.write("Invert: pitch=" .. tostring(invert_pitch_sign) .. " roll=" .. tostring(invert_roll_sign) .. "\n")
                        file.close()
                        end
                        log("[INIT] System started")
                        end

                        local function drawGUI(currentH, vel, spd, tgt, stab_on, ramp_pct, inv_p, inv_r)
                        monitor.clear()
                        monitor.setCursorPos(1,1); monitor.setTextColor(colors.cyan); monitor.write("AUTO-LIFT & HOLD")

                        monitor.setCursorPos(1,3); monitor.setTextColor(colors.white); monitor.write("Alt:")
                        monitor.setTextColor(colors.lime); monitor.setCursorPos(w-6,3); monitor.write(string.format("%.1f", currentH))

                        monitor.setCursorPos(1,4); monitor.setTextColor(colors.white); monitor.write("Vel:")
                        monitor.setTextColor(colors.yellow); monitor.setCursorPos(w-6,4); monitor.write(string.format("%.1f", vel))

                        monitor.setCursorPos(1,6); monitor.setTextColor(colors.white); monitor.write("Target:")
                        monitor.setTextColor(colors.yellow); local tgtStr=tostring(tgt); monitor.setCursorPos(math.floor((w-#tgtStr)/2),6); monitor.write(tgtStr)

                        local diff = tgt - currentH
                        monitor.setCursorPos(1,7); monitor.setTextColor(colors.white); monitor.write("Diff:")
                        monitor.setTextColor(math.abs(diff)<0.5 and colors.lime or (diff>0 and colors.red or colors.blue))
                        monitor.setCursorPos(w-6,7); monitor.write(string.format("%.1f", diff))

                        -- Кнопка стабилизации
                        monitor.setCursorPos(1,9)
                        if stab_on then
                            monitor.setBackgroundColor(ramp_pct<1 and colors.yellow or colors.green)
                            monitor.setTextColor(colors.black); monitor.write(" STAB: ON ")
                            else
                                monitor.setBackgroundColor(colors.red); monitor.setTextColor(colors.white); monitor.write(" STAB: OFF")
                                end
                                monitor.setBackgroundColor(colors.black); monitor.setTextColor(colors.white)

                                -- Индикаторы инверсии
                                monitor.setCursorPos(1,10)
                                monitor.setTextColor(inv_p and colors.red or colors.lime)
                                monitor.write("P-inv:" .. (inv_p and "X" or "O"))
                                monitor.setCursorPos(7,10)
                                monitor.setTextColor(inv_r and colors.red or colors.lime)
                                monitor.write("R-inv:" .. (inv_r and "X" or "O"))
                                monitor.setTextColor(colors.white)

                                -- Кнопки высоты
                                monitor.setCursorPos(1,12); monitor.setBackgroundColor(colors.green); monitor.write("+10"); monitor.setBackgroundColor(colors.black)
                                monitor.setCursorPos(w-4,12); monitor.setBackgroundColor(colors.red); monitor.write("-10"); monitor.setBackgroundColor(colors.black)
                                monitor.setCursorPos(1,13); monitor.setBackgroundColor(colors.lime); monitor.write("+1 "); monitor.setBackgroundColor(colors.black)
                                monitor.setCursorPos(w-3,13); monitor.setBackgroundColor(colors.orange); monitor.write("-1 "); monitor.setBackgroundColor(colors.black)

                                -- Моторы
                                monitor.setCursorPos(1,15); monitor.setTextColor(colors.gray); monitor.write("Motors: L")
                                monitor.setTextColor(colors.yellow); monitor.write(string.format("%d %d", math.floor(spd[2]), math.floor(spd[3])))
                                monitor.setTextColor(colors.white); monitor.write(" R")
                                monitor.setTextColor(colors.yellow); monitor.write(string.format("%d %d", math.floor(spd[1]), math.floor(spd[4])))
                                monitor.setTextColor(colors.white); monitor.setBackgroundColor(colors.black)

                                monitor.setCursorPos(1,17); monitor.setTextColor(colors.gray)
                                monitor.write("Keys: Q=Exit P/R=Invert")
                                end

                                local function runController(dt)
                                if dt < 0.01 then dt = 0.05 elseif dt > 0.15 then dt = 0.15; integral_v = 0; integral_p = 0; integral_r = 0 end

                                    local uptime = os.clock() - start_time

                                    -- 1. Высота
                                    local h_meas = altSensor.getHeight()
                                    local v_raw = (h_meas - last_h_meas) / dt
                                    v_est = alpha_v * v_raw + (1.0 - alpha_v) * v_est
                                    h_est = h_meas; last_h_meas = h_meas

                                    -- Автовзлёт
                                    local h_err_sp = targetHeight - h_cmd
                                    local cmd_step = math.max(-v_max*dt, math.min(v_max*dt, h_err_sp))
                                    h_cmd = h_cmd + cmd_step

                                    local e_h = h_cmd - h_est
                                    local v_cmd = Kp_h * e_h - Kd_h * v_est
                                    v_cmd = math.max(-v_max, math.min(v_max, v_cmd))

                                    local e_v = v_cmd - v_est
                                    integral_v = integral_v + e_v * dt
                                    local T_cmd = hoverSpeed + (Kp_v * e_v + Ki_v * integral_v)
                                    T_cmd = math.max(minSpeed, math.min(maxSpeed, T_cmd))
                                    if T_cmd >= maxSpeed or T_cmd <= minSpeed then integral_v = integral_v - Ki_v * e_v * dt end

                                        -- 2. Стабилизация
                                        local p_corr, r_corr = 0, 0
                                        local stab_active = stab_enabled and uptime > 1.0

                                        if stab_active then
                                            local ang = gimbal.getAngles() or {0,0,0}
                                            local raw_p = ang.pitch or ang[2] or ang.y or 0
                                            local raw_r = ang.roll or ang[1] or ang.x or 0

                                            -- Применяем инверсию
                                            if invert_pitch_sign then raw_p = -raw_p end
                                                if invert_roll_sign then raw_r = -raw_r end

                                                    --unwrap угла - избежать скачков при переходе через 180
                                                    local function unwrap(new_val, old_val)
                                                        local diff = new_val - old_val
                                                        if diff > 180 then diff = diff - 360
                                                        elseif diff < -180 then diff = diff + 360 end
                                                        return old_val + diff
                                                    end
                                                    raw_p = unwrap(raw_p, pitch)
                                                    raw_r = unwrap(raw_r, roll)

                                                    pitch = angle_alpha * raw_p + (1 - angle_alpha) * pitch
                                                    roll = angle_alpha * raw_r + (1 - angle_alpha) * roll

                                                    local raw_p_rate = (pitch - last_angles[1]) / dt
                                                    local raw_r_rate = (roll - last_angles[2]) / dt

                                                    pitch_rate = rate_alpha * raw_p_rate + (1 - rate_alpha) * pitch_rate
                                                    roll_rate = rate_alpha * raw_r_rate + (1 - rate_alpha) * roll_rate

                                                    last_angles = {pitch, roll}

                                                    local ramp = math.min(1.0, (uptime - 1.0) / stab_ramp_time)

                                                    -- PID с ограничением интеграла (anti-windup)
                                                    local max_i = 15
                                                    integral_p = integral_p + pitch * dt
                                                    integral_r = integral_r + roll * dt
                                                    integral_p = math.max(-max_i, math.min(max_i, integral_p))
                                                    integral_r = math.max(-max_i, math.min(max_i, integral_r))

                                                    local p_target = Kp_att * pitch + Kd_att * pitch_rate + 0.1 * integral_p
                                                    local r_target = Kp_att * roll + Kd_att * roll_rate + 0.1 * integral_r

                                                    p_corr = ramp * math.max(-max_att_corr, math.min(max_att_corr, p_target))
                                                    r_corr = ramp * math.max(-max_att_corr, math.min(max_att_corr, r_target))

                                                    -- Сброс интеграла при большом перерегулировании
                                                    if math.abs(p_corr) >= max_att_corr * 0.9 then integral_p = integral_p * 0.5 end
                                                    if math.abs(r_corr) >= max_att_corr * 0.9 then integral_r = integral_r * 0.5 end

                                                    -- Аварийный сброс при перевороте (>90 градусов)
                                                    if math.abs(pitch) > 90 or math.abs(roll) > 90 then
                                                        log("[CRITICAL] Flip detected! P:" .. math.floor(pitch) .. " R:" .. math.floor(roll))
                                                        integral_p, integral_r = 0, 0
                                                        pitch_rate, roll_rate = 0, 0
                                                        end
                                                                else
                                                                    last_angles = {pitch, roll}
                                                                    end

                                                                    -- 3. Микширование моторов
                                                                    local base = T_cmd
                                                                    local targets = {
                                                                        base - p_corr - r_corr, -- 1 RF
                                                                        base - p_corr + r_corr, -- 2 LF
                                                                        base + p_corr + r_corr, -- 3 LR
                                                                        base + p_corr - r_corr  -- 4 RR
                                                                    }

                                                                    -- 4. Slew Rate + Limits
                                                                    for i = 1, 4 do
                                                                        local diff = targets[i] - lastSpeeds[i]
                                                                        local max_d = domega_max * dt
                                                                        diff = math.max(-max_d, math.min(max_d, diff))
                                                                        lastSpeeds[i] = lastSpeeds[i] + diff
                                                                        lastSpeeds[i] = math.max(minSpeed, math.min(maxSpeed, lastSpeeds[i]))
                                                                        if controllers[i] then controllers[i].setTargetSpeed(math.floor(lastSpeeds[i])) end
                                                                            end

                                                                            -- 5. Адаптация hoverSpeed
                                                                            if math.abs(e_h) < 0.1 and math.abs(v_est) < 0.1 and dt < 0.06 then
                                                                                hoverSpeed = hoverSpeed + 0.008 * integral_v
                                                                                hoverSpeed = math.max(minSpeed, math.min(maxSpeed, hoverSpeed))
                                                                                end

                                                                                -- 6. Логирование
                                                                                if log_enabled and uptime - last_log_time >= 0.5 then
                                                                                    last_log_time = uptime
                                                                                    if math.abs(pitch) > 1 or math.abs(roll) > 1 or math.abs(p_corr) > 5 then
                                                                                        log(string.format("[%.2f] P:%.1f R:%.1f | Rates: %.1f %.1f | Corr: %.1f %.1f | M: %d %d %d %d",
                                                                                                          uptime, pitch, roll, pitch_rate, roll_rate, p_corr, r_corr,
                                                                                                          lastSpeeds[1], lastSpeeds[2], lastSpeeds[3], lastSpeeds[4]))
                                                                                        end
                                                                                        end
                                                                                        end

                                                                                        local function handleTouch(x, y)
                                                                                        if y == 9 and x >= 1 and x <= 11 then
                                                                                            stab_enabled = not stab_enabled
                                                                                            pitch_rate, roll_rate = 0, 0
                                                                                            start_time = os.clock()
                                                                                            return true
                                                                                            end
                                                                                            if y == 12 then
                                                                                                if x <= 4 then targetHeight = targetHeight + 10
                                                                                                    elseif x >= w-4 then targetHeight = targetHeight - 10 end; return true
                                                                                                        end
                                                                                                        if y == 13 then
                                                                                                            if x <= 3 then targetHeight = targetHeight + 1
                                                                                                                elseif x >= w-3 then targetHeight = targetHeight - 1 end; return true
                                                                                                                    end
                                                                                                                    return false
                                                                                                                    end

                                                                                                                    -- === ИНИЦИАЛИЗАЦИЯ ===
                                                                                                                    initLog()

                                                                                                                    if altSensor then
                                                                                                                        h_est = altSensor.getHeight()
                                                                                                                        last_h_meas = h_est
                                                                                                                        h_cmd = h_est
                                                                                                                        print("Auto-lift enabled. Target: " .. targetHeight)
                                                                                                                        end

                                                                                                                        if gimbal then
                                                                                                                            local init_ang = gimbal.getAngles() or {0,0,0}
                                                                                                                            pitch = init_ang.pitch or init_ang[2] or init_ang.y or 0
                                                                                                                            roll = init_ang.roll or init_ang[1] or init_ang.x or 0

                                                                                                                            -- Применяем инверсию к начальным углам
                                                                                                                            if invert_pitch_sign then pitch = -pitch end
                                                                                                                                if invert_roll_sign then roll = -roll end

                                                                                                                                    last_angles = {pitch, roll}
                                                                                                                                    end

                                                                                                                                    last_t = os.clock(); start_time = os.clock()
                                                                                                                                    monitor.clear()

while running do
                                                                        local now = os.clock(); local dt = now - last_t; last_t = now

                                                                        runController(dt)

                                                                        local uptime = now - start_time
                                                                        local ramp_pct = stab_enabled and math.min(1.0, math.max(0, (uptime-1.0)/stab_ramp_time)) or 0
                                                                        drawGUI(h_est, v_est, lastSpeeds, targetHeight, stab_enabled, ramp_pct, invert_pitch_sign, invert_roll_sign)

                                                                        -- Аварийная остановка при перевороте
                                                                        if math.abs(pitch) > 80 or math.abs(roll) > 80 then
                                                                            log("[EMERGENCY] Drone flipped! Disabling stab.")
                                                                            stab_enabled = false
                                                                            for i = 1, 4 do if controllers[i] then controllers[i].setTargetSpeed(0) end end
                                                                            sleep(2)
                                                                            break
                                                                            end

                                                                                                                                        local timer = os.startTimer(0.05)
                                                                                                                                        while true do
                                                                                                                                            local event = {os.pullEvent()}
                                                                                                                                            if event[1] == "monitor_touch" then handleTouch(event[3], event[4])
                                                                                                                                                elseif event[1] == "key" then
                                                                                                                                                    local key = event[2]
                                                                                                                                                    if key == keys.q then running = false; break
                                                                                                                                                        elseif key == keys.p then
                                                                                                                                                            invert_pitch_sign = not invert_pitch_sign; start_time = os.clock()
                                                                                                                                                            log("[KEY] Pitch inversion toggled: " .. tostring(invert_pitch_sign))
                                                                                                                                                            elseif key == keys.r then
                                                                                                                                                                invert_roll_sign = not invert_roll_sign; start_time = os.clock()
                                                                                                                                                                log("[KEY] Roll inversion toggled: " .. tostring(invert_roll_sign))
                                                                                                                                                                end
                                                                                                                                                                elseif event[1] == "timer" and event[2] == timer then break end
                                                                                                                                                                    end
                                                                                                                                                                    end

                                                                                                                                                                    monitor.clear()
                                                                                                                                                                    print("Shutting down...")
                                                                                                                                                                    for i = 1, 4 do if controllers[i] then controllers[i].setTargetSpeed(math.floor(hoverSpeed)) end end
                                                                                                                                                                        print("Motors set to adapted hover speed: " .. math.floor(hoverSpeed))
