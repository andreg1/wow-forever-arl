-- The addon's own settings, pinned at the top of the list under General.
-- A built-in entry: always on, no checkbox, no addon folder of its own.
local _, ns = ...
local ARLE = ns.ARLE
local Skin = ARLE.Skin

local THEMES = {
  { value = "arl", label = "ARL (default)" },
  { value = "ff7", label = "FF VII" },
  { value = "auto", label = "Automatic (match my UI)" },
  { value = "ellesmere", label = "EllesmereUI" },
  { value = "elvui", label = "ElvUI" },
  { value = "blizzard", label = "Blizzard" },
}

local function Label(value)
  for _, t in ipairs(THEMES) do
    if t.value == value then
      return t.label
    end
  end
  return value
end

local settings = {
  id = "Settings",
  title = "Settings",
  group = "General",
  builtin = true,
  description = "How ARL Extensions looks.",
  defaults = {},
  options = {
    {
      key = "theme",
      type = "select",
      label = "Theme",
      tooltip = "How this window and the module windows look. ARL: flat and dark, in the style of Forever Leveling BiS. "
        .. "FF VII: Final Fantasy VII's blue menus, its font and pointing glove, with your class colour in the materia. Automatic matches ElvUI or EllesmereUI when you run them. Applies after a reload.",
      values = THEMES,
      default = "arl",
      get = function()
        return ARLE.db.theme or "arl"
      end,
      set = function(value)
        ARLE.db.theme = value
      end,
    },
    {
      key = "accent",
      type = "select",
      label = "Accent colour (ARL theme)",
      tooltip = "The colour of selections, switches and headers in the ARL theme (FF VII keeps its cyan). "
        .. "Applies after a reload.",
      values = {
        { value = "gold", label = "Gold" },
        { value = "class", label = "My class colour" },
      },
      default = "gold",
      get = function()
        return ARLE.db.accent or "gold"
      end,
      set = function(value)
        ARLE.db.accent = value
      end,
    },
    {
      key = "ff7Sounds",
      type = "boolean",
      label = "FF VII menu sounds",
      tooltip = "With the FF VII theme: a tick when your mouse moves to another button or row, a chime when you click, "
        .. "a blip when you close a window or switch something off. They follow the game's sound effects volume. "
        .. "The speaker at the top of this window turns them on and off too.",
      default = true,
      get = function()
        return ARLE.db.ff7Sounds ~= false
      end,
      set = function(value)
        ARLE.db.ff7Sounds = value and true or false
        local main = _G.ARLExtensionsFrame
        if main and main.soundToggle then
          main.soundToggle.Paint()
        end
      end,
      hidden = function()
        return not Skin:HasSounds() -- (FF VII only)
      end,
    },
    {
      key = "loginMessage",
      type = "boolean",
      label = "Show a message in chat at login",
      default = true,
      get = function()
        return ARLE.db.loginMessage ~= false
      end,
      set = function(value)
        ARLE.db.loginMessage = value and true or false
      end,
    },
    {
      key = "shareLoot",
      type = "boolean",
      label = "Share my Leveling BiS numbers with ARL partymates",
      tooltip = "With Forever Leveling BiS and DungeonJournal installed, ARL partymates' Dungeon Helper shows which "
        .. "drops are BiS or an upgrade for you, even when your own Dungeon Helper is off. Only your gains for the "
        .. "dungeon's drops and your equipped items are sent, to your group only.",
      default = true,
      get = function()
        return ARLE.db.shareLoot ~= false
      end,
      set = function(value)
        ARLE.db.shareLoot = value and true or false
        ARLE:LoadBackgroundPacks()
        ARLE:QueuePresence()
      end,
    },
    { type = "header", label = "Other characters" },
    {
      type = "info",
      text = function()
        local copy, applied = ARLE:SettingsCopyInfo()
        if not copy then
          return "|cff999999Copies which features are on and all their settings to your other characters. Each "
            .. "one gets them the next time it logs in. Their own data (item locks, gear set links, window "
            .. "positions) stays as it is.|r"
        end
        return ("Last copy: from %s, %s. %s"):format(tostring(copy.from or "?"),
          type(copy.at) == "number" and date("%d %b %Y %H:%M", copy.at) or "?",
          applied and "This character has it." or "This character doesn't have it yet.")
      end,
    },
    {
      type = "button",
      label = "Copy my settings to all characters",
      confirm = "Click again to copy",
      tooltip = "Your other characters (and new ones) take this character's features and settings the next time "
        .. "they log in, once. What they set themselves later stays.",
      run = function()
        local count = ARLE:CopySettingsToAll()
        ARLE:Print(("Copied the settings of %d features. Your other characters get them at their next login."):format(count))
      end,
    },
    { type = "header", label = "About" },
    {
      type = "info",
      text = function()
        return "v" .. tostring(ARLE.version or "?") .. "  ·  by aredpanda and andreg1  ·  MIT License\n"
          .. "|cff999999/arl help lists every command.|r"
      end,
    },
  },
}

function settings:GetStatus()
  local want = ARLE.db.theme or "arl"
  if Skin.requested and want ~= Skin.requested then
    return "|cffffb84dTheme changes to " .. Label(want) .. " after you reload the UI.|r"
  end
  return "Theme: " .. Label(want) .. (want == "auto" and (" (" .. Skin:ThemeLabel() .. ")") or "")
end

ARLE:RegisterModule(settings)
