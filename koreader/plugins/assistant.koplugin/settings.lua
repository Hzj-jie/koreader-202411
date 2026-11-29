local DataStorage = require("datastorage")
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
  .. "numbered lists, or tables. Reply directly without preamble, and rely "
  .. "only on the provided book or passage context for book-specific claims."

local DEFAULT_ANNOTATE_PROMPT =
  "Summarize our conversation above about the highlighted passage in two or "
  .. "three concise plain-text sentences suitable as a book annotation. "
  .. "Output plain text only, without markdown, headings, bullet points, or lists."

local function defaultHighlightPrompts()
  return {
    {
      text = gettext("Explain"),
      prompt = "Explain the highlighted passage clearly in the context of the book.",
    },
    {
      text = gettext("Translate"),
      prompt = "Translate the highlighted passage naturally and concisely.",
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
    model = "gemini-2.5-flash",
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

local function clonePromptList(list)
  local copy = {}
  for i, entry in ipairs(list) do
    copy[i] = { text = entry.text, prompt = entry.prompt }
  end
  return copy
end

local function normalizeUrl(url)
  return util.trim(url):gsub("/+$", "")
end

local function normalizeBaseUrl(url, protocol)
  return normalizeUrl(url):gsub(ENDPOINT_SUFFIXES[protocol], ""):gsub("/+$", "")
end

function Settings.sanitizeKeyFileName(name)
  assert(type(name) == "string", "provider name must be a string")
  local sanitized = Utf8Proc.lowercase(util.fixUtf8(util.trim(name), ""))
    :gsub("[^a-z0-9%-\128-\255]+", "_")
    :gsub("^[_-]+", "")
    :gsub("[_-]+$", "")
  if sanitized == "" then
    return nil
  end
  return sanitized
end

function Settings.getKeyFileRelativePath(name)
  local sanitized = Settings.sanitizeKeyFileName(name)
  assert(
    sanitized and #sanitized <= 240,
    "provider name cannot form a valid key filename"
  )
  return "assistant_keys/" .. sanitized .. ".txt"
end

function Settings.getKeyFilePath(name)
  return DataStorage:getFullDataDir()
    .. "/"
    .. Settings.getKeyFileRelativePath(name)
end

local function readTrimmedKeyFile(name)
  local raw = util.readFromFile(Settings.getKeyFilePath(name), "rb")
  if type(raw) ~= "string" then
    return nil
  end
  return util.trim((raw:gsub("^\239\187\191", "")))
end

function Settings.hasKeyFile(name)
  local key = readTrimmedKeyFile(name)
  return key ~= nil and key ~= ""
end

function Settings.writeKeyFile(name, api_key)
  local trimmed = util.trim(api_key)
  assert(trimmed ~= "" and not trimmed:find("%s"), "invalid API key to write")
  local ok, dir_err =
    util.makePath(DataStorage:getFullDataDir() .. "/assistant_keys")
  if not ok then
    return false, dir_err
  end
  return util.writeToFile(trimmed .. "\n", Settings.getKeyFilePath(name))
end

function Settings.resolveApiKey(provider, override_key)
  assert(type(provider) == "table", "provider must be a table")
  local typed = type(override_key) == "string" and util.trim(override_key) or ""
  if typed ~= "" then
    if typed:find("%s") then
      return nil, gettext("API key must not contain spaces.")
    end
    return typed
  end

  local key_path = Settings.getKeyFilePath(provider.name)
  local key = readTrimmedKeyFile(provider.name) or ""
  if key:find("%s") then
    return nil, T(gettext("API key in %1 must not contain spaces."), key_path)
  end
  if key == "" then
    if provider.base_url:match("^http://") then
      return ""
    end
    return nil,
      T(
        gettext(
          "API key file not found or empty: %1\n\nPlease create this file with your API key or enter the key in AI Assistant -> Providers, otherwise Ask will not work."
        ),
        key_path
      )
  end
  return key
end

function Settings.withResolvedKey(provider, api_key)
  local copy = {}
  for k, v in pairs(provider) do
    copy[k] = v
  end
  copy.api_key = api_key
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
  if name == "" then
    return nil, gettext("Provider name is required.")
  end
  local key_name = Settings.sanitizeKeyFileName(name)
  if not key_name then
    return nil, gettext("Provider name must contain letters or digits.")
  end
  if #key_name > 240 then
    return nil, gettext("Provider name is too long.")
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
  if type(raw) ~= "table" then
    return {}
  end
  local copy = util.tableDeepCopy(raw)
  for _, provider in pairs(copy) do
    provider.api_key = nil
  end
  return copy
end

function Settings:getProvider(id)
  if type(id) ~= "string" or id == "" then
    return nil
  end
  local providers = self.store:readTable("providers")
  if type(providers) ~= "table" or type(providers[id]) ~= "table" then
    return nil
  end
  local copy = util.tableDeepCopy(providers[id])
  copy.api_key = nil
  return copy
end

function Settings:getActiveProviderId()
  local id = self.store:read("active_provider")
  if self:getProvider(id) then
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

function Settings:checkKeyFileConflict(normalized)
  local key_path = Settings.getKeyFilePath(normalized.name)
  for other_id, other in pairs(self:getProviders()) do
    if
      other_id ~= normalized.id
      and Settings.getKeyFilePath(other.name) == key_path
    then
      return nil,
        T(
          gettext(
            "Another provider already uses key file %1. Choose a distinct name."
          ),
          key_path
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
  local ok, conflict_err = self:checkKeyFileConflict(normalized)
  if not ok then
    return nil, conflict_err
  end

  local providers = self:getProviders()
  local id = normalized.id
  if type(id) ~= "string" or id == "" then
    local next_id = (self.store:read("next_provider_id") or 0) + 1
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
  local providers = self:getProviders()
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
    self.store:save("system_prompt", util.trim(text))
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
    self.store:save("annotate_prompt", util.trim(text))
  end
end

local function readPrompts(store, key, defaults_fn)
  local saved = store:readTable(key)
  if type(saved) == "table" then
    return clonePromptList(saved)
  end
  return defaults_fn()
end

local function savePrompts(store, key, list)
  if list == nil then
    store:delete(key)
    return
  end
  assert(type(list) == "table", "prompt list must be a table")
  local cleaned = {}
  for _, entry in ipairs(list) do
    local text = type(entry.text) == "string" and util.trim(entry.text) or ""
    local prompt = type(entry.prompt) == "string" and util.trim(entry.prompt)
      or ""
    if text ~= "" and prompt ~= "" then
      table.insert(cleaned, { text = text, prompt = prompt })
    end
  end
  store:save(key, cleaned)
end

function Settings:getHighlightPrompts()
  return readPrompts(self.store, "highlight_prompts", defaultHighlightPrompts)
end

function Settings:setHighlightPrompts(list)
  savePrompts(self.store, "highlight_prompts", list)
end

function Settings:getBookPrompts()
  return readPrompts(self.store, "book_prompts", defaultBookPrompts)
end

function Settings:setBookPrompts(list)
  savePrompts(self.store, "book_prompts", list)
end

return Settings
