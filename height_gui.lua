-- height_gui.lua
-- Управление высотой на основе прямых показаний датчика

local monitor = peripheral.find("monitor")
local altSensor = peripheral.wrap("altitude_sensor_0")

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

local targetHeight = 80
local currentHeight = 0
local running = true

-- Регулятор
local Kp = 3.0
local Kd = 1.5
local lastHeight = 0
local v_est = 0

-- Моторы
local hoverSpeed = 60
local maxSpeed = 200
local minSpeed = 20
local domega_max = 10
local lastSpeed = hoverSpeed

local function drawGUI()
    monitor.clear()
    
    monitor.setCursorPos(1, 1)
    monitor.setTextColor(colors.cyan)
    monitor.write("ALTITUDE CONTROL")
    
    monitor.setCursorPos(1, 3)
    monitor.setTextColor(colors.white)
    monitor.write("Current:")
    monitor.setTextColor(colors.lime)
    monitor.setCursorPos(w - #tostring(math.floor(currentHeight)), 3)
    monitor.write(math.floor(currentHeight))
    
    monitor.setCursorPos(1, 4)
    monitor.setTextColor(colors.white)
    monitor.write("Vel:")
    monitor.setTextColor(colors.yellow)
    monitor.setCursorPos(w - 6, 4)
    monitor.write(string.format("%+.1f", v_est))
    
    monitor.setCursorPos(1, 6)
    monitor.setTextColor(colors.white)
    monitor.write("Target:")
    monitor.setTextColor(colors.yellow)
    local targetStr = tostring(targetHeight)
    monitor.setCursorPos(math.floor((w - #targetStr) / 2), 6)
    monitor.write(targetStr)
    
    local diff = targetHeight - currentHeight
    monitor.setCursorPos(1, 7)
    monitor.setTextColor(colors.white)
    monitor.write("Diff:")
    if math.abs(diff) < 1 then
        monitor.setTextColor(colors.lime)
    elseif diff > 0 then
        monitor.setTextColor(colors.red)
    else
        monitor.setTextColor(colors.blue)
    end
    monitor.setCursorPos(w - 6, 7)
    monitor.write(string.format("%+.1f", diff))
    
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
    monitor.write("Spd:" .. math.floor(lastSpeed))
    
    monitor.setTextColor(colors.white)
    monitor.setBackgroundColor(colors.black)
end

local function autoAdjust()
    -- Оценка скорости по разнице измерений
    v_est = currentHeight - lastHeight
    lastHeight = currentHeight
    
    -- PD регулятор
    local error = targetHeight - currentHeight
    local desiredSpeed = hoverSpeed + Kp * error - Kd * v_est
    
    desiredSpeed = math.max(minSpeed, math.min(maxSpeed, desiredSpeed))
    
    -- Rate limiting
    local domega = desiredSpeed - lastSpeed
    if domega > domega_max then
        domega = domega_max
    elseif domega < -domega_max then
        domega = -domega_max
    end
    desiredSpeed = lastSpeed + domega
    
    lastSpeed = desiredSpeed
    
    for i = 1, 4 do
        if controllers[i] then
            controllers[i].setTargetSpeed(math.floor(desiredSpeed))
        end
    end
end

local function handleTouch(x, y)
    if y == 9 then
        if x <= 4 then
            targetHeight = targetHeight + 10
        elseif x >= w - 4 then
            targetHeight = targetHeight - 10
        end
    elseif y == 10 then
        if x <= 3 then
            targetHeight = targetHeight + 1
        elseif x >= w - 3 then
            targetHeight = targetHeight - 1
        end
    end
end

-- Инициализация
if altSensor then
    currentHeight = altSensor.getHeight()
    lastHeight = currentHeight
end

monitor.clear()

while running do
    -- Чтение датчика
    if altSensor then
        currentHeight = altSensor.getHeight()
    end
    
    -- Регулятор
    autoAdjust()
    
    -- GUI
    drawGUI()
    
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

monitor.clear()
print("Shutting down...")
for i = 1, 4 do
    if controllers[i] then
        controllers[i].setTargetSpeed(hoverSpeed)
    end
end
print("Motors kept at hover speed.")
