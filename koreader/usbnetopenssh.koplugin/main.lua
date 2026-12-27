local Device = require("device")
if not Device:isKindle() then
    return { disabled = true }
end

local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/manager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local BASEDIR = "/mnt/base-us/usbnet"
local SCRIPT = BASEDIR .. "/bin/usbnetwork"
local CONFIG = BASEDIR .. "/etc/config"
local CONFIG_DEFAULT = CONFIG .. ".default"
local PIDFILE = BASEDIR .. "/run/sshd.pid"
local AUTHKEYS = BASEDIR .. "/etc/ssh/authorized_keys"
local VERSION_FILE = BASEDIR .. "/etc/VERSION"

local KOA2_MODELS = {
    ["0LM"] = true, ["0LN"] = true, ["0LP"] = true, ["0LQ"] = true,
    ["0P1"] = true, ["0P2"] = true, ["0P6"] = true, ["0P7"] = true,
    ["0P8"] = true, ["0S1"] = true, ["0S2"] = true, ["0S3"] = true,
    ["0S4"] = true, ["0S7"] = true, ["0SA"] = true,
}

local KOA3_MODELS = {
    ["11L"] = true, ["0WQ"] = true, ["0WP"] = true,
    ["0WN"] = true, ["0WM"] = true, ["0WL"] = true,
}

local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
end

local function isOasis2Or3()
    local usid = readFile("/proc/usid")
    if not usid or #usid < 6 then return false end
    local model = usid:sub(4, 6)
    return KOA2_MODELS[model] or KOA3_MODELS[model] or false
end

local function isPluggedIn()
    local p = io.popen("cat $(kdb get system/driver/usb/SYS_CONNECTED) 2>/dev/null")
    if not p then return false end
    local out = p:read("*a") or ""
    p:close()
    return out:match("^%s*1%s*$") ~= nil
end

local function isSshdRunning()
    local pid = readFile(PIDFILE)
    if not pid then return false end
    pid = pid:match("(%d+)")
    if not pid then return false end
    local comm = readFile("/proc/" .. pid .. "/comm")
    return comm ~= nil and comm:find("sshd", 1, true) ~= nil
end

local function isUsbnetOn()
    local mods = readFile("/proc/modules")
    return mods ~= nil and (mods:match("^g_ether ") ~= nil or mods:find("\ng_ether ", 1, true) ~= nil)
end

local function loadConfig()
    local cfg = {
        KINDLE_IP = "192.168.15.244",
        PORT = "2224",
        USE_WIFI = "true",
    }
    local text = readFile(CONFIG) or readFile(CONFIG_DEFAULT)
    if not text then return cfg end
    for line in text:gmatch("[^\r\n]+") do
        local k, v = line:match("^%s*([A-Z_]+)%s*=%s*[\"']?([^\"'#%s]*)[\"']?")
        if k and v and v ~= "" then
            cfg[k] = v
        end
    end
    return cfg
end

local function hasAuthorizedKey()
    local text = readFile(AUTHKEYS)
    if not text then return false end
    for line in text:gmatch("[^\r\n]+") do
        if line:match("^%s*[^#%s]") then
            return true
        end
    end
    return false
end

local function setWifiConfig(enabled)
    local text = readFile(CONFIG) or readFile(CONFIG_DEFAULT)
    if not text then
        return false, _("Config file not found.")
    end
    local val = enabled and "true" or "false"
    local updated, count = text:gsub("USE_WIFI%s*=%s*[\"'][^\"']*[\"']", 'USE_WIFI="' .. val .. '"', 1)
    if count == 0 then
        updated = text .. (text:sub(-1) == "\n" and "" or "\n") .. 'USE_WIFI="' .. val .. '"\n'
    end
    local f = io.open(CONFIG, "w")
    if not f then
        return false, _("Failed to write config file.")
    end
    f:write(updated)
    f:close()
    return true
end

local function runScript(arg)
    return os.execute("USBNET_QUIET_SCREEN=1 sh " .. SCRIPT .. " " .. arg .. " >/dev/null 2>&1")
end

local function notify(msg, timeout)
    UIManager:show(InfoMessage:new{
        text = msg,
        timeout = timeout or 3,
    })
end

local function statusText()
    local cfg = loadConfig()
    local usb = isUsbnetOn() and _("USBNet ON") or _("USBMS/MTP")
    local sshd = isSshdRunning() and _("UP") or _("DOWN")
    local wifi = cfg.USE_WIFI == "false" and _("OFF") or _("ON")
    return string.format("%s, SSHD %s\nPort: %s | WiFi: %s", usb, sshd, cfg.PORT, wifi)
end

local USBNetOpenSSH = WidgetContainer:extend{
    name = "usbnet_openssh",
    is_doc_only = false,
}

function USBNetOpenSSH:init()
    self.ui.menu:registerToMainMenu(self)
end

function USBNetOpenSSH:addToMainMenu(menu_items)
    menu_items.usbnet_openssh = {
        text = _("USBNet (OpenSSH)"),
        sorting_hint = "tools",
        sub_item_table = {
            {
                text = _("SSHD"),
                checked_func = isSshdRunning,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local was_running = isSshdRunning()
                    if not was_running then
                        local cfg = loadConfig()
                        if cfg.USE_WIFI == "false" and not isUsbnetOn() then
                            notify(_("Turn on USBNetwork or SSH over WiFi first."), 4)
                            return
                        end
                        if not hasAuthorizedKey() then
                            runScript("sshd-start")
                            notify(_("No SSH key in authorized_keys.\nAdd your public key first."), 4)
                            return
                        end
                    end
                    runScript("sshd-toggle")
                    if touchmenu_instance then touchmenu_instance:updateItems() end
                    if isSshdRunning() then
                        local cfg = loadConfig()
                        notify(string.format(_("SSHD ON (port %s)"), cfg.PORT))
                    elseif not was_running then
                        notify(_("Failed to start SSHD."), 4)
                    else
                        notify(_("SSHD OFF"))
                    end
                end,
            },
            {
                text = _("USBNetwork"),
                checked_func = isUsbnetOn,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local was_on = isUsbnetOn()
                    if isOasis2Or3() then
                        if was_on and not isPluggedIn() then
                            notify(_("Plug your Kindle in to safely switch back to USBMS."), 4)
                            return
                        end
                    elseif isPluggedIn() then
                        notify(_("Unplug your Kindle before toggling USBNetwork."), 4)
                        return
                    end
                    runScript("usbnet-toggle")
                    if touchmenu_instance then touchmenu_instance:updateItems() end
                    if isUsbnetOn() then
                        local cfg = loadConfig()
                        local msg = string.format(_("USBNetwork ON (%s)"), cfg.KINDLE_IP)
                        if not isSshdRunning() then
                            msg = msg .. "\n" .. _("Tap SSHD to start the server.")
                        end
                        notify(msg)
                    else
                        notify(_("USBNetwork OFF"))
                    end
                end,
            },
            {
                text = _("SSH over WiFi"),
                checked_func = function()
                    return loadConfig().USE_WIFI ~= "false"
                end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    if isSshdRunning() then
                        notify(_("Stop SSHD before changing SSH over WiFi."), 3)
                        return
                    end
                    local next_val = loadConfig().USE_WIFI == "false"
                    local ok, err = setWifiConfig(next_val)
                    if not ok then
                        notify(err, 4)
                        return
                    end
                    if touchmenu_instance then touchmenu_instance:updateItems() end
                    notify(next_val and _("SSH over WiFi is now ON") or _("SSH over WiFi is now OFF"))
                end,
            },
            {
                text = _("Status"),
                keep_menu_open = true,
                callback = function()
                    notify(statusText(), 4)
                end,
            },
            {
                text = _("Version"),
                keep_menu_open = true,
                callback = function()
                    local v = readFile(VERSION_FILE)
                    notify(v and v:match("^%s*(.-)%s*$") or _("No version file"), 3)
                end,
            },
        },
    }
end

return USBNetOpenSSH
