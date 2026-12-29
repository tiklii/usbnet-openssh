local Device = require("device")
if not Device:isKindle() then
    return { disabled = true }
end

local ConfirmBox = require("ui/widget/confirmbox")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffiutil = require("ffi/util")
local _ = require("gettext")
local T = ffiutil.template

local BASEDIR = "/mnt/base-us/usbnet"
local SCRIPT = BASEDIR .. "/bin/usbnetwork"
local CONFIG = BASEDIR .. "/etc/config"
local CONFIG_DEFAULT = CONFIG .. ".default"
local PIDFILE = BASEDIR .. "/run/sshd.pid"
local AUTHKEYS = BASEDIR .. "/etc/ssh/authorized_keys"
local VERSION_FILE = BASEDIR .. "/etc/VERSION"
local BOOT_CONF = "/etc/upstart/usbnet-openssh.conf"
local ENABLE_BOOT_SCRIPT = BASEDIR .. "/boot/enable-boot.sh"
local DISABLE_BOOT_SCRIPT = BASEDIR .. "/boot/disable-boot.sh"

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

local PW6_MODELS = {
    ["33W"] = true, ["33X"] = true, ["346"] = true, ["349"] = true,
    ["3H3"] = true, ["3H5"] = true, ["3H8"] = true, ["3HA"] = true,
    ["3J5"] = true, ["3JS"] = true,
}

local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
end

local function isPW6()
    local usid = readFile("/proc/usid")
    if not usid or #usid < 6 then return false end
    return PW6_MODELS[usid:sub(4, 6)] or false
end

local function needsPluggedForUsbms()
    local usid = readFile("/proc/usid")
    if not usid or #usid < 6 then return false end
    local model = usid:sub(4, 6)
    return KOA2_MODELS[model] or KOA3_MODELS[model] or PW6_MODELS[model] or false
end

local function isPluggedIn()
    local cmd = 'LD_LIBRARY_PATH="" LD_PRELOAD="" sh -c \''
        .. 'p=$(kdb get system/driver/usb/SYS_CONNECTED 2>/dev/null); '
        .. 'if [ -n "$p" ] && [ -f "$p" ]; then [ "$(cat "$p" 2>/dev/null)" = "1" ] && echo 1; exit 0; fi; '
        .. 'for s in /sys/class/udc/*/state; do '
        .. '[ -f "$s" ] && [ "$(cat "$s" 2>/dev/null)" = "configured" ] && echo 1 && exit 0; '
        .. 'done\' 2>/dev/null'
    local p = io.popen(cmd)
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
    return readFile("/sys/class/net/usb0/operstate") ~= nil
end

local function isBootEnabled()
    local f = io.open(BOOT_CONF, "r")
    if not f then return false end
    f:close()
    return true
end

local function getUsb0Ip()
    local p = io.popen("ifconfig usb0 2>/dev/null")
    if not p then return nil end
    local out = p:read("*a") or ""
    p:close()
    return out:match("inet addr:(%d+%.%d+%.%d+%.%d+)")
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

local function isValidPort(port)
    local n = tonumber(port)
    return port:match("^%d+$") ~= nil and n ~= nil and n >= 1 and n <= 65535
end

local function isValidIPv4(ip)
    local a, b, c, d = ip:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return false end
    for _, oct in ipairs({ a, b, c, d }) do
        local n = tonumber(oct)
        if not n or n < 0 or n > 255 then return false end
    end
    return true
end

local function setConfigValue(key, value, quote)
    local text = readFile(CONFIG) or readFile(CONFIG_DEFAULT)
    if not text then
        return false, _("Config file not found.")
    end
    local formatted = quote and (key .. '="' .. value .. '"') or (key .. "=" .. value)
    local updated, count = text:gsub("^" .. key .. "%s*=%s*[\"']?[^\"'\r\n]*[\"']?", formatted, 1)
    if count == 0 then
        updated, count = text:gsub("\n" .. key .. "%s*=%s*[\"']?[^\"'\r\n]*[\"']?", "\n" .. formatted, 1)
    end
    if count == 0 then
        updated = text .. (text:sub(-1) == "\n" and "" or "\n") .. formatted .. "\n"
    end
    local f = io.open(CONFIG, "w")
    if not f then
        return false, _("Failed to write config file.")
    end
    f:write(updated)
    f:close()
    return true
end

local function runCommand(script_path, arg)
    -- Clear KOReader's LD_LIBRARY_PATH/LD_PRELOAD so Kindle system tools (lipc, kdb, ifconfig) run cleanly
    local log = "/tmp/usbnet-openssh.log"
    local suffix = arg and (" " .. arg) or ""
    local label = arg or script_path
    local cmd = 'if [ -f ' .. log .. ' ] && [ "$(wc -c < ' .. log .. ')" -gt 102400 ]; then '
        .. 'tail -c 51200 ' .. log .. ' > ' .. log .. '.tmp && mv ' .. log .. '.tmp ' .. log .. '; fi; '
        .. 'exec >>' .. log .. ' 2>&1; '
        .. 'echo "=== $(date) | arg=' .. label .. ' ==="; '
        .. 'USBNET_QUIET_SCREEN=1 LD_LIBRARY_PATH="" LD_PRELOAD="" '
        .. 'PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" '
        .. 'sh ' .. script_path .. suffix .. '; '
        .. 'rc=$?; echo "=== exit=$rc ==="; exit $rc'
    return os.execute("sh -c '" .. cmd:gsub("'", "'\\''") .. "'")
end

local function runScript(arg)
    return runCommand(SCRIPT, arg)
end

local function notify(msg, timeout, icon)
    UIManager:show(InfoMessage:new{
        text = msg,
        timeout = timeout or 4,
        icon = icon,
    })
end

local function statusText()
    local cfg = loadConfig()
    local live_ip = isUsbnetOn() and getUsb0Ip() or nil
    local usb
    if isUsbnetOn() then
        usb = T(_("USBNetwork: ON (%1)"), live_ip or _("no IP"))
        if live_ip and live_ip ~= cfg.KINDLE_IP then
            usb = usb .. "\n" .. T(_("Config USB IP mismatch: %1"), cfg.KINDLE_IP)
        end
    else
        usb = _("USBNetwork: OFF (USBMS/MTP)")
    end
    local sshd = isSshdRunning() and T(_("SSHD: UP (port %1)"), cfg.PORT) or T(_("SSHD: DOWN (port %1)"), cfg.PORT)
    local wifi = cfg.USE_WIFI == "false" and _("SSH over WiFi: OFF") or _("SSH over WiFi: ON")
    local boot = isBootEnabled() and _("Start on boot: ON") or _("Start on boot: OFF")
    local lines = { sshd, usb, wifi, boot }
    if cfg.USE_WIFI ~= "false" and Device.retrieveNetworkInfo then
        table.insert(lines, "")
        table.insert(lines, Device:retrieveNetworkInfo())
    end
    return table.concat(lines, "\n")
end

local USBNetOpenSSH = WidgetContainer:extend{
    name = "usbnet_openssh",
    is_doc_only = false,
}

function USBNetOpenSSH:init()
    self.ui.menu:registerToMainMenu(self)
    self:onDispatcherRegisterActions()
end

function USBNetOpenSSH:onDispatcherRegisterActions()
    Dispatcher:registerAction("toggle_usbnet_openssh", {
        category = "none",
        event = "ToggleUSBNetOpenSSH",
        title = _("Toggle OpenSSH server"),
        general = true,
    })
    Dispatcher:registerAction("toggle_usbnet_gadget", {
        category = "none",
        event = "ToggleUSBNetGadget",
        title = _("Toggle USBNetwork"),
        general = true,
    })
end

function USBNetOpenSSH:toggleSshd(touchmenu_instance)
    local was_running = isSshdRunning()
    if not was_running then
        local cfg = loadConfig()
        if cfg.USE_WIFI == "false" and not isUsbnetOn() then
            notify(_("Turn on USBNetwork or SSH over WiFi first."), 4, "notice-warning")
            return
        end
        if not hasAuthorizedKey() then
            runScript("sshd-start")
            notify(_("No SSH key in authorized_keys.\nAdd your public key first."), 5, "notice-warning")
            return
        end
    end

    runScript("sshd-toggle")
    if touchmenu_instance then touchmenu_instance:updateItems() end

    if isSshdRunning() then
        local cfg = loadConfig()
        local net_info = ""
        if cfg.USE_WIFI ~= "false" and Device.retrieveNetworkInfo then
            net_info = "\n" .. Device:retrieveNetworkInfo()
        elseif isUsbnetOn() then
            net_info = "\n" .. T(_("USB IP: %1"), getUsb0Ip() or cfg.KINDLE_IP)
        end
        notify(T(_("OpenSSH started.\n\nPort: %1%2"), cfg.PORT, net_info), 8)
    elseif not was_running then
        notify(_("Failed to start OpenSSH."), 4, "notice-warning")
    else
        notify(_("OpenSSH stopped."), 3)
    end
end

function USBNetOpenSSH:toggleUsbnet(touchmenu_instance)
    local was_on = isUsbnetOn()
    if was_on then
        if needsPluggedForUsbms() and not isPluggedIn() then
            notify(_("Plug your Kindle into a PC to safely turn off USBNetwork."), 4, "notice-warning")
            return
        end
    elseif isPW6() and isPluggedIn() then
        notify(_("Unplug your Kindle before turning on USBNetwork."), 4, "notice-warning")
        return
    end

    runScript("usbnet-toggle")
    if touchmenu_instance then touchmenu_instance:updateItems() end

    if isUsbnetOn() then
        if was_on then
            notify(_("Failed to turn off USBNetwork.\nUSB gadget is still active (try plug/unplug or reboot)."), 5, "notice-warning")
            return
        end
        local cfg = loadConfig()
        local live_ip = getUsb0Ip() or cfg.KINDLE_IP
        local msg = T(_("USBNetwork ON (%1)"), live_ip)
        if not isSshdRunning() then
            msg = msg .. "\n" .. _("Tap OpenSSH server to start SSH.")
        end
        notify(msg, 4)
    elseif not was_on then
        notify(_("Failed to turn on USBNetwork.\n(Another USB gadget may be holding UDC; try unplugging first.)"), 5, "notice-warning")
    else
        notify(_("USBNetwork OFF (USBMS/MTP)"), 3)
    end
end

function USBNetOpenSSH:showPortDialog(touchmenu_instance)
    local dialog
    dialog = InputDialog:new{
        title = _("Set SSH port (1-65535)"),
        input = loadConfig().PORT,
        input_type = "number",
        buttons = {
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = _("Save"),
                    is_enter_default = true,
                    callback = function()
                        local val = (dialog:getInputText() or ""):match("^%s*(.-)%s*$")
                        if not isValidPort(val) then
                            notify(_("Invalid port. Enter a number from 1 to 65535."), 4, "notice-warning")
                            return
                        end
                        local ok, err = setConfigValue("PORT", val, true)
                        if not ok then
                            notify(err, 4, "notice-warning")
                            return
                        end
                        UIManager:close(dialog)
                        if touchmenu_instance then touchmenu_instance:updateItems() end
                        notify(T(_("SSH port set to %1"), val), 3)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function USBNetOpenSSH:showIpDialog(touchmenu_instance)
    local dialog
    dialog = InputDialog:new{
        title = _("Set Kindle USB IP (IPv4)"),
        input = loadConfig().KINDLE_IP,
        input_type = "text",
        buttons = {
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                    end,
                },
                {
                    text = _("Save"),
                    is_enter_default = true,
                    callback = function()
                        local val = (dialog:getInputText() or ""):match("^%s*(.-)%s*$")
                        if not isValidIPv4(val) then
                            notify(_("Invalid IPv4 address (e.g. 192.168.15.244)."), 4, "notice-warning")
                            return
                        end
                        local ok, err = setConfigValue("KINDLE_IP", val, false)
                        if not ok then
                            notify(err, 4, "notice-warning")
                            return
                        end
                        UIManager:close(dialog)
                        if touchmenu_instance then touchmenu_instance:updateItems() end
                        notify(T(_("Kindle USB IP set to %1"), val), 3)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function USBNetOpenSSH:onToggleUSBNetOpenSSH()
    self:toggleSshd()
end

function USBNetOpenSSH:onToggleUSBNetGadget()
    self:toggleUsbnet()
end

function USBNetOpenSSH:addToMainMenu(menu_items)
    menu_items.usbnet_openssh = {
        text = _("USBNet (OpenSSH)"),
        sorting_hint = "network",
        sub_item_table = {
            {
                text_func = function()
                    if isSshdRunning() then
                        return T(_("OpenSSH server (port %1)"), loadConfig().PORT)
                    end
                    return _("OpenSSH server")
                end,
                checked_func = isSshdRunning,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    self:toggleSshd(touchmenu_instance)
                end,
            },
            {
                text_func = function()
                    if isUsbnetOn() then
                        local live_ip = getUsb0Ip()
                        return T(_("USBNetwork (%1)"), live_ip or loadConfig().KINDLE_IP)
                    end
                    return _("USBNetwork")
                end,
                checked_func = isUsbnetOn,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    self:toggleUsbnet(touchmenu_instance)
                end,
            },
            {
                text = _("SSH over WiFi"),
                checked_func = function()
                    return loadConfig().USE_WIFI ~= "false"
                end,
                enabled_func = function()
                    return not isSshdRunning()
                end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local next_val = loadConfig().USE_WIFI == "false"
                    local ok, err = setConfigValue("USE_WIFI", next_val and "true" or "false", true)
                    if not ok then
                        notify(err, 4, "notice-warning")
                        return
                    end
                    if touchmenu_instance then touchmenu_instance:updateItems() end
                    notify(next_val and _("SSH over WiFi is now ON") or _("SSH over WiFi is now OFF"), 3)
                end,
            },
            {
                text = _("Start on boot"),
                checked_func = isBootEnabled,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    if isBootEnabled() then
                        UIManager:show(ConfirmBox:new{
                            text = _("Disable start on boot?\n\nUSBNetwork and SSHD will no longer start automatically on reboot (including for boot-loop recovery)."),
                            ok_text = _("Disable"),
                            ok_callback = function()
                                runCommand(DISABLE_BOOT_SCRIPT)
                                if touchmenu_instance then touchmenu_instance:updateItems() end
                                if isBootEnabled() then
                                    notify(_("Failed to disable Start on boot."), 4, "notice-warning")
                                else
                                    notify(_("Start on boot is now OFF"), 3)
                                end
                            end,
                        })
                    else
                        runCommand(ENABLE_BOOT_SCRIPT)
                        if touchmenu_instance then touchmenu_instance:updateItems() end
                        if isBootEnabled() then
                            notify(_("Start on boot is now ON"), 3)
                        else
                            notify(_("Failed to enable Start on boot."), 4, "notice-warning")
                        end
                    end
                end,
            },
            {
                text_func = function()
                    return T(_("SSH port: %1"), loadConfig().PORT)
                end,
                enabled_func = function()
                    return not isSshdRunning()
                end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    self:showPortDialog(touchmenu_instance)
                end,
            },
            {
                text_func = function()
                    return T(_("Kindle USB IP: %1"), loadConfig().KINDLE_IP)
                end,
                enabled_func = function()
                    return not isUsbnetOn() and not isSshdRunning()
                end,
                keep_menu_open = true,
                separator = true,
                callback = function(touchmenu_instance)
                    self:showIpDialog(touchmenu_instance)
                end,
            },
            {
                text = _("Status"),
                keep_menu_open = true,
                callback = function()
                    notify(statusText(), 8)
                end,
            },
            {
                text = _("SSH public key path"),
                keep_menu_open = true,
                callback = function()
                    notify(T(_("Put your public SSH key(s) in:\n%1"), AUTHKEYS), 10)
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
