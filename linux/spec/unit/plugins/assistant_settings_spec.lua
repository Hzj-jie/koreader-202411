describe("assistant.koplugin settings", function()
  local DataStorage, Settings, gettext, logger
  local settings_file

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    DataStorage = require("datastorage")
    Settings = require("plugins/assistant.koplugin/settings")
    gettext = require("gettext")
    logger = require("logger")
    settings_file = DataStorage:getSettingsDir() .. "/assistant.lua"
  end)

  teardown(function()
    os.remove(settings_file)
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    os.remove(settings_file)
  end)

  after_each(function()
    os.remove(settings_file)
  end)

  describe("validateProvider", function()
    it("normalizes HTTPS, local HTTP, and full endpoint URLs for all four protocols", function()
      local rec, err = Settings.validateProvider({
        name = "  My OpenAI  ",
        protocol = "openai",
        base_url = " https://api.openai.com/v1/chat/completions/// ",
        api_key = "  sk-test-123  ",
        model = " gpt-5-mini ",
        models_url = " https://api.openai.com/v1/models/ ",
      })
      assert.is_nil(err)
      assert.are.equal("My OpenAI", rec.name)
      assert.are.equal("openai", rec.protocol)
      assert.are.equal("https://api.openai.com/v1", rec.base_url)
      assert.are.equal("sk-test-123", rec.api_key)
      assert.are.equal("gpt-5-mini", rec.model)
      assert.are.equal("https://api.openai.com/v1/models", rec.models_url)

      local resp_rec, resp_err = Settings.validateProvider({
        name = "Responses",
        protocol = "responses",
        base_url = "https://api.openai.com/v1/responses/",
        api_key = "sk-r",
        model = "gpt-5-mini",
      })
      assert.is_nil(resp_err)
      assert.are.equal("https://api.openai.com/v1", resp_rec.base_url)

      local ant_rec, ant_err = Settings.validateProvider({
        name = "Anthropic",
        protocol = "anthropic",
        base_url = "https://api.anthropic.com/v1/messages",
        api_key = "sk-ant",
        model = "claude-sonnet-4-5",
      })
      assert.is_nil(ant_err)
      assert.are.equal("https://api.anthropic.com/v1", ant_rec.base_url)

      local gem_rec, gem_err = Settings.validateProvider({
        name = "Gemini",
        protocol = "gemini",
        base_url = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent",
        api_key = "AIza-1",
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
        api_key = "",
        model = "llama3.2",
      })
      assert.is_nil(local_err)
      assert.are.equal("", local_rec.api_key)
      assert.are.equal("http://localhost:11434/v1", local_rec.base_url)

      local fetch_rec, fetch_err = Settings.validateProvider({
        name = "Custom",
        protocol = "openai",
        base_url = "https://example.com/v1",
        api_key = "sk-1",
        model = "",
      }, { require_model = false })
      assert.is_nil(fetch_err)
      assert.are.equal("", fetch_rec.model)
    end)

    it("rejects invalid protocols, URLs, keys, and missing fields", function()
      local ok, err = Settings.validateProvider({
        name = "Bad",
        protocol = "gigachat",
        base_url = "https://example.com",
        api_key = "k",
        model = "m",
      })
      assert.is_nil(ok)
      assert.are.equal(gettext("Unsupported provider protocol."), err)

      ok, err = Settings.validateProvider({
        name = "",
        protocol = "openai",
        base_url = "https://example.com",
        api_key = "k",
        model = "m",
      })
      assert.is_nil(ok)
      assert.are.equal(gettext("Provider name is required."), err)

      ok, err = Settings.validateProvider({
        name = "BadURL",
        protocol = "openai",
        base_url = "ftp://example.com",
        api_key = "k",
        model = "m",
      })
      assert.is_nil(ok)
      assert.are.equal(
        gettext("Base URL must start with http:// or https://."),
        err
      )

      ok, err = Settings.validateProvider({
        name = "BadKey",
        protocol = "anthropic",
        base_url = "https://api.anthropic.com/v1",
        api_key = "sk with space",
        model = "claude",
      })
      assert.is_nil(ok)
      assert.are.equal(gettext("API key must not contain spaces."), err)

      ok, err = Settings.validateProvider({
        name = "NoKey",
        protocol = "gemini",
        base_url = "https://generativelanguage.googleapis.com/v1beta/models",
        api_key = "",
        model = "gemini-2.5-flash",
      })
      assert.is_nil(ok)
      assert.are.equal(gettext("API key is required for HTTPS endpoints."), err)

      ok, err = Settings.validateProvider({
        name = "NoModel",
        protocol = "responses",
        base_url = "https://api.openai.com/v1",
        api_key = "sk-1",
        model = "   ",
      })
      assert.is_nil(ok)
      assert.are.equal(gettext("Model is required."), err)
    end)
  end)

  describe("provider CRUD and persistence", function()
    it("saves, updates, switches, deletes, and reloads providers without LuaSettings FixMe logs", function()
      local info_spy = spy.on(logger, "info")
      local ok, err = pcall(function()
        local s = Settings:new()
        assert.is_nil(s:getActiveProvider())

        local p1 = assert(s:saveProvider({
          name = "OpenAI",
          protocol = "openai",
          base_url = "https://api.openai.com/v1",
          api_key = "sk-1",
          model = "gpt-5-mini",
        }))
        assert.are.equal(p1.id, s:getActiveProviderId())

        local p2 = assert(s:saveProvider({
          name = "Claude",
          protocol = "anthropic",
          base_url = "https://api.anthropic.com/v1",
          api_key = "sk-ant-2",
          model = "claude-sonnet-4-5",
        }))
        assert.are.equal(p1.id, s:getActiveProviderId())

        s:setActiveProvider(p2.id)
        assert.are.equal("Claude", s:getActiveProvider().name)

        p2.model = "claude-opus-4-5"
        assert(s:saveProvider(p2))
        s:flush()

        local reloaded = Settings:new()
        assert.are.equal(p2.id, reloaded:getActiveProviderId())
        assert.are.equal("claude-opus-4-5", reloaded:getActiveProvider().model)

        assert.is_true(reloaded:deleteProvider(p2.id))
        assert.are.equal(p1.id, reloaded:getActiveProviderId())

        assert.is_true(reloaded:deleteProvider(p1.id))
        assert.is_nil(reloaded:getActiveProviderId())
        assert.is_nil(reloaded:getActiveProvider())
        assert.is_false(reloaded:deleteProvider("missing"))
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
