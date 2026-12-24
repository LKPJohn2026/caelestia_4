HOME = os.getenv("HOME")

function is_file_exists(name)
   local f = io.open(name, "r")
   if f ~= nil then
      io.close(f)
      return true
   else
      return false
   end
end

-- caelestia4: writes `text` to `path` when there is no file there yet; a file that exists is never touched
function create_if_not_exists(path, text)
   if not is_file_exists(path) then
      os.execute("mkdir -p \"$(dirname \"" .. path .. "\")\"")
      -- "a", not "w": a file made since the check above is never emptied, and only an empty one gets the text
      local f = io.open(path, "a")
      if not f then return false end
      local fresh = f:seek("end") == 0
      if fresh then f:write(text or "") end
      f:close()
      return fresh
   end
   return false
end

-- caelestia4: window titles of ours are translated, and a rule sees only the title. For each English title, a pattern
-- that matches it in every language there is: the values of that key in the shell's translations/*.json, so a new
-- language needs no edit here. A title used this way must be in those files (Translation.tr in QML, tr_ in scripts),
-- not in the plugin's .po files, which aren't installed. No catalogues: the English title alone.
-- grep, because reading and parsing every file here would take longer than the one start of a program
function title_patterns(titles)
    local found = {}
    local args = {}
    for i, title in ipairs(titles) do
        found[title] = { title }
        args[i] = "-e '\"" .. title:gsub("'", [['"'"']]) .. "\":'"
    end
    local dir = (os.getenv("XDG_CONFIG_HOME") or (HOME .. "/.config")) .. "/quickshell/ii/translations"
    local p = io.popen("grep -hF " .. table.concat(args, " ") .. " '" .. dir:gsub("'", [['"'"']]) .. "'/*.json 2>/dev/null")
    if p then
        for line in p:lines() do
            local key, value = line:match('^%s*"(.-)"%s*:%s*"(.*)"%s*,?%s*$')
            value = value and value:gsub("%s*/%*keep%*/$", "")
            -- (An escape other than \" isn't expected in a title: that value is left out rather than matched wrongly)
            value = value and value:gsub('\\"', '"')
            if found[key] and value ~= "" and not value:find("\\", 1, true) then
                table.insert(found[key], value)
            end
        end
        p:close()
    end
    local patterns = {}
    for title, values in pairs(found) do
        local seen, list = {}, {}
        for _, value in ipairs(values) do
            if not seen[value] then
                seen[value] = true
                list[#list + 1] = (value:gsub("[%^%$%(%)%[%]%{%}%.%*%+%?%|%\\]", "\\%0"))
            end
        end
        patterns[title] = "(" .. table.concat(list, "|") .. ")"
    end
    return patterns
end

function workspace_in_group(i)
    local curr = hl.get_active_workspace().id
    local newVal = math.floor((curr - 1) / workspaceGroupSize) * workspaceGroupSize + i
    -- hl.notification.create({ text = "curr " .. curr .. " floor " .. math.floor(curr / 10) .. " new " .. newVal, duration = 5000 })
    return newVal
end

-- caelestia4: this setup runs only as the uwsm-managed session ("Hyprland (uwsm-managed)" at login): env lives in
-- uwsm's env files, long-running things are systemd user units, apps are their own units. UWSM (marker from
-- ~/.config/uwsm/env-hyprland) is only used to warn when Hyprland was started some other way (execs.lua).
UWSM = os.getenv("CAELESTIA4_UWSM") == "1"

-- Command for launching an app: its own systemd scope (app-graphical.slice). uwsm-app is uwsm's fast client.
function app(cmd)
    return "uwsm-app -- " .. cmd
end

-- Same for background helpers (background-graphical.slice: low priority, non-interactive).
function bg(cmd)
    return "uwsm-app -s b -- " .. cmd
end
