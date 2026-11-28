-------------------------------------------------------------------------------
--  iZeroth Base.lua - the global table and the small helpers everything uses.
--  iZeroth is a phone: a shell (Phone.lua), a UI kit (Kit.lua) and an app
--  registry. Other addons add apps with iZeroth.RegisterApp (see SDK.md).
-------------------------------------------------------------------------------
iZeroth = iZeroth or {}
iZerothDB = iZerothDB or {}
local Z = iZeroth
Z.SDK = 2                       -- raised when the app interface changes

function Z.IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) and true or false end
-- a plain number, or nil when absent, secret or not a number
function Z.Num(v)
    if Z.IsSecret(v) or type(v) ~= "number" or v ~= v then return nil end
    return v
end
function Z.Print(msg)
    local cf = DEFAULT_CHAT_FRAME
    local line = "|cff9fe8ffiZeroth|r " .. tostring(msg)
    if cf and cf.AddMessage then cf:AddMessage(line) elseif print then print(line) end
end
Z.failures = {}
-- call a game function that may be missing or may throw: ok, results...
function Z.Quiet(label, func, ...)
    if type(func) ~= "function" then Z.failures[label] = Z.failures[label] or "missing"; return false end
    local ok, a, b, c, d, e = pcall(func, ...)
    if not ok then Z.failures[label] = Z.failures[label] or tostring(a); return false end
    return true, a, b, c, d, e
end
function Z.DB()
    if type(iZerothDB) ~= "table" then iZerothDB = {} end
    return iZerothDB
end
