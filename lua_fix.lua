-- height_gui.lua
-- Продвинутое удержание высоты с барометрической коррекцией
-- Каскадный PD-PI + барометр + комплементарный фильтр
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
local Kp_h = 6.0
local Kd_h = 0.5
local Kp_v = 5.0
local Ki_v = 0.35
local alpha_v = 0.5
local v_max = 15.0
local minSpeed, maxSpeed = 20, 250
local domega_max = 400.0

-- Барометрические параметры
local P0 = 101325        -- Давление на "уровне моря" (Па) - калибруется при старте
local baro_alpha = 0.98  -- Вес барометра в комплементарном фильтре (0.98=98% барометр, 2% акселерометр)
local baro_enabled = true

-- === СОСТОЯНИЕ ===
local h_est, v_est = 0, 0
local h_baro = 0         -- Высота по барометру
local h_raw = 0          -- Сырая высота от сенсора
local P_last = 0         -- Последнее давление
local h_cmd = 0
local integral_v = 0
local hoverSpeed = 85
local lastSpeed = hoverSpeed
local last_t = os.clock()

-- Преобразование давления в высоту (барометрическая формула)
local function pressureToHeight(P, P_ref)
    -- Упрощенная барометрическая формула для Minecraft
    -- H = 44330 * (1 - (P/P0)^0.1903)
    if P <= 0 then return 0 end
    local ratio = P / P_ref
    if ratio <= 0 then ratio = 0.001 end
    return 44330 * (1 - math.pow(ratio, 0.1903))
end

-- Инициализация барометра
local function initBarometer()
    if altSensor and altSensor.getAirPressure then
        P0 = altSensor.getAirPressure()
        print("Barometer calibrated: P0 = " .. math.floor(P0) .. " Pa")
        h_baro = 0
        P_last = P0
    else
        baro_enabled = false
        print("WARNING: Barometer not available!")
    end
end

local function drawGUI(currentH, vel, spd, tgt, pressure)
    monitor.clear()

    monitor.setCursorPos(1, 1)
    monitor.setTextColor(colors.cyan)
    monitor.write("ALTITUDE CONTROL")

    monitor.setCursorPos(1, 3)
    monitor.setTextColor(colors.white)
    monitor.write("Current: ")
    monitor.setTextColor(colors.lime)
    local curStr = string.format("%.1f", currentH)
    monitor.setCursorPos(w - #curStr, 3)
    monitor.write(curStr)

    monitor.setCursorPos(1, 4)
    monitor.setTextColor(colors.white)
    monitor.write("Vel: ")
    monitor.setTextColor(colors.yellow)
    local velStr = string.format("%+.1f", vel)
    monitor.setCursorPos(w - #velStr, 4)
    monitor.write(velStr)

    -- Давление
    if baro_enabled and pressure then
        monitor.setCursorPos(1, 5)
        monitor.setTextColor(colors.gray)
        monitor.write("Pressure: ")
        monitor.setTextColor(colors.aqua)
        local pressStr = string.format("%.0f Pa", pressure)
        monitor.write(pressStr)
    end

    monitor.setCursorPos(1, 6)
    monitor.setTextColor(colors.white)
    monitor.write("Target: ")
    monitor.setTextColor(colors.yellow)
    local tgtStr = tostring(tgt)
    monitor.write(tgtStr)

    local diff = tgt - currentH
    monitor.setCursorPos(1, 7)
    monitor.setTextColor(colors.white)
    monitor.write("Diff: ")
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
    monitor.write("Motor: ")
    monitor.setCursorPos(1, 13)
    monitor.setTextColor(colors.yellow)
    monitor.write("Spd: " .. math.floor(spd))
    monitor.setTextColor(colors.white)
    monitor.setBackgroundColor(colors.black)
end

local function runController(dt)
    -- Защита от лагов
    if dt < 0.01 then dt = 0.05
    elseif dt > 0.15 then
        dt = 0.15
        integral_v = 0
    end

    -- Чтение сенсоров
    h_raw = altSensor and altSensor.getHeight() or h_est
    local P_current = 0
    
    if baro_enabled and altSensor and altSensor.getAirPressure then
        P_current = altSensor.getAirPressure()
        
        -- Вычисляем высоту по барометру
        local h_baro_new = pressureToHeight(P_current, P0)
        
        -- Комплементарный фильтр: объединяем барометр и прямой сенсор
        -- Барометр хорош для долгосрочной стабильности, прямой сенсор - для краткосрочной точности
        h_baro = baro_alpha * h_baro_new + (1 - baro_alpha) * (h_baro + v_est * dt)
        
        -- Финальная оценка высоты: взвешенное среднее
        h_est = 0.7 * h_baro + 0.3 * h_raw
        
        -- Вертикальная скорость из изменения давления (очень точно!)
        if P_last > 0 then
            local dP = P_current - P_last
            local v_baro = -dP / (dt * 12.0) -- Приблизительный коэффициент для Minecraft
            v_est = 0.6 * v_baro + 0.4 * v_est
        end
        
        P_last = P_current
    else
        -- Резервный режим без барометра
        local v_raw = (h_raw - h_raw) / dt
        v_est = alpha_v * v_raw + (1.0 - alpha_v) * v_est
        h_est = h_raw
    end

    -- Плавное задание высоты
    local h_err_sp = targetHeight - h_cmd
    local cmd_step = math.max(-v_max * dt, math.min(v_max * dt, h_err_sp))
    h_cmd = h_cmd + cmd_step

    -- Внешний контур: Высота → Скорость (PD)
    local e_h = h_cmd - h_est
    local v_cmd = Kp_h * e_h - Kd_h * v_est
    v_cmd = math.max(-v_max, math.min(v_max, v_cmd))

    -- Внутренний контур: Скорость → Тяга (PI)
    local e_v = v_cmd - v_est
    integral_v = integral_v + e_v * dt

    local T_cmd = hoverSpeed + (Kp_v * e_v + Ki_v * integral_v)

    -- Ограничения + Anti-Windup
    T_cmd = math.max(minSpeed, math.min(maxSpeed, T_cmd))
    if T_cmd >= maxSpeed or T_cmd <= minSpeed then
        integral_v = integral_v - Ki_v * e_v * dt
    end

    -- Slew Rate Limiter
    local domega = T_cmd - lastSpeed
    local max_delta = domega_max * dt
    if domega > max_delta then domega = max_delta
    elseif domega < -max_delta then domega = -max_delta end
    lastSpeed = lastSpeed + domega

    -- Вывод на контроллеры
    local outRPM = math.floor(lastSpeed)
    for i = 1, 4 do
        if controllers[i] then controllers[i].setTargetSpeed(outRPM) end
    end

    -- Адаптивная подстройка hoverSpeed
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
initBarometer()

if altSensor then
    h_raw = altSensor.getHeight()
    h_est = h_raw
    h_cmd = h_raw
    targetHeight = math.floor(h_raw + 0.5)
end

last_t = os.clock()
monitor.clear()

while running do
    local now = os.clock()
    local dt = now - last_t
    last_t = now

    runController(dt)
    
    local P_display = 0
    if baro_enabled and altSensor and altSensor.getAirPressure then
        P_display = altSensor.getAirPressure()
    end
    
    drawGUI(h_est, v_est, lastSpeed, targetHeight, P_display)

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