describe("assistant.koplugin settings", function()
  local DataStorage, LuaSettings, Settings, T, gettext, lfs, logger, util
  local keys_dir, settings_file

  local function clean_keys_dir()
    if lfs.attributes(keys_dir, "mode") == "directory" then
      for entry in lfs.dir(keys_dir) do
        if entry ~= "." and entry ~= ".." then
          os.remove(keys_dir .. "/" .. entry)
        end
      end
      lfs.rmdir(keys_dir)
    end
  end

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    DataStorage = require("datastorage")
    LuaSettings = require("luasettings")
    Settings = require("plugins/assistant.koplugin/settings")
    T = require("ffi/util").template
    gettext = require("gettext")
    lfs = require("libs/libkoreader-lfs")
    logger = require("logger")
    util = require("util")
    settings_file = DataStorage:getSettingsDir() .. "/assistant.lua"
    keys_dir = DataStorage:getFullDataDir() .. "/assistant_keys"
  end)

  teardown(function()
    os.remove(settings_file)
    clean_keys_dir()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    os.remove(settings_file)
    clean_keys_dir()
  end)

  after_each(function()
    os.remove(settings_file)
    clean_keys_dir()
  end)

  describe("validateProvider", function()
    it("normalizes HTTPS, local HTTP, and full endpoint URLs and omits api_key", function()
      local rec, err = Settings.validateProvider({
        name = "  My OpenAI  ",
        protocol = "openai",
        base_url = " https://api.openai.com/v1/chat/completions/// ",
        api_key = "  sk-should-not-persist  ",
        model = " gpt-5-mini ",
        models_url = " https://api.openai.com/v1/models/ ",
      })
      assert.is_nil(err)
      assert.are.equal("My OpenAI", rec.name)
      assert.are.equal("openai", rec.protocol)
      assert.are.equal("https://api.openai.com/v1", rec.base_url)
      assert.is_nil(rec.api_key)
      assert.are.equal("gpt-5-mini", rec.model)
      assert.are.equal("https://api.openai.com/v1/models", rec.models_url)

      local resp_rec, resp_err = Settings.validateProvider({
        name = "Responses",
        protocol = "responses",
        base_url = "https://api.openai.com/v1/responses/",
        model = "gpt-5-mini",
      })
      assert.is_nil(resp_err)
      assert.are.equal("https://api.openai.com/v1", resp_rec.base_url)

      local ant_rec, ant_err = Settings.validateProvider({
        name = "Anthropic",
        protocol = "anthropic",
        base_url = "https://api.anthropic.com/v1/messages",
        model = "claude-sonnet-4-5",
      })
      assert.is_nil(ant_err)
      assert.are.equal("https://api.anthropic.com/v1", ant_rec.base_url)

      local gem_rec, gem_err = Settings.validateProvider({
        name = "Gemini",
        protocol = "gemini",
        base_url = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent",
        model = "gemini-2.5-flash",
      })
      assert.is_nil(gem_err)
      assert.are.equal(
        "https://generativelanguage.googleapis.com/v1beta/models",
        gem_rec.base_url
      )

      local local_rec, local_err = Settings.validateProvider({
        name = "Ollama",
        protocol = "openai",
        base_url = "http://localhost:11434/v1/",
        model = "llama3.2",
      })
      assert.is_nil(local_err)
      assert.is_nil(local_rec.api_key)
      assert.are.equal("http://localhost:11434/v1", local_rec.base_url)

      local fetch_rec, fetch_err = Settings.validateProvider({
        name = "Custom",
        protocol = "openai",
        base_url = "https://example.com/v1",
        model = "",
      }, { require_model = false })
      assert.is_nil(fetch_err)
      assert.are.equal("", fetch_rec.model)
    end)

    it("rejects invalid protocols, URLs, unsanitizable names, and missing fields", function()
      local ok, err = Settings.validateProvider({
        name = "Bad",
        protocol = "gigachat",
        base_url = "https://example.com",
        model = "m",
      })
      assert.is_nil(ok)
      assert.are.equal(gettext("Unsupported provider protocol."), err)

      ok, err = Settings.validateProvider({
        name = "",
        protocol = "openai",
        base_url = "https://example.com",
        model = "m",
      })
      assert.is_nil(ok)
      assert.are.equal(gettext("Provider name is required."), err)

      for _, bad_name in ipairs({ "...", "///", "---", " _ - _ " }) do
        ok, err = Settings.validateProvider({
          name = bad_name,
          protocol = "openai",
          base_url = "https://example.com",
          model = "m",
        })
        assert.is_nil(ok)
        assert.are.equal(
          gettext("Provider name must contain letters or digits."),
          err
        )
      end

      ok, err = Settings.validateProvider({
        name = string.rep("a", 240),
        protocol = "openai",
        base_url = "https://example.com",
        model = "m",
      })
      assert.is_nil(err)
      assert.are.equal(240, #ok.name)

      ok, err = Settings.validateProvider({
        name = string.rep("a", 241),
        protocol = "openai",
        base_url = "https://example.com",
        model = "m",
      })
      assert.is_nil(ok)
      assert.are.equal(gettext("Provider name is too long."), err)

      ok, err = Settings.validateProvider({
        name = "BadURL",
        protocol = "openai",
        base_url = "ftp://example.com",
        model = "m",
      })
      assert.is_nil(ok)
      assert.are.equal(
        gettext("Base URL must start with http:// or https://."),
        err
      )

      ok, err = Settings.validateProvider({
        name = "BadModelsURL",
        protocol = "openai",
        base_url = "https://example.com/v1",
        models_url = "ftp://example.com/models",
        model = "m",
      })
      assert.is_nil(ok)
      assert.are.equal(
        gettext("Models URL must start with http:// or https://."),
        err
      )

      ok, err = Settings.validateProvider({
        name = "NoModel",
        protocol = "responses",
        base_url = "https://api.openai.com/v1",
        model = "   ",
      })
      assert.is_nil(ok)
      assert.are.equal(gettext("Model is required."), err)
    end)
  end)

  describe("key files and resolution", function()
    it("sanitizes provider names deterministically including UTF-8 and rejects empty results", function()
      assert.are.equal("openai", Settings.sanitizeKeyFileName("OpenAI"))
      assert.are.equal(
        "assistant_keys/openai_responses.txt",
        Settings.getKeyFileRelativePath("OpenAI Responses")
      )
      assert.are.equal(
        "assistant_keys/custom_openai.txt",
        Settings.getKeyFileRelativePath("Custom (OpenAI)")
      )
      assert.are.equal(
        "my_provider_v2",
        Settings.sanitizeKeyFileName("  My / Provider: v2?  ")
      )
      assert.are.equal(
        "我的_openai",
        Settings.sanitizeKeyFileName("我的 OpenAI")
      )
      assert.are.equal("café-ai", Settings.sanitizeKeyFileName("Café-AI"))
      assert.has_error(function()
        Settings.sanitizeKeyFileName(nil)
      end)
      assert.is_nil(Settings.sanitizeKeyFileName(""))
      assert.is_nil(Settings.sanitizeKeyFileName("..."))
      assert.is_nil(Settings.sanitizeKeyFileName("---"))
      assert.is_nil(Settings.sanitizeKeyFileName("///"))
      assert.has_error(function()
        Settings.getKeyFileRelativePath(string.rep("a", 241))
      end)
      assert.are.equal(
        DataStorage:getFullDataDir() .. "/assistant_keys/openai.txt",
        Settings.getKeyFilePath("OpenAI")
      )
      assert.are.equal("/", Settings.getKeyFilePath("OpenAI"):sub(1, 1))
      for _, preset in ipairs(Settings.PRESETS) do
        assert.is_string(Settings.sanitizeKeyFileName(preset.name))
      end
    end)

    it("writes, reads with BOM stripping, validates spaces, and handles HTTPS vs HTTP providers", function()
      local https_provider = {
        name = "OpenAI",
        protocol = "openai",
        base_url = "https://api.openai.com/v1",
        model = "gpt-5-mini",
        custom_field = "keep-me",
      }
      local http_provider = {
        name = "Ollama",
        protocol = "openai",
        base_url = "http://localhost:11434/v1",
        model = "llama3.2",
      }

      -- Missing key file: HTTPS rejects with instructions naming full path; HTTP succeeds with "".
      assert.is_false(Settings.hasKeyFile("OpenAI"))
      local key, err = Settings.resolveApiKey(https_provider)
      assert.is_nil(key)
      assert.are.equal(
        T(
          gettext(
            "API key file not found or empty: %1\n\nPlease create this file with your API key or enter the key in AI Assistant -> Providers, otherwise Ask will not work."
          ),
          Settings.getKeyFilePath("OpenAI")
        ),
        err
      )

      local http_key, http_err = Settings.resolveApiKey(http_provider)
      assert.is_nil(http_err)
      assert.are.equal("", http_key)

      -- Typed override takes precedence and rejects internal spaces without touching disk.
      local typed_key, typed_err =
        Settings.resolveApiKey(https_provider, "  sk-typed-1  ")
      assert.is_nil(typed_err)
      assert.are.equal("sk-typed-1", typed_key)
      assert.is_false(Settings.hasKeyFile("OpenAI"))

      local bad_typed, bad_typed_err =
        Settings.resolveApiKey(https_provider, "sk with space")
      assert.is_nil(bad_typed)
      assert.are.equal(gettext("API key must not contain spaces."), bad_typed_err)

      -- writeKeyFile persists trimmed key atomically and resolveApiKey reads it.
      assert.is_true(Settings.writeKeyFile("OpenAI", "  sk-file-123  "))
      assert.is_true(Settings.hasKeyFile("OpenAI"))
      assert.are.equal(
        "sk-file-123\n",
        util.readFromFile(Settings.getKeyFilePath("OpenAI"), "rb")
      )
      local resolved, res_err = Settings.resolveApiKey(https_provider)
      assert.is_nil(res_err)
      assert.are.equal("sk-file-123", resolved)

      -- withResolvedKey shallow-copies all fields without mutating the source provider.
      local copy = Settings.withResolvedKey(https_provider, resolved)
      assert.are.equal("sk-file-123", copy.api_key)
      assert.are.equal("keep-me", copy.custom_field)
      assert.is_nil(https_provider.api_key)

      -- UTF-8 BOM and CRLF are stripped cleanly.
      assert.is_true(
        util.writeToFile(
          "\239\187\191  sk-bom-456 \r\n",
          Settings.getKeyFilePath("OpenAI")
        )
      )
      assert.is_true(Settings.hasKeyFile("OpenAI"))
      assert.are.equal("sk-bom-456", Settings.resolveApiKey(https_provider))

      -- BOM + whitespace only counts as empty/missing.
      assert.is_true(
        util.writeToFile(
          "\239\187\191   \r\n",
          Settings.getKeyFilePath("OpenAI")
        )
      )
      assert.is_false(Settings.hasKeyFile("OpenAI"))
      assert.is_nil(Settings.resolveApiKey(https_provider))

      -- Internal whitespace/newlines in a key file are rejected for both HTTPS and HTTP.
      assert.is_true(
        util.writeToFile(
          "sk-line1\nsk-line2\n",
          Settings.getKeyFilePath("OpenAI")
        )
      )
      local bad_file, bad_file_err = Settings.resolveApiKey(https_provider)
      assert.is_nil(bad_file)
      assert.are.equal(
        T(
          gettext("API key in %1 must not contain spaces."),
          Settings.getKeyFilePath("OpenAI")
        ),
        bad_file_err
      )

      -- HTTP provider with a valid key file still sends that key.
      assert.is_true(Settings.writeKeyFile("Ollama", "local-token"))
      assert.are.equal("local-token", Settings.resolveApiKey(http_provider))
    end)
  end)

  describe("provider CRUD and persistence", function()
    it("saves, updates, switches, deletes without touching key files, checks conflicts, and never writes api_key", function()
      local info_spy = spy.on(logger, "info")
      local ok, err = pcall(function()
        local s = Settings:new()
        assert.is_nil(s:getActiveProvider())

        assert.is_true(Settings.writeKeyFile("OpenAI", "sk-secret-1"))
        local p1 = assert(s:saveProvider({
          name = "OpenAI",
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          api_key = "sk-should-be-dropped",
          model = "gpt-5-mini",
        }))
        assert.are.equal(p1.id, s:getActiveProviderId())
        assert.is_nil(p1.api_key)

        -- Reject another provider whose name maps to the same key file.
        local dup, dup_err = s:saveProvider({
          name = "openai",
          protocol = "openai",
          base_url = "https://other.example/v1",
          model = "gpt-5-mini",
        })
        assert.is_nil(dup)
        assert.are.equal(
          T(
            gettext(
              "Another provider already uses key file %1. Choose a distinct name."
            ),
            Settings.getKeyFilePath("OpenAI")
          ),
          dup_err
        )

        local p2 = assert(s:saveProvider({
          name = "Claude",
          protocol = "anthropic",
          base_url = "https://api.anthropic.com/v1",
          model = "claude-sonnet-4-5",
        }))
        assert.are.equal(p1.id, s:getActiveProviderId())

        s:setActiveProvider(p2.id)
        assert.are.equal("Claude", s:getActiveProvider().name)

        p2.model = "claude-opus-4-5"
        assert(s:saveProvider(p2))
        s:flush()

        local raw_settings = assert(util.readFromFile(settings_file, "rb"))
        assert.is_nil(raw_settings:find("api_key", 1, true))
        assert.is_nil(raw_settings:find("sk-should-be-dropped", 1, true))
        assert.is_nil(raw_settings:find("sk-secret-1", 1, true))

        local reloaded = Settings:new()
        assert.are.equal(p2.id, reloaded:getActiveProviderId())
        assert.are.equal("claude-opus-4-5", reloaded:getActiveProvider().model)

        assert.is_true(reloaded:deleteProvider(p2.id))
        assert.are.equal(p1.id, reloaded:getActiveProviderId())

        assert.is_true(reloaded:deleteProvider(p1.id))
        assert.is_nil(reloaded:getActiveProviderId())
        assert.is_nil(reloaded:getActiveProvider())
        assert.is_false(reloaded:deleteProvider("missing"))
        -- Deleting a provider leaves its key file intact on disk.
        assert.is_true(Settings.hasKeyFile("OpenAI"))
      end)
      local logged_fixme = false
      for _, call in ipairs(info_spy.calls) do
        if type(call.vals[1]) == "string" and call.vals[1]:find("FixMe:") then
          logged_fixme = true
        end
      end
      info_spy:revert()
      assert.is_true(ok, err)
      assert.is_false(logged_fixme)
    end)

    it("keeps Settings:new side-effect-free on legacy inline api_key records and strips them on next save", function()
      local legacy_store = LuaSettings:open(settings_file)
      legacy_store:save("active_provider", "provider_1")
      legacy_store:save("next_provider_id", 2)
      legacy_store:save("providers", {
        provider_1 = {
          id = "provider_1",
          name = "OpenAI",
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          api_key = "sk-legacy-1",
          model = "gpt-5-mini",
        },
        provider_2 = {
          id = "provider_2",
          name = "Claude",
          protocol = "anthropic",
          base_url = "https://api.anthropic.com/v1",
          api_key = "sk-legacy-2",
          model = "claude-sonnet-4-5",
        },
      })
      legacy_store:flush()
      local raw_before = assert(util.readFromFile(settings_file, "rb"))
      assert.is_truthy(raw_before:find("sk-legacy-1", 1, true))

      -- Opening Settings does not migrate, create key files, or rewrite settings.
      local s = Settings:new()
      assert.is_false(Settings.hasKeyFile("OpenAI"))
      assert.is_false(Settings.hasKeyFile("Claude"))
      assert.are.equal(raw_before, util.readFromFile(settings_file, "rb"))

      -- Accessors never expose legacy inline api_key.
      assert.is_nil(s:getProvider("provider_1").api_key)
      assert.is_nil(s:getActiveProvider().api_key)
      assert.is_nil(s:getProviders().provider_2.api_key)

      -- Next saveProvider strips api_key from ALL records in settings/assistant.lua.
      local p1 = s:getProvider("provider_1")
      p1.model = "gpt-5"
      assert(s:saveProvider(p1))
      s:flush()

      local raw_after = assert(util.readFromFile(settings_file, "rb"))
      assert.is_nil(raw_after:find("api_key", 1, true))
      assert.is_nil(raw_after:find("sk-legacy-1", 1, true))
      assert.is_nil(raw_after:find("sk-legacy-2", 1, true))
    end)
  end)

  describe("prompts", function()
    it("provides localized defaults and distinguishes empty lists from nil reset", function()
      local s = Settings:new()
      assert.is_truthy(s:getSystemPrompt():find("concise sentences"))
      assert.is_truthy(s:getSystemPrompt():find("without bullet points"))
      assert.is_truthy(s:getAnnotatePrompt():find("plain%-text sentences"))

      s:setSystemPrompt("  Custom system  ")
      s:setAnnotatePrompt("  Custom annotate  ")
      assert.are.equal("Custom system", s:getSystemPrompt())
      assert.are.equal("Custom annotate", s:getAnnotatePrompt())

      s:setSystemPrompt("   ")
      s:setAnnotatePrompt(nil)
      assert.are.equal(Settings.DEFAULT_SYSTEM_PROMPT, s:getSystemPrompt())
      assert.are.equal(Settings.DEFAULT_ANNOTATE_PROMPT, s:getAnnotatePrompt())

      local hl = s:getHighlightPrompts()
      assert.are.equal(3, #hl)
      assert.are.equal(gettext("Explain"), hl[1].text)
      assert.are.equal(gettext("Translate"), hl[2].text)
      assert.are.equal(gettext("Summarize"), hl[3].text)
      hl[1].text = "Mutated"
      assert.are_not.equal("Mutated", s:getHighlightPrompts()[1].text)

      s:setHighlightPrompts({
        { text = "Define", prompt = "Define it." },
        { text = "", prompt = "Ignored" },
      })
      assert.are.equal(1, #s:getHighlightPrompts())
      assert.are.equal("Define", s:getHighlightPrompts()[1].text)

      -- Saving an explicit empty list keeps 0 quick prompts instead of snapping back to defaults.
      s:setHighlightPrompts({})
      s:flush()
      local reloaded = Settings:new()
      assert.are.equal(0, #reloaded:getHighlightPrompts())

      -- Passing nil resets back to defaults.
      reloaded:setHighlightPrompts(nil)
      assert.are.equal(3, #reloaded:getHighlightPrompts())

      local book = reloaded:getBookPrompts()
      assert.are.equal(2, #book)
      assert.are.equal(gettext("About"), book[1].text)
      assert.are.equal(gettext("Themes"), book[2].text)

      reloaded:setBookPrompts({})
      assert.are.equal(0, #reloaded:getBookPrompts())
      reloaded:setBookPrompts(nil)
      assert.are.equal(2, #reloaded:getBookPrompts())
    end)
  end)
end)
