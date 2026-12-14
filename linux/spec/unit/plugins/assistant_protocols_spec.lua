describe("assistant.koplugin protocols", function()
  local Settings, common, openai, responses, anthropic, gemini, gettext, json

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Settings = require("plugins/assistant.koplugin/settings")
    common = require("plugins/assistant.koplugin/protocols/common")
    openai = common.get("openai")
    responses = common.get("responses")
    anthropic = common.get("anthropic")
    gemini = common.get("gemini")
    gettext = require("gettext")
    json = require("rapidjson")
  end)

  teardown(function()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  describe("openai protocol", function()
    local provider = {
      protocol = "openai",
      base_url = "https://api.openai.com/v1",
      api_key = "sk-test",
      model = "gpt-5-mini",
    }

    it("builds chat completion and models requests", function()
      local req = openai.buildRequest(provider, {
        { role = "system", content = "Be brief.", extra = "drop" },
        { role = "user", content = "Explain this." },
      })
      assert.are.equal("POST", req.method)
      assert.are.equal("https://api.openai.com/v1/chat/completions", req.url)
      assert.are.equal("Bearer sk-test", req.headers["Authorization"])
      assert.is_nil(req.headers["Accept-Encoding"])
      local body = json.decode(req.body)
      assert.are.equal("gpt-5-mini", body.model)
      assert.are.equal(2, #body.messages)
      assert.is_nil(body.messages[1].extra)

      local local_req = openai.buildRequest({
        base_url = "http://localhost:11434/v1",
        api_key = "",
        model = "llama3.2",
      }, { { role = "user", content = "Hi" } })
      assert.is_nil(local_req.headers["Authorization"])

      local models_req = openai.buildModelsRequest(provider)
      assert.are.equal("GET", models_req.method)
      assert.are.equal("https://api.openai.com/v1/models", models_req.url)

      local custom_models_req = openai.buildModelsRequest({
        base_url = "https://openrouter.ai/api/v1",
        models_url = "https://openrouter.ai/api/v1/models/user",
        api_key = "sk-or",
      })
      assert.are.equal(
        "https://openrouter.ai/api/v1/models/user",
        custom_models_req.url
      )
    end)

    it("parses replies, strips think tags, and reports errors and models", function()
      local text, err = openai.parseReply(
        200,
        json.encode({
          choices = {
            { message = { content = "<think>scratch</think>\nClear answer." } },
          },
        })
      )
      assert.is_nil(err)
      assert.are.equal("Clear answer.", text)

      text, err = openai.parseReply(
        401,
        json.encode({ error = { message = "Invalid API key" } })
      )
      assert.is_nil(text)
      assert.are.equal("[401] Invalid API key", err)

      text, err = openai.parseReply(
        502,
        json.encode({ detail = { error = { message = "Upstream busy" } } })
      )
      assert.is_nil(text)
      assert.are.equal("[502] Upstream busy", err)

      text, err = openai.parseReply(200, '{"choices":[{"message":{"content":null}}]}')
      assert.is_nil(text)
      assert.are.equal(gettext("API response contained no answer text."), err)

      text, err = openai.parseReply("timeout", "")
      assert.is_nil(text)
      assert.are.equal("timeout", err)

      text, err = openai.parseReply(200, "not json")
      assert.is_nil(text)
      assert.are.equal(gettext("Failed to parse API response."), err)

      text, err = openai.parseReply(502, "  <html>Bad Gateway</html>  ")
      assert.is_nil(text)
      assert.are.equal("[502] <html>Bad Gateway</html>", err)

      text, err = openai.parseReply(500, string.rep("x", 220))
      assert.is_nil(text)
      assert.are.equal("[500] " .. string.rep("x", 200) .. "...", err)

      text, err = openai.parseReply(
        200,
        json.encode({
          choices = {
            { message = { content = "<think>only reasoning</think>  " } },
          },
        })
      )
      assert.is_nil(text)
      assert.are.equal(gettext("API response contained no answer text."), err)

      local models, m_err = openai.parseModels(
        200,
        json.encode({ data = { { id = "z-model" }, { id = "a-model" } } })
      )
      assert.is_nil(m_err)
      assert.are.same({ "a-model", "z-model" }, models)

      models, m_err = openai.parseModels(
        401,
        json.encode({ error = { message = "Unauthorized" } })
      )
      assert.is_nil(models)
      assert.are.equal("[401] Unauthorized", m_err)

      models, m_err = openai.parseModels(200, "not json")
      assert.is_nil(models)
      assert.are.equal(gettext("Failed to parse model list."), m_err)

      models, m_err = openai.parseModels(200, json.encode({ data = {} }))
      assert.is_nil(models)
      assert.are.equal(gettext("No models returned by provider."), m_err)
    end)
  end)

  describe("responses protocol", function()
    local provider = {
      protocol = "responses",
      base_url = "https://api.openai.com/v1",
      api_key = "sk-resp",
      model = "gpt-5-mini",
    }

    it("builds requests with instructions and input items", function()
      local req = responses.buildRequest(provider, {
        { role = "system", content = "Rule 1" },
        { role = "user", content = "Question" },
        { role = "assistant", content = "Answer" },
      })
      assert.are.equal("https://api.openai.com/v1/responses", req.url)
      local body = json.decode(req.body)
      assert.are.equal("Rule 1", body.instructions)
      assert.are.equal(2, #body.input)
      assert.are.equal("user", body.input[1].role)
      assert.are.equal("assistant", body.input[2].role)

      local models_req = responses.buildModelsRequest(provider)
      assert.are.equal("https://api.openai.com/v1/models", models_req.url)
    end)

    it("parses output_text, message blocks, errors, and models", function()
      local text, err = responses.parseReply(
        200,
        json.encode({ output_text = "Short reply." })
      )
      assert.is_nil(err)
      assert.are.equal("Short reply.", text)

      text, err = responses.parseReply(
        200,
        json.encode({
          output = {
            { type = "reasoning", summary = { { text = "hidden" } } },
            {
              type = "message",
              content = {
                { type = "output_text", text = "Part one." },
                { type = "text", text = "Part two." },
              },
            },
          },
        })
      )
      assert.is_nil(err)
      assert.are.equal("Part one.\n\nPart two.", text)

      text, err = responses.parseReply(
        429,
        json.encode({ error = { message = "Rate limited" } })
      )
      assert.is_nil(text)
      assert.are.equal("[429] Rate limited", err)

      text, err = responses.parseReply(
        200,
        json.encode({ output_text = "<think>only reasoning</think>" })
      )
      assert.is_nil(text)
      assert.are.equal(gettext("API response contained no answer text."), err)

      text, err = responses.parseReply(
        200,
        json.encode({
          output = {
            {
              type = "message",
              content = {
                { type = "output_text", text = "<think>only reasoning</think>" },
              },
            },
          },
        })
      )
      assert.is_nil(text)
      assert.are.equal(gettext("API response contained no answer text."), err)

      local models, m_err = responses.parseModels(
        200,
        json.encode({ data = { { id = "gpt-5" }, { id = "gpt-4.1" } } })
      )
      assert.is_nil(m_err)
      assert.are.same({ "gpt-4.1", "gpt-5" }, models)
    end)
  end)

  describe("anthropic protocol", function()
    local provider = {
      protocol = "anthropic",
      base_url = "https://api.anthropic.com/v1",
      api_key = "sk-ant",
      model = "claude-sonnet-4-5",
    }

    it("builds requests with x-api-key, version header, pagination, and omits empty keys", function()
      local req = anthropic.buildRequest(provider, {
        { role = "system", content = "Concise prose." },
        { role = "user", content = "Hello" },
      })
      assert.are.equal("https://api.anthropic.com/v1/messages", req.url)
      assert.are.equal("sk-ant", req.headers["x-api-key"])
      assert.are.equal("2023-06-01", req.headers["anthropic-version"])
      local body = json.decode(req.body)
      assert.are.equal("Concise prose.", body.system)
      assert.are.equal(2048, body.max_tokens)
      assert.are.equal(1, #body.messages)

      local local_req = anthropic.buildRequest({
        base_url = "http://localhost:8080/v1",
        api_key = "",
        model = "claude-sonnet-4-5",
      }, { { role = "user", content = "Hello" } })
      assert.is_nil(local_req.headers["x-api-key"])

      local models_req = anthropic.buildModelsRequest(provider)
      assert.are.equal(
        "https://api.anthropic.com/v1/models?limit=1000",
        models_req.url
      )
    end)

    it("parses text blocks while skipping thinking blocks, errors, and models", function()
      local text, err = anthropic.parseReply(
        200,
        json.encode({
          content = {
            { type = "thinking", thinking = "internal" },
            { type = "text", text = "First. " },
            { type = "text", text = "Second." },
          },
        })
      )
      assert.is_nil(err)
      assert.are.equal("First. Second.", text)

      text, err = anthropic.parseReply(
        400,
        json.encode({ error = { message = "Bad request" } })
      )
      assert.is_nil(text)
      assert.are.equal("[400] Bad request", err)

      text, err = anthropic.parseReply(
        200,
        json.encode({
          content = {
            { type = "text", text = "<think>only reasoning</think>" },
          },
        })
      )
      assert.is_nil(text)
      assert.are.equal(gettext("API response contained no answer text."), err)

      local models, m_err = anthropic.parseModels(
        200,
        json.encode({ data = { { id = "claude-sonnet-4-5" } } })
      )
      assert.is_nil(m_err)
      assert.are.same({ "claude-sonnet-4-5" }, models)
    end)
  end)

  describe("gemini protocol", function()
    it("builds generateContent and paginated models requests from normalized full endpoint URLs", function()
      local provider = assert(
        Settings.resolveProvider(
          assert(Settings.validateProvider({
            name = "Gemini",
            protocol = "gemini",
            base_url = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent",
            model = "gemini-2.5-flash",
          })),
          "AIza-test"
        )
      )
      local req = gemini.buildRequest(provider, {
        { role = "system", content = "Stay concise." },
        { role = "user", content = "Q1" },
        { role = "assistant", content = "A1" },
      })
      assert.are.equal(
        "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent",
        req.url
      )
      assert.are.equal("AIza-test", req.headers["x-goog-api-key"])
      local body = json.decode(req.body)
      assert.are.equal("Stay concise.", body.system_instruction.parts[1].text)
      assert.are.equal("user", body.contents[1].role)
      assert.are.equal("model", body.contents[2].role)

      local local_req = gemini.buildRequest({
        base_url = "http://localhost:8080/v1beta/models",
        api_key = "",
        model = "gemini-2.5-flash",
      }, { { role = "user", content = "Q1" } })
      assert.is_nil(local_req.headers["x-goog-api-key"])

      local models_req = gemini.buildModelsRequest(provider)
      assert.are.equal(
        "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000",
        models_req.url
      )
    end)

    it("parses non-thought parts, errors, and generateContent models", function()
      local text, err = gemini.parseReply(
        200,
        json.encode({
          candidates = {
            {
              content = {
                parts = {
                  { text = "thinking...", thought = true },
                  { text = "Visible answer." },
                },
              },
            },
          },
        })
      )
      assert.is_nil(err)
      assert.are.equal("Visible answer.", text)

      text, err = gemini.parseReply(
        403,
        json.encode({ error = { message = "API key invalid" } })
      )
      assert.is_nil(text)
      assert.are.equal("[403] API key invalid", err)

      text, err = gemini.parseReply(
        200,
        json.encode({
          candidates = {
            {
              content = {
                parts = {
                  { text = "<think>only reasoning</think>" },
                },
              },
            },
          },
        })
      )
      assert.is_nil(text)
      assert.are.equal(gettext("API response contained no answer text."), err)

      local models, m_err = gemini.parseModels(
        200,
        json.encode({
          models = {
            {
              name = "models/embedding-001",
              supportedGenerationMethods = { "embedContent" },
            },
            {
              name = "models/gemini-2.5-pro",
              supportedGenerationMethods = { "generateContent" },
            },
            {
              name = "models/gemini-2.5-flash",
              supportedGenerationMethods = { "generateContent", "countTokens" },
            },
          },
        })
      )
      assert.is_nil(m_err)
      assert.are.same({ "gemini-2.5-flash", "gemini-2.5-pro" }, models)

      models, m_err = gemini.parseModels(
        403,
        json.encode({ error = { message = "Forbidden" } })
      )
      assert.is_nil(models)
      assert.are.equal("[403] Forbidden", m_err)

      models, m_err = gemini.parseModels(200, "not json")
      assert.is_nil(models)
      assert.are.equal(gettext("Failed to parse model list."), m_err)

      models, m_err = gemini.parseModels(
        200,
        json.encode({
          models = {
            {
              name = "models/embedding-001",
              supportedGenerationMethods = { "embedContent" },
            },
          },
        })
      )
      assert.is_nil(models)
      assert.are.equal(gettext("No models returned by provider."), m_err)
    end)
  end)

  describe("schema boundary hardening", function()
    it("filters malformed entries and rejects non-array model containers", function()
      local models, err = openai.parseModels(
        200,
        '{"data":[null,123,{"id":""},{"id":"gpt-4.1","owned_by":"openai","future":true}]}'
      )
      assert.is_nil(err)
      assert.are.same({ "gpt-4.1" }, models)

      models, err = openai.parseModels(200, '{"data":{"not_an_array":true}}')
      assert.is_nil(models)
      assert.are.equal(gettext("Failed to parse model list."), err)

      models, err = gemini.parseModels(
        200,
        '{"models":[null,123,{"name":"models/no-methods"},{"name":"models/gemini-2.5-flash","supportedGenerationMethods":["generateContent"],"future_flag":1}]}'
      )
      assert.is_nil(err)
      assert.are.same({ "gemini-2.5-flash" }, models)

      models, err = gemini.parseModels(200, '{"models":{"bad":1}}')
      assert.is_nil(models)
      assert.are.equal(gettext("Failed to parse model list."), err)
    end)

    it("rejects non-table JSON replies and salvages valid reply blocks", function()
      for _, proto in ipairs({ openai, responses, anthropic, gemini }) do
        for _, bad in ipairs({ "null", "123", '"hello"', "true" }) do
          local text, err = proto.parseReply(200, bad)
          assert.is_nil(text)
          assert.are.equal(gettext("Failed to parse API response."), err)
        end
      end

      local text, err = anthropic.parseReply(
        200,
        '{"content":[null,{"type":"thinking","thinking":"ok"},{"type":"text","text":"Recovered answer.","future":1}]}'
      )
      assert.is_nil(err)
      assert.are.equal("Recovered answer.", text)

      text, err = responses.parseReply(
        200,
        '{"output":[null,{"type":"message","content":[{"type":"bad"},{"type":"output_text","text":"First"},{"type":"text","text":"Second"}]}]}'
      )
      assert.is_nil(err)
      assert.are.equal("First\n\nSecond", text)

      text, err = gemini.parseReply(
        200,
        '{"candidates":[{"content":{"parts":[null,{"text":"Hidden","thought":true},{"text":"Shown"}]}}]}'
      )
      assert.is_nil(err)
      assert.are.equal("Shown", text)
    end)
  end)
end)
