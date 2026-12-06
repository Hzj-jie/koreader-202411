local DataStorage = require("datastorage")
local Language = require("ui/language")
local LuaSettings = require("luasettings")
local T = require("ffi/util").template
local Utf8Proc = require("ffi/utf8proc")
local gettext = require("gettext")
local util = require("util")

local ENDPOINT_SUFFIXES = {
  openai = "/chat/completions$",
  responses = "/responses$",
  anthropic = "/messages$",
  gemini = "/[^/]+:generateContent$",
}

local DEFAULT_SYSTEM_PROMPT =
  "Answer in several concise sentences of plain prose without bullet points, "
  .. "numbered lists, or tables. Reply directly without preamble and respond in "
  .. "the language of the book or passage unless asked otherwise. Use the "
  .. "provided book details and passage along with your own knowledge, and say "
  .. "plainly if you are unsure rather than inventing details."

local DEFAULT_ANNOTATE_PROMPT =
  "Summarize our conversation above about the highlighted passage in five to "
  .. "eight concise plain-text sentences suitable as a book annotation, in the "
  .. "same language as the book or passage. Output plain text only, without "
  .. "markdown, headings, bullet points, or lists."

local function defaultHighlightPrompts()
  return {
    {
      text = gettext("Explain"),
      prompt = "Explain the highlighted passage clearly in the context of the book.",
    },
    {
      text = gettext("Translate"),
      prompt = "Translate the highlighted passage from the book's language into "
        .. Language:getLanguageName()
        .. " naturally and concisely.",
    },
    {
      text = gettext("Summarize"),
      prompt = "Summarize the key meaning of the highlighted passage.",
    },
  }
end

local function defaultBookPrompts()
  return {
    {
      text = gettext("About"),
      prompt = "Give a brief spoiler-free overview of this book and its author.",
    },
    {
      text = gettext("Themes"),
      prompt = "Describe the main themes and style of this book without spoilers.",
    },
  }
end

local PRESETS = {
  {
    name = "OpenAI",
    protocol = "openai",
    base_url = "https://api.openai.com/v1",
    model = "gpt-5-mini",
  },
  {
    name = "OpenAI Responses",
    protocol = "responses",
    base_url = "https://api.openai.com/v1",
    model = "gpt-5-mini",
  },
  {
    name = "Anthropic",
    protocol = "anthropic",
    base_url = "https://api.anthropic.com/v1",
    model = "claude-sonnet-4-5",
  },
  {
    name = "Gemini",
    protocol = "gemini",
    base_url = "https://generativelanguage.googleapis.com/v1beta/models",
    model = "gemini-flash-lite-latest",
  },
  {
    name = "OpenRouter",
    protocol = "openai",
    base_url = "https://openrouter.ai/api/v1",
    models_url = "https://openrouter.ai/api/v1/models/user",
    model = "openai/gpt-5-mini",
  },
  {
    name = "DeepSeek",
    protocol = "openai",
    base_url = "https://api.deepseek.com/v1",
    model = "deepseek-chat",
  },
  {
    name = "Groq",
    protocol = "openai",
    base_url = "https://api.groq.com/openai/v1",
    model = "llama-3.3-70b-versatile",
  },
  {
    name = "Mistral",
    protocol = "openai",
    base_url = "https://api.mistral.ai/v1",
    model = "mistral-small-latest",
  },
  {
    name = "Ollama",
    protocol = "openai",
    base_url = "http://localhost:11434/v1",
    model = "llama3.2",
  },
  {
    name = "Custom (OpenAI)",
    protocol = "openai",
    base_url = "https://",
    model = "",
  },
}

local Settings = {
  DEFAULT_SYSTEM_PROMPT = DEFAULT_SYSTEM_PROMPT,
  DEFAULT_ANNOTATE_PROMPT = DEFAULT_ANNOTATE_PROMPT,
  PRESETS = PRESETS,
}
Settings.__index = Settings

local function sanitizePromptList(list)
  local cleaned = {}
  for _, entry in ipairs(list) do
    if type(entry) == "table" then
      local text = type(entry.text) == "string" and util.trim(entry.text) or ""
      local prompt = type(entry.prompt) == "string" and util.trim(entry.prompt)
        or ""
      if text ~= "" and prompt ~= "" then
        table.insert(cleaned, { text = text, prompt = prompt })
      end
    end
  end
  return cleaned
end

local function normalizeUrl(url)
  return util.trim(url):gsub("/+$", "")
end

local function normalizeBaseUrl(url, protocol)
  return normalizeUrl(url):gsub(ENDPOINT_SUFFIXES[protocol], ""):gsub("/+$", "")
end

function Settings.getKeyFilePath(name)
  local trimmed = type(name) == "string" and util.trim(name) or ""
  if trimmed == "" then
    return nil, gettext("Provider name is required.")
  end
  local sanitized = Utf8Proc.lowercase(util.fixUtf8(trimmed, ""))
    :gsub("[^a-z0-9%-\128-\255]+", "_")
    :gsub("^[_-]+", "")
    :gsub("[_-]+$", "")
  if sanitized == "" then
    return nil, gettext("Provider name must contain letters or digits.")
  end
  if #sanitized > 240 then
    return nil, gettext("Provider name is too long.")
  end
  local rel_path = "assistant_keys/" .. sanitized .. ".txt"
  return DataStorage:getFullDataDir() .. "/" .. rel_path, rel_path
end

function Settings.readKeyFile(key_path)
  assert(type(key_path) == "string", "key_path must be a string")
  local raw = util.readFromFile(key_path, "rb")
  if type(raw) ~= "string" then
    return nil
  end
  local key = util.trim((raw:gsub("^\239\187\191", "")))
  if key == "" then
    return nil
  end
  return key
end

function Settings.writeKeyFile(name, api_key)
  local key_path = assert(Settings.getKeyFilePath(name))
  local trimmed = util.trim(api_key)
  assert(trimmed ~= "" and not trimmed:find("%s"), "invalid API key to write")
  local ok, dir_err =
    util.makePath(DataStorage:getFullDataDir() .. "/assistant_keys")
  if not ok then
    return false, dir_err
  end
  return util.writeToFile(trimmed .. "\n", key_path)
end

function Settings.resolveProvider(provider, override_key)
  assert(type(provider) == "table", "provider must be a table")
  local key
  if override_key ~= nil then
    assert(type(override_key) == "string", "override_key must be a string")
    key = util.trim(override_key)
    assert(key ~= "", "override_key must not be empty")
    if key:find("%s") then
      return nil, gettext("API key must not contain spaces.")
    end
  else
    local key_path, path_err = Settings.getKeyFilePath(provider.name)
    if not key_path then
      return nil, path_err
    end
    key = Settings.readKeyFile(key_path)
    if key and key:find("%s") then
      return nil, T(gettext("API key in %1 must not contain spaces."), key_path)
    end
    if not key then
      if provider.base_url:match("^http://") then
        key = ""
      else
        return nil,
          T(
            gettext(
              "API key file not found or empty: %1\n\nPlease create this file with your API key or enter the key in AI Assistant settings -> Providers, otherwise Ask will not work."
            ),
            key_path
          )
      end
    end
  end
  local copy = util.tableDeepCopy(provider)
  copy.api_key = key
  return copy
end

function Settings.validateProvider(record, opts)
  assert(type(record) == "table", "provider record must be a table")
  local require_model = not opts or opts.require_model ~= false
  local protocol = type(record.protocol) == "string"
      and util.trim(record.protocol)
    or ""
  if not ENDPOINT_SUFFIXES[protocol] then
    return nil, gettext("Unsupported provider protocol.")
  end

  local name = type(record.name) == "string" and util.trim(record.name) or ""
  local key_path, name_err = Settings.getKeyFilePath(name)
  if not key_path then
    return nil, name_err
  end

  local base_url = type(record.base_url) == "string"
      and normalizeBaseUrl(record.base_url, protocol)
    or ""
  if
    base_url == ""
    or base_url:find("%s")
    or not base_url:match("^https?://[^/]+")
  then
    return nil, gettext("Base URL must start with http:// or https://.")
  end

  local model = type(record.model) == "string" and util.trim(record.model) or ""
  if require_model and model == "" then
    return nil, gettext("Model is required.")
  end

  local models_url
  if type(record.models_url) == "string" then
    local trimmed = normalizeUrl(record.models_url)
    if trimmed ~= "" then
      if trimmed:find("%s") or not trimmed:match("^https?://[^/]+") then
        return nil, gettext("Models URL must start with http:// or https://.")
      end
      models_url = trimmed
    end
  end

  return {
    id = record.id,
    name = name,
    protocol = protocol,
    base_url = base_url,
    model = model,
    models_url = models_url,
  }
end

function Settings:new()
  return setmetatable({
    store = LuaSettings:open(
      DataStorage:getSettingsDir() .. "/assistant.lua"
    ),
  }, Settings)
end

function Settings:flush()
  self.store:flush()
end

function Settings:getProviders()
  local raw = self.store:readTable("providers")
  local clean = {}
  if type(raw) ~= "table" then
    return clean
  end
  for id, entry in pairs(raw) do
    if type(id) == "string" and id ~= "" and type(entry) == "table" then
      local normalized = Settings.validateProvider(entry)
      if normalized then
        normalized.id = id
        clean[id] = normalized
      end
    end
  end
  return clean
end

function Settings:getProvider(id)
  if type(id) ~= "string" or id == "" then
    return nil
  end
  return self:getProviders()[id]
end

function Settings:getActiveProviderId()
  local id = self.store:read("active_provider")
  if type(id) == "string" and self:getProvider(id) then
    return id
  end
  return nil
end

function Settings:getActiveProvider()
  return self:getProvider(self:getActiveProviderId())
end

function Settings:setActiveProvider(id)
  assert(self:getProvider(id) ~= nil, "unknown provider id")
  self.store:save("active_provider", id)
end

function Settings:checkNameConflict(normalized)
  local key_path, rel_path = assert(Settings.getKeyFilePath(normalized.name))
  for other_id, other in pairs(self:getProviders()) do
    if
      other_id ~= normalized.id
      and Settings.getKeyFilePath(other.name) == key_path
    then
      if other.name == normalized.name then
        return nil,
          T(
            gettext(
              'A provider named "%1" already exists. Choose a different name.'
            ),
            other.name
          )
      end
      return nil,
        T(
          gettext(
            'Provider name conflicts with "%1" (both use %2). Choose a different name.'
          ),
          other.name,
          rel_path
        )
    end
  end
  return true
end

function Settings:saveProvider(record)
  local normalized, err = Settings.validateProvider(record)
  if not normalized then
    return nil, err
  end
  local ok, conflict_err = self:checkNameConflict(normalized)
  if not ok then
    return nil, conflict_err
  end

  local providers = util.tableDeepCopy(self:getProviders())
  local id = normalized.id
  if type(id) ~= "string" or id == "" then
    local raw_next_id = self.store:read("next_provider_id")
    local next_id = (
      type(raw_next_id) == "number"
      and raw_next_id >= 0
      and raw_next_id < math.huge
      and math.floor(raw_next_id)
      or 0
    ) + 1
    while providers["provider_" .. next_id] do
      next_id = next_id + 1
    end
    id = "provider_" .. next_id
    self.store:save("next_provider_id", next_id)
  end

  normalized.id = id
  providers[id] = normalized
  self.store:save("providers", providers)
  if not self:getActiveProviderId() then
    self.store:save("active_provider", id)
  end
  return util.tableDeepCopy(normalized)
end

function Settings:deleteProvider(id)
  local providers = util.tableDeepCopy(self:getProviders())
  if not providers[id] then
    return false
  end
  providers[id] = nil
  self.store:save("providers", providers)

  if self.store:read("active_provider") == id then
    local keys = {}
    for k in pairs(providers) do
      table.insert(keys, k)
    end
    table.sort(keys)
    if keys[1] then
      self.store:save("active_provider", keys[1])
    else
      self.store:delete("active_provider")
    end
  end
  return true
end

function Settings:getSystemPrompt()
  local saved = self.store:read("system_prompt")
  if type(saved) == "string" and util.trim(saved) ~= "" then
    return saved
  end
  return DEFAULT_SYSTEM_PROMPT
end

function Settings:setSystemPrompt(text)
  if type(text) ~= "string" or util.trim(text) == "" then
    self.store:delete("system_prompt")
  else
    self.store:save("system_prompt", util.trim(text), DEFAULT_SYSTEM_PROMPT)
  end
end

function Settings:getAnnotatePrompt()
  local saved = self.store:read("annotate_prompt")
  if type(saved) == "string" and util.trim(saved) ~= "" then
    return saved
  end
  return DEFAULT_ANNOTATE_PROMPT
end

function Settings:setAnnotatePrompt(text)
  if type(text) ~= "string" or util.trim(text) == "" then
    self.store:delete("annotate_prompt")
  else
    self.store:save("annotate_prompt", util.trim(text), DEFAULT_ANNOTATE_PROMPT)
  end
end

function Settings:_readPrompts(key, defaults_fn)
  local saved = self.store:readTable(key)
  if type(saved) == "table" then
    return sanitizePromptList(saved)
  end
  return defaults_fn()
end

function Settings:_savePrompts(key, list, defaults_fn)
  if list == nil then
    self.store:delete(key)
    return
  end
  assert(type(list) == "table", "prompt list must be a table")
  self.store:save(key, sanitizePromptList(list), defaults_fn())
end

function Settings:getHighlightPrompts()
  return self:_readPrompts("highlight_prompts", defaultHighlightPrompts)
end

function Settings:setHighlightPrompts(list)
  self:_savePrompts("highlight_prompts", list, defaultHighlightPrompts)
end

function Settings:getBookPrompts()
  return self:_readPrompts("book_prompts", defaultBookPrompts)
end

function Settings:setBookPrompts(list)
  self:_savePrompts("book_prompts", list, defaultBookPrompts)
end

return Settings
