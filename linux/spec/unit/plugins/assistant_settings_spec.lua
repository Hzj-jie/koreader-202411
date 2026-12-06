describe("assistant.koplugin settings", function()
  local DataStorage, Language, LuaSettings, Settings, T, gettext, lfs, logger, util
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
    Language = require("ui/language")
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
    it("resolves provider key file paths deterministically including UTF-8, uses getFullDataDir, and never crashes on bad names", function()
      local full_path, rel_path = Settings.getKeyFilePath("OpenAI")
      assert.are.equal("assistant_keys/openai.txt", rel_path)
      assert.are.equal(
        DataStorage:getFullDataDir() .. "/assistant_keys/openai.txt",
        full_path
      )
      assert.are.equal("/", full_path:sub(1, 1))

      -- Pin getFullDataDir usage even when getDataDir is relative (".").
      local orig_full = DataStorage.getFullDataDir
      DataStorage.getFullDataDir = function()
        return "/mnt/us/koreader"
      end
      local pinned_full, pinned_rel = Settings.getKeyFilePath("OpenAI")
      DataStorage.getFullDataDir = orig_full
      assert.are.equal("/mnt/us/koreader/assistant_keys/openai.txt", pinned_full)
      assert.are.equal("assistant_keys/openai.txt", pinned_rel)

      local _, resp_rel = Settings.getKeyFilePath("OpenAI Responses")
      assert.are.equal("assistant_keys/openai_responses.txt", resp_rel)
      local _, custom_rel = Settings.getKeyFilePath("Custom (OpenAI)")
      assert.are.equal("assistant_keys/custom_openai.txt", custom_rel)
      local _, punct_rel = Settings.getKeyFilePath("  My / Provider: v2?  ")
      assert.are.equal("assistant_keys/my_provider_v2.txt", punct_rel)
      local _, utf8_rel = Settings.getKeyFilePath("我的 OpenAI")
      assert.are.equal("assistant_keys/我的_openai.txt", utf8_rel)
      local _, accent_rel = Settings.getKeyFilePath("Café-AI")
      assert.are.equal("assistant_keys/café-ai.txt", accent_rel)

      -- Invalid/untrusted names return nil, err rather than raising.
      local nil_p, nil_e = Settings.getKeyFilePath(nil)
      assert.is_nil(nil_p)
      assert.are.equal(gettext("Provider name is required."), nil_e)
      local num_p, num_e = Settings.getKeyFilePath(123)
      assert.is_nil(num_p)
      assert.are.equal(gettext("Provider name is required."), num_e)
      for _, bad in ipairs({ "", "   " }) do
        local p, e = Settings.getKeyFilePath(bad)
        assert.is_nil(p)
        assert.are.equal(gettext("Provider name is required."), e)
      end
      for _, bad in ipairs({ "...", "---", "///" }) do
        local p, e = Settings.getKeyFilePath(bad)
        assert.is_nil(p)
        assert.are.equal(
          gettext("Provider name must contain letters or digits."),
          e
        )
      end
      local long_p, long_e = Settings.getKeyFilePath(string.rep("a", 241))
      assert.is_nil(long_p)
      assert.are.equal(gettext("Provider name is too long."), long_e)

      local gemini_preset
      for _, preset in ipairs(Settings.PRESETS) do
        local preset_full, preset_rel = Settings.getKeyFilePath(preset.name)
        assert.is_string(preset_full)
        assert.is_string(preset_rel)
        if preset.name == "Gemini" then
          gemini_preset = preset
        end
      end
      assert.is_not_nil(gemini_preset)
      assert.are.equal("gemini-flash-lite-latest", gemini_preset.model)
    end)

    it("writes, reads with BOM stripping, validates override and disk keys, and handles HTTPS vs HTTP and bad stored names", function()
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
        api_key = "sk-stale-inline",
        model = "llama3.2",
      }
      local openai_path = assert(Settings.getKeyFilePath("OpenAI"))

      -- Missing key file: HTTPS rejects with instructions naming full path; HTTP succeeds with "".
      assert.is_nil(Settings.readKeyFile(openai_path))
      local resolved, err = Settings.resolveProvider(https_provider)
      assert.is_nil(resolved)
      assert.are.equal(
        T(
          gettext(
            "API key file not found or empty: %1\n\nPlease create this file with your API key or enter the key in AI Assistant settings -> Providers, otherwise Ask will not work."
          ),
          openai_path
        ),
        err
      )

      -- HTTP provider with no key file succeeds with "" and overwrites any stale inline api_key.
      local http_resolved, http_err = Settings.resolveProvider(http_provider)
      assert.is_nil(http_err)
      assert.are.equal("", http_resolved.api_key)

      -- Strict override_key: asserts non-empty string, validates spaces, never falls back to disk, never touches disk.
      assert.has_error(function()
        Settings.resolveProvider(https_provider, "")
      end)
      assert.has_error(function()
        Settings.resolveProvider(https_provider, "   ")
      end)
      assert.has_error(function()
        Settings.writeKeyFile("!!!", "sk-1")
      end)
      assert.has_error(function()
        Settings.writeKeyFile("OpenAI", "   ")
      end)
      assert.has_error(function()
        Settings.writeKeyFile("OpenAI", "sk bad")
      end)
      assert.has_error(function()
        Settings.readKeyFile(nil)
      end)

      local typed_resolved, typed_err =
        Settings.resolveProvider(https_provider, "  sk-typed-1  ")
      assert.is_nil(typed_err)
      assert.are.equal("sk-typed-1", typed_resolved.api_key)
      assert.are.equal("keep-me", typed_resolved.custom_field)
      assert.is_nil(https_provider.api_key)
      assert.is_nil(Settings.readKeyFile(openai_path))

      local bad_typed, bad_typed_err =
        Settings.resolveProvider(https_provider, "sk with space")
      assert.is_nil(bad_typed)
      assert.are.equal(gettext("API key must not contain spaces."), bad_typed_err)

      -- writeKeyFile persists trimmed key atomically and resolveProvider reads it into a copy.
      assert.is_true(Settings.writeKeyFile("OpenAI", "  sk-file-123  "))
      assert.are.equal("sk-file-123", Settings.readKeyFile(openai_path))
      assert.are.equal("sk-file-123\n", util.readFromFile(openai_path, "rb"))
      local file_resolved, res_err = Settings.resolveProvider(https_provider)
      assert.is_nil(res_err)
      assert.are.equal("sk-file-123", file_resolved.api_key)
      assert.are.equal("keep-me", file_resolved.custom_field)
      assert.is_nil(https_provider.api_key)

      -- Even with a key file on disk, an empty override_key errors out instead of falling back.
      assert.has_error(function()
        Settings.resolveProvider(https_provider, "   ")
      end)

      -- UTF-8 BOM and CRLF are stripped cleanly.
      assert.is_true(
        util.writeToFile("\239\187\191  sk-bom-456 \r\n", openai_path)
      )
      assert.are.equal("sk-bom-456", Settings.readKeyFile(openai_path))
      assert.are.equal(
        "sk-bom-456",
        assert(Settings.resolveProvider(https_provider)).api_key
      )

      -- BOM + whitespace only counts as empty/missing.
      assert.is_true(util.writeToFile("\239\187\191   \r\n", openai_path))
      assert.is_nil(Settings.readKeyFile(openai_path))
      assert.is_nil(Settings.resolveProvider(https_provider))

      -- Internal whitespace/newlines in a key file are rejected for both HTTPS and HTTP.
      assert.is_true(util.writeToFile("sk-line1\nsk-line2\n", openai_path))
      local bad_file, bad_file_err = Settings.resolveProvider(https_provider)
      assert.is_nil(bad_file)
      assert.are.equal(
        T(gettext("API key in %1 must not contain spaces."), openai_path),
        bad_file_err
      )

      -- HTTP provider with a valid key file sends that key instead of any inline api_key.
      assert.is_true(Settings.writeKeyFile("Ollama", "local-token"))
      assert.are.equal(
        "local-token",
        assert(Settings.resolveProvider(http_provider)).api_key
      )

      -- Corrupted stored provider names return nil, err instead of crashing.
      local bad_name_res, bad_name_err = Settings.resolveProvider({
        name = "!!!",
        protocol = "openai",
        base_url = "https://api.openai.com/v1",
        model = "gpt-5-mini",
      })
      assert.is_nil(bad_name_res)
      assert.are.equal(
        gettext("Provider name must contain letters or digits."),
        bad_name_err
      )

      local long_name_res, long_name_err = Settings.resolveProvider({
        name = string.rep("a", 241),
        protocol = "openai",
        base_url = "https://api.openai.com/v1",
        model = "gpt-5-mini",
      })
      assert.is_nil(long_name_res)
      assert.are.equal(gettext("Provider name is too long."), long_name_err)
    end)
  end)

  describe("provider CRUD and persistence", function()
    it("saves, updates, switches, deletes without touching key files, checks exact and key-file conflicts, and never writes api_key", function()
      local info_spy = spy.on(logger, "info")
      local ok, err = pcall(function()
        local s = Settings:new()
        assert.is_nil(s:getActiveProvider())
        assert.is_nil(s:getProvider(nil))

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

        -- Exact duplicate name gives the exact-match message.
        local exact_dup, exact_dup_err = s:saveProvider({
          name = "OpenAI",
          protocol = "openai",
          base_url = "https://other.example/v1",
          model = "gpt-5-mini",
        })
        assert.is_nil(exact_dup)
        assert.are.equal(
          T(
            gettext(
              'A provider named "%1" already exists. Choose a different name.'
            ),
            "OpenAI"
          ),
          exact_dup_err
        )

        -- Different spelling mapping to the same key file names both the existing provider and relative key file.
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
              'Provider name conflicts with "%1" (both use %2). Choose a different name.'
            ),
            "OpenAI",
            "assistant_keys/openai.txt"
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
        assert.are.equal(
          "sk-secret-1",
          Settings.readKeyFile(assert(Settings.getKeyFilePath("OpenAI")))
        )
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

    it("keeps Settings:new side-effect-free, ignores legacy inline api_key, and tolerates corrupted stored names in checkNameConflict", function()
      local legacy_store = LuaSettings:open(settings_file)
      legacy_store:save("active_provider", "provider_1")
      legacy_store:save("next_provider_id", 3)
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
          name = "!!!",
          protocol = "openai",
          base_url = "https://bad.example/v1",
          model = "m",
        },
        provider_3 = {
          id = "provider_3",
          name = string.rep("x", 241),
          protocol = "openai",
          base_url = "https://long.example/v1",
          model = "m",
        },
      })
      legacy_store:flush()
      local raw_before = assert(util.readFromFile(settings_file, "rb"))
      assert.is_truthy(raw_before:find("sk-legacy-1", 1, true))

      -- Opening Settings does not migrate, create key files, or rewrite settings.
      local s = Settings:new()
      assert.is_nil(
        Settings.readKeyFile(assert(Settings.getKeyFilePath("OpenAI")))
      )
      assert.are.equal(raw_before, util.readFromFile(settings_file, "rb"))

      -- resolveProvider ignores legacy inline api_key when no key file exists.
      assert.is_nil(Settings.resolveProvider(s:getProvider("provider_1")))

      -- Corrupted sibling names do not crash saving another valid provider.
      local added = assert(s:saveProvider({
        name = "Claude",
        protocol = "anthropic",
        base_url = "https://api.anthropic.com/v1",
        model = "claude-sonnet-4-5",
      }))
      assert.are.equal("Claude", added.name)

      -- Re-saving provider_1 drops its inline api_key from settings/assistant.lua.
      local p1 = util.tableDeepCopy(s:getProvider("provider_1"))
      p1.model = "gpt-5"
      assert(s:saveProvider(p1))
      s:flush()

      local raw_after = assert(util.readFromFile(settings_file, "rb"))
      assert.is_nil(raw_after:find("sk-legacy-1", 1, true))
      assert.is_nil(raw_after:find("api_key", 1, true))

      -- getProvider returns nil when a stored entry is not a table.
      local bad_store = LuaSettings:open(settings_file)
      bad_store:save("providers", { bad_entry = "not-a-table" })
      bad_store:flush()
      local bad_settings = Settings:new()
      assert.is_nil(bad_settings:getProvider("bad_entry"))
    end)

    it("sanitizes corrupted providers, active_provider, and next_provider_id from persisted assistant.lua", function()
      local corrupt_store = LuaSettings:open(settings_file)
      corrupt_store:save("active_provider", 123)
      corrupt_store:save("next_provider_id", "bad")
      corrupt_store:save("providers", {
        bad_num = 123,
        [99] = {
          id = 99,
          name = "NumericKey",
          protocol = "openai",
          base_url = "https://num.example/v1",
          model = "m",
        },
        bad_no_name = {
          id = "bad_no_name",
          protocol = "openai",
          base_url = "https://noname.example/v1",
          model = "m",
        },
        bad_proto = {
          id = "bad_proto",
          name = "BadProto",
          protocol = "unknown",
          base_url = "https://proto.example/v1",
          model = "m",
        },
        bad_no_model = {
          id = "bad_no_model",
          name = "NoModel",
          protocol = "openai",
          base_url = "https://nomodel.example/v1",
        },
        p_ok = {
          name = "ValidOne",
          protocol = "openai",
          base_url = "https://valid.example/v1/",
          model = "gpt-5",
        },
      })
      corrupt_store:flush()

      local s = Settings:new()
      assert.is_nil(s:getActiveProviderId())
      assert.is_nil(s:getActiveProvider())
      assert.is_nil(s:getProvider(123))
      assert.is_nil(s:getProvider(""))
      assert.is_nil(s:getProvider("bad_num"))
      assert.is_nil(s:getProvider("bad_no_name"))
      assert.is_nil(s:getProvider("bad_no_model"))

      local providers = s:getProviders()
      assert.is_not_nil(providers.p_ok)
      assert.are.equal("p_ok", providers.p_ok.id)
      assert.are.equal("https://valid.example/v1", providers.p_ok.base_url)
      assert.is_nil(providers.bad_num)
      assert.is_nil(providers[99])
      assert.is_nil(providers.bad_no_name)
      assert.is_nil(providers.bad_proto)
      assert.is_nil(providers.bad_no_model)

      local saved = assert(s:saveProvider({
        name = "Fresh",
        protocol = "openai",
        base_url = "https://fresh.example/v1",
        model = "gpt-5-mini",
      }))
      assert.are.equal("provider_1", saved.id)
      assert.are.equal("provider_1", s:getActiveProviderId())

      -- Negative next_provider_id resets cleanly instead of producing provider_-2.
      s.store:save("next_provider_id", -3)
      local reset_saved = assert(s:saveProvider({
        name = "ResetId",
        protocol = "openai",
        base_url = "https://reset.example/v1",
        model = "gpt-5-mini",
      }))
      assert.are.equal("provider_2", reset_saved.id)
    end)
  end)

  describe("prompts", function()
    it("provides localized defaults and distinguishes empty lists from nil reset", function()
      local s = Settings:new()
      assert.is_truthy(s:getSystemPrompt():find("concise sentences"))
      assert.is_truthy(s:getSystemPrompt():find("without bullet points"))
      assert.is_truthy(
        s:getSystemPrompt():find("language of the book or passage", 1, true)
      )
      assert.is_truthy(
        s:getSystemPrompt():find("along with your own knowledge", 1, true)
      )
      assert.is_truthy(
        s:getSystemPrompt():find("rather than inventing details", 1, true)
      )
      assert.is_nil(s:getSystemPrompt():find("rely only", 1, true))
      assert.is_truthy(
        s:getAnnotatePrompt()
          :find("five to eight concise plain-text sentences", 1, true)
      )
      assert.is_truthy(
        s:getAnnotatePrompt()
          :find("same language as the book or passage", 1, true)
      )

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

      local orig_lang = G_reader_settings:read("language")
      local lang_ok, lang_err = pcall(function()
        G_reader_settings:delete("language")
        assert.are.equal(
          "Translate the highlighted passage from the book's language into English naturally and concisely.",
          s:getHighlightPrompts()[2].prompt
        )
        G_reader_settings:save("language", "C")
        assert.are.equal(
          "Translate the highlighted passage from the book's language into English naturally and concisely.",
          s:getHighlightPrompts()[2].prompt
        )
        G_reader_settings:save("language", "en")
        assert.are.equal(
          "Translate the highlighted passage from the book's language into English naturally and concisely.",
          s:getHighlightPrompts()[2].prompt
        )
        G_reader_settings:save("language", "zh_CN")
        assert.are.equal(
          "Translate the highlighted passage from the book's language into 简体中文 naturally and concisely.",
          s:getHighlightPrompts()[2].prompt
        )
      end)
      G_reader_settings:save("language", orig_lang)
      assert.is_true(lang_ok, lang_err)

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

      -- Passing nil resets back to defaults without building the default list.
      local lang_spy = spy.on(Language, "getLanguageName")
      reloaded:setHighlightPrompts(nil)
      lang_spy:revert()
      assert.spy(lang_spy).was_not_called()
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

    it("omits unchanged default prompts when saving while persisting modified values and empty lists", function()
      local s = Settings:new()

      -- Saving a custom prompt persists it; re-saving the unchanged default removes the key from disk.
      s:setSystemPrompt("Custom system")
      s:setAnnotatePrompt("Custom annotate")
      s:flush()
      local saved_store = LuaSettings:open(settings_file)
      assert.are.equal("Custom system", saved_store:read("system_prompt"))
      assert.are.equal("Custom annotate", saved_store:read("annotate_prompt"))

      s:setSystemPrompt("  " .. Settings.DEFAULT_SYSTEM_PROMPT .. "  ")
      s:setAnnotatePrompt("  " .. Settings.DEFAULT_ANNOTATE_PROMPT .. "  ")
      s:flush()
      saved_store = LuaSettings:open(settings_file)
      assert.is_nil(saved_store:read("system_prompt"))
      assert.is_nil(saved_store:read("annotate_prompt"))

      -- Saving modified quick prompt lists persists them; saving unchanged defaults omits them.
      local default_hl = s:getHighlightPrompts()
      local default_book = s:getBookPrompts()
      s:setHighlightPrompts({ { text = "Define", prompt = "Define it." } })
      s:setBookPrompts({ { text = "Cast", prompt = "List the characters." } })
      s:flush()
      saved_store = LuaSettings:open(settings_file)
      assert.are.equal(1, #saved_store:readTable("highlight_prompts"))
      assert.are.equal(1, #saved_store:readTable("book_prompts"))

      s:setHighlightPrompts(default_hl)
      s:setBookPrompts(default_book)
      s:flush()
      saved_store = LuaSettings:open(settings_file)
      assert.is_nil(saved_store:readTable("highlight_prompts"))
      assert.is_nil(saved_store:readTable("book_prompts"))

      -- Saving explicit empty prompt lists still persists {} (distinguished from nil reset).
      s:setHighlightPrompts({})
      s:setBookPrompts({})
      s:flush()
      saved_store = LuaSettings:open(settings_file)
      assert.are.same({}, saved_store:readTable("highlight_prompts"))
      assert.are.same({}, saved_store:readTable("book_prompts"))
    end)

    it(
      "filters corrupted prompt entries on read and save while preserving valid order",
      function()
        local raw = LuaSettings:open(settings_file)
        raw:save("highlight_prompts", {
          42,
          { text = " First ", prompt = " Do first. " },
          "not a table",
          { text = 123, prompt = "Non-string text" },
          { text = "Blank prompt", prompt = "   " },
          { text = "Missing prompt" },
          { text = "Second", prompt = "Do second." },
        })
        raw:save("book_prompts", {
          99,
          "bad",
          { text = "  ", prompt = "Blank text" },
        })
        raw:flush()

        local s = Settings:new()
        assert.are.same({
          { text = "First", prompt = "Do first." },
          { text = "Second", prompt = "Do second." },
        }, s:getHighlightPrompts())
        assert.are.same({}, s:getBookPrompts())

        s:setHighlightPrompts({
          7,
          "ignored",
          { text = "  Kept  ", prompt = "  Keep me.  " },
          { text = "Dropped", prompt = " " },
        })
        s:flush()
        assert.are.same({
          { text = "Kept", prompt = "Keep me." },
        }, LuaSettings:open(settings_file):readTable("highlight_prompts"))
        assert.are.same({
          { text = "Kept", prompt = "Keep me." },
        }, s:getHighlightPrompts())
      end
    )
  end)
end)
