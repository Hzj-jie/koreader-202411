describe("assistant.koplugin settings", function()
  local Settings, gettext
  local settings_path

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Settings = require("plugins/assistant.koplugin/settings")
    gettext = require("gettext")
  end)

  teardown(function()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  before_each(function()
    settings_path =
      string.format("/tmp/ko_assistant_settings_%d_%d.lua", os.time(), math.random(100000))
    os.remove(settings_path)
  end)

  after_each(function()
    os.remove(settings_path)
  end)

  describe("validateProvider", function()
    it("normalizes valid HTTPS and local HTTP providers", function()
      local rec, err = Settings.validateProvider({
        name = "  My OpenAI  ",
        protocol = "openai",
        base_url = " https://api.openai.com/v1/// ",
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
    it("saves, updates, switches, deletes, and reloads providers", function()
      local s = Settings:new(settings_path)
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

      local reloaded = Settings:new(settings_path)
      assert.are.equal(p2.id, reloaded:getActiveProviderId())
      assert.are.equal("claude-opus-4-5", reloaded:getActiveProvider().model)

      assert.is_true(reloaded:deleteProvider(p2.id))
      assert.are.equal(p1.id, reloaded:getActiveProviderId())

      assert.is_true(reloaded:deleteProvider(p1.id))
      assert.is_nil(reloaded:getActiveProviderId())
      assert.is_nil(reloaded:getActiveProvider())
      assert.is_false(reloaded:deleteProvider("missing"))
    end)
  end)

  describe("prompts", function()
    it("provides concise defaults and supports custom values and resets", function()
      local s = Settings:new(settings_path)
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
      assert.is_true(#hl >= 3)
      hl[1].text = "Mutated"
      assert.are_not.equal("Mutated", s:getHighlightPrompts()[1].text)

      s:setHighlightPrompts({
        { text = "Define", prompt = "Define it." },
        { text = "", prompt = "Ignored" },
      })
      assert.are.equal(1, #s:getHighlightPrompts())
      assert.are.equal("Define", s:getHighlightPrompts()[1].text)

      s:setHighlightPrompts(nil)
      assert.are.equal(
        #Settings.DEFAULT_HIGHLIGHT_PROMPTS,
        #s:getHighlightPrompts()
      )

      s:setBookPrompts({ { text = "Genre", prompt = "What genre?" } })
      assert.are.equal("Genre", s:getBookPrompts()[1].text)
      s:setBookPrompts({})
      assert.are.equal(#Settings.DEFAULT_BOOK_PROMPTS, #s:getBookPrompts())
    end)
  end)
end)
