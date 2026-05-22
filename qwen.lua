-- height_gui.lua
-- Продвинутое удержание высоты (Каскадный PD-PI + Компенсаторы)
-- Совместимо с CC:Tweaked + Create Modpack 1.20.1

local monitor = peripheral.find("monitor")
local altSensor = peripheral.wrap("altitude_sensor_1")

local controllers = {}
for i = 1, 4 do
    controllers[i] = peripheral.wrap("Create_RotationSpeedController_" .. i)
    end

    if not monitor then
        print("Monitor not found!")
        return
        end

        monitor.setTextScale(1)
        local w, h = monitor.getSize()

        -- === КОНФИГУРАЦИЯ ===
        local targetHeight = 100
        local running = true

        -- Параметры каскадного регулятора
        local Kp_h = 5.0      -- Позиция P (отклик на ошибку высоты)
        local Kd_h = 0.6      -- Позиция D (гашение колебаний, берётся по измерению)
        local Kp_v = 1.2      -- Скорость P (жесткость по вертикальной скорости)
        local Ki_v = 0.25     -- Скорость I (компенсация дрейфа/сопротивления воздуха)
        local alpha_v = 0.4   -- Вес сырой скорости в фильтре (0.2=плавнее, 0.4=быстрее)
        local v_max = 4.0     -- Макс. командная скорость (блоки/с)
        local minSpeed, maxSpeed = 20, 200
        local domega_max = 80.0 -- Лимит разгона/торможения моторов (RPM/s)

        -- === СОСТОЯНИЕ ===
        local h_est, v_est = 0, 0
        local h_cmd = 0
        local integral_v = 0
        local hoverSpeed = 65
        local lastSpeed = hoverSpeed
        local last_h_meas = 0
        local last_t = os.clock()

        local function drawGUI(currentH, vel, spd, tgt)
        monitor.clear()

        monitor.setCursorPos(1, 1)
        monitor.setTextColor(colors.cyan)
        monitor.write("ALTITUDE CONTROL")

        monitor.setCursorPos(1, 3)
        monitor.setTextColor(colors.white)
        monitor.write("Current:")
        monitor.setTextColor(colors.lime)
        local curStr = string.format("%.1f", currentH)
        monitor.setCursorPos(w - #curStr, 3)
        monitor.write(curStr)

        monitor.setCursorPos(1, 4)
        monitor.setTextColor(colors.white)
        monitor.write("Vel:")
        monitor.setTextColor(colors.yellow)
        local velStr = string.format("%+.1f", vel)
        monitor.setCursorPos(w - #velStr, 4)
        monitor.write(velStr)

        monitor.setCursorPos(1, 6)
        monitor.setTextColor(colors.white)
        monitor.write("Target:")
        monitor.setTextColor(colors.yellow)
        local tgtStr = tostring(tgt)
        monitor.setCursorPos(math.floor((w - #tgtStr) / 2), 6)
        monitor.write(tgtStr)

        local diff = tgt - currentH
        monitor.setCursorPos(1, 7)
        monitor.setTextColor(colors.white)
        monitor.write("Diff:")
        if math.abs(diff) < 0.5 then
            monitor.setTextColor(colors.lime)
            elseif diff > 0 then
                monitor.setTextColor(colors.red)
                else
                    monitor.setTextColor(colors.blue)
                    end
                    local diffStr = string.format("%+.1f", diff)
                    monitor.setCursorPos(w - #diffStr, 7)
                    monitor.write(diffStr)

                    monitor.setTextColor(colors.white)

                    monitor.setCursorPos(1, 9)
                    monitor.setBackgroundColor(colors.green)
                    monitor.write("+10")
                    monitor.setBackgroundColor(colors.black)

                    monitor.setCursorPos(1, 10)
                    monitor.setBackgroundColor(colors.lime)
                    monitor.write("+1 ")
                    monitor.setBackgroundColor(colors.black)

                    monitor.setCursorPos(w - 3, 10)
                    monitor.setBackgroundColor(colors.orange)
                    monitor.write("-1 ")
                    monitor.setBackgroundColor(colors.black)

                    monitor.setCursorPos(w - 4, 9)
                    monitor.setBackgroundColor(colors.red)
                    monitor.write("-10")
                    monitor.setBackgroundColor(colors.black)

                    monitor.setCursorPos(1, 12)
                    monitor.setTextColor(colors.gray)
                    monitor.write("Motor:")
                    monitor.setCursorPos(1, 13)
                    monitor.setTextColor(colors.yellow)
                    monitor.write("Spd: " .. math.floor(spd))
                    monitor.setTextColor(colors.white)
                    monitor.setBackgroundColor(colors.black)
                    end

                    local function runController(dt)
                    -- 1. Защита от лагов сервера / переполнения интегратора
                    if dt < 0.01 then dt = 0.05
                        elseif dt > 0.15 then
                            dt = 0.15
                            integral_v = 0 -- сброс при сильном просадке TPS
                            end

                            local h_meas = altSensor and altSensor.getHeight() or h_est

                            -- 2. Оценка вертикальной скорости (Complementary Filter)
                            -- Заменяет шумное v_est = currentHeight - lastHeight
                            local v_raw = (h_meas - last_h_meas) / dt
                            v_est = alpha_v * v_raw + (1.0 - alpha_v) * v_est
                            h_est = h_meas
                            last_h_meas = h_meas

                            -- 3. Плавное задание высоты (Setpoint Shaping)
                            local h_err_sp = targetHeight - h_cmd
                            local cmd_step = math.max(-v_max * dt, math.min(v_max * dt, h_err_sp))
                            h_cmd = h_cmd + cmd_step

                            -- 4. Внешний контур: Высота → Скорость (PD)
                            local e_h = h_cmd - h_est
                            -- D-член берётся по измерению (-v_est), чтобы не было рывков при смене targetHeight
                            local v_cmd = Kp_h * e_h - Kd_h * v_est
                            v_cmd = math.max(-v_max, math.min(v_max, v_cmd))

                            -- 5. Внутренний контур: Скорость → Тяга (PI)
                            local e_v = v_cmd - v_est
                            integral_v = integral_v + e_v * dt

                            local T_cmd = hoverSpeed + (Kp_v * e_v + Ki_v * integral_v)

                            -- 6. Ограничения + Anti-Windup
                            T_cmd = math.max(minSpeed, math.min(maxSpeed, T_cmd))
                            if T_cmd >= maxSpeed or T_cmd <= minSpeed then
                                -- Back-calculation: интегратор не "надувается" при упоре в лимиты
                                integral_v = integral_v - Ki_v * e_v * dt
                                end

                                -- 7. Slew Rate Limiter (плавный разгон/торможение моторов Create)
                                local domega = T_cmd - lastSpeed
                                local max_delta = domega_max * dt
                                if domega > max_delta then domega = max_delta
                                    elseif domega < -max_delta then domega = -max_delta end
                                        lastSpeed = lastSpeed + domega

                                        -- 8. Вывод на контроллеры
                                        local outRPM = math.floor(lastSpeed)
                                        for i = 1, 4 do
                                            if controllers[i] then controllers[i].setTargetSpeed(outRPM) end
                                                end

                                                -- 9. Адаптивная подстройка hoverSpeed (медленно учится компенсировать drag+gravity)
                                                if math.abs(e_h) < 0.1 and math.abs(v_est) < 0.1 and dt < 0.06 then
                                                    hoverSpeed = hoverSpeed + 0.002 * integral_v
                                                    hoverSpeed = math.max(minSpeed, math.min(maxSpeed, hoverSpeed))
                                                    end
                                                    end

                                                    local function handleTouch(x, y)
                                                    if y == 9 then
                                                        if x <= 4 then targetHeight = targetHeight + 10
                                                            elseif x >= w - 4 then targetHeight = targetHeight - 10 end
                                                                elseif y == 10 then
                                                                    if x <= 3 then targetHeight = targetHeight + 1
                                                                        elseif x >= w - 3 then targetHeight = targetHeight - 1 end
                                                                            end
                                                                            end

                                                                            -- === ИНИЦИАЛИЗАЦИЯ ===
                                                                            if altSensor then
                                                                                h_est = altSensor.getHeight()
                                                                                h_cmd = h_est
                                                                                last_h_meas = h_est
                                                                                targetHeight = math.floor(h_est + 0.5) -- стартуем с текущей высоты
                                                                                end

                                                                                last_t = os.clock()
                                                                                monitor.clear()

                                                                                while running do
                                                                                    -- Динамический dt (устойчив к просадкам TPS)
                                                                                    local now = os.clock()
                                                                                    local dt = now - last_t
                                                                                    last_t = now

                                                                                    -- Запуск контроллера
                                                                                    runController(dt)

                                                                                    -- Отрисовка GUI (используем отфильтрованные значения для стабильной картинки)
                                                                                    drawGUI(h_est, v_est, lastSpeed, targetHeight)

                                                                                    -- Ожидание событий (таймер ~0.05с, тачи, клавиши)
                                                                                    local timer = os.startTimer(0.05)
                                                                                    while true do
                                                                                        local event = {os.pullEvent()}
                                                                                        if event[1] == "monitor_touch" then
                                                                                            handleTouch(event[3], event[4])
                                                                                            elseif event[1] == "key" and event[2] == keys.q then
                                                                                                running = false
                                                                                                break
                                                                                                elseif event[1] == "timer" and event[2] == timer then
                                                                                                    break
                                                                                                    end
                                                                                                    end
                                                                                                    end

                                                                                                    -- === ЗАВЕРШЕНИЕ ===
                                                                                                    monitor.clear()
                                                                                                    print("Shutting down...")
                                                                                                    local finalSpeed = math.floor(hoverSpeed)
                                                                                                    for i = 1, 4 do
                                                                                                        if controllers[i] then controllers[i].setTargetSpeed(finalSpeed) end
                                                                                                            end
                                                                                                            print("Motors set to adapted hover speed: " .. finalSpeed)
