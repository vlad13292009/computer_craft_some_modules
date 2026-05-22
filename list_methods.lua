-- list_methods.lua
local peripherals = peripheral.getNames()
local file = fs.open("methods_list.txt", "w")

file.writeLine("Available methods for connected devices")
file.writeLine("========================================")
file.writeLine()

if #peripherals == 0 then
    file.writeLine("No devices found!")
    file.close()
    return
end

file.writeLine("Found devices: " .. #peripherals)
file.writeLine()

for _, name in ipairs(peripherals) do
    local pType = peripheral.getType(name)
    file.writeLine("=== " .. name .. " (" .. pType .. ") ===")
    
    local methods = peripheral.getMethods(name)
    if methods then
        for _, method in ipairs(methods) do
            file.writeLine("  - " .. method)
        end
    else
        local wrapped = peripheral.wrap(name)
        if wrapped then
            for k, v in pairs(wrapped) do
                if type(v) == "function" then
                    file.writeLine("  - " .. k)
                end
            end
        end
    end
    file.writeLine()
end

file.close()
print("Result saved to methods_list.txt")
