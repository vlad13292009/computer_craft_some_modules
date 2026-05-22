-- height_control.lua
-- GUI program for altitude control

local altSensor = peripheral.wrap("altitude_sensor_0")
local controllers = {}
for i = 1, 4 do
    controllers[i] = peripheral.wrap("Create_RotationSpeedController_" .. i)
end

local targetHeight = 80
local currentHeight = 0
local running = true
local selectedController = 1

local function drawHeader()
    term.setCursorPos(1, 1)
    term.clearLine()
    term.setTextColor(colors.cyan)
    print("=== Altitude Control System ===")
    term.setTextColor(colors.white)
end

local function drawStatus()
    term.setCursorPos(1, 3)
    term.clearLine()
    term.write("Current Height: ")
    term.setTextColor(colors.lime)
    term.write(string.format("%.1f", currentHeight))
    term.setTextColor(colors.white)
    
    term.setCursorPos(1, 4)
    term.clearLine()
    term.write("Target Height:  ")
    term.setTextColor(colors.yellow)
    term.write(targetHeight)
    term.setTextColor(colors.white)
    
    local diff = targetHeight - currentHeight
    term.setCursorPos(1, 5)
    term.clearLine()
    term.write("Difference:     ")
    if diff > 0 then
        term.setTextColor(colors.red)
        term.write("+" .. string.format("%.1f", diff))
    elseif diff < 0 then
        term.setTextColor(colors.blue)
        term.write(string.format("%.1f", diff))
    else
        term.setTextColor(colors.lime)
        term.write("0")
    end
    term.setTextColor(colors.white)
end

local function drawControllers()
    term.setCursorPos(1, 7)
    term.clearLine()
    term.write("Controllers:")
    
    for i = 1, 4 do
        term.setCursorPos(1, 7 + i)
        term.clearLine()
        if i == selectedController then
            term.setTextColor(colors.yellow)
            term.write("> ")
        else
            term.write("  ")
        end
        term.setTextColor(colors.white)
        term.write("Ctrl " .. i .. ": ")
        if controllers[i] then
            local speed = controllers[i].getTargetSpeed()
            term.write("Speed " .. speed)
        else
            term.write("N/A")
        end
    end
end

local function drawControls()
    term.setCursorPos(1, 13)
    term.clearLine()
    term.setTextColor(colors.gray)
    print("Controls:")
    print("  +/- : Adjust target height")
    print("  </> : Select controller")
    print("  [ ] : Adjust speed (-200 to 200)")
    print("  Q   : Quit")
    term.setTextColor(colors.white)
end

local function updateHeights()
    if altSensor then
        currentHeight = altSensor.getHeight()
    end
end

local function adjustSpeed(controller, delta)
    if not controller then return end
    local current = controller.getTargetSpeed()
    local newSpeed = math.max(-200, math.min(200, current + delta))
    controller.setTargetSpeed(newSpeed)
end

local function autoAdjust()
    local diff = targetHeight - currentHeight
    local baseSpeed = diff * 10
    baseSpeed = math.max(-200, math.min(200, baseSpeed))
    
    for i = 1, 4 do
        if controllers[i] then
            controllers[i].setTargetSpeed(math.floor(baseSpeed))
        end
    end
end

term.clear()
term.setCursorPos(1, 1)

while running do
    updateHeights()
    drawHeader()
    drawStatus()
    drawControllers()
    drawControls()
    
    term.setCursorPos(1, 19)
    term.clearLine()
    term.write("> ")
    
    local event, key = os.pullEvent("key")
    
    if key == keys.q then
        running = false
    elseif key == keys.equals or key == keys.add then
        targetHeight = targetHeight + 1
    elseif key == keys.minus then
        targetHeight = targetHeight - 1
    elseif key == keys.rightBracket then
        if controllers[selectedController] then
            adjustSpeed(controllers[selectedController], 10)
        end
    elseif key == keys.leftBracket then
        if controllers[selectedController] then
            adjustSpeed(controllers[selectedController], -10)
        end
    elseif key == keys.period then
        selectedController = math.min(4, selectedController + 1)
    elseif key == keys.comma then
        selectedController = math.max(1, selectedController - 1)
    elseif key == keys.a then
        autoAdjust()
    end
end

term.clear()
term.setCursorPos(1, 1)
print("Shutting down...")
for i = 1, 4 do
    if controllers[i] then
        controllers[i].setTargetSpeed(0)
    end
end
print("All controllers stopped.")
