describe("assistant.koplugin conversation", function()
  local Conversation, T, gettext

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    Conversation = require("plugins/assistant.koplugin/conversation")
    T = require("ffi/util").template
    gettext = require("gettext")
  end)

  teardown(function()
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))
  end)

  it(
    "builds highlight and book context messages without mutating turns until exchange commits",
    function()
      local mode_ok, mode_err = pcall(function()
        Conversation:new({ mode = "invalid", system_prompt = "ok" })
      end)
      assert.is_false(mode_ok)
      assert.is_truthy(
        mode_err:find("conversation mode must be highlight, book, or general", 1, true)
      )
      assert.has_error(function()
        Conversation:new({ mode = "book", system_prompt = "" })
      end)

      local conv = Conversation:new({
        mode = "highlight",
        system_prompt = "Be concise.",
        title = "Dune",
        authors = "Frank Herbert",
        language = "  en  ",
        chapters = { "  Book I ", "   ", "Part 2", "Chapter 3  " },
        highlighted_text = "Fear is the mind-killer.",
      })
      assert.is_false(conv:hasAnswer())

      local msgs = conv:buildMessages("Explain this.")
      assert.are.equal(2, #msgs)
      assert.are.equal("system", msgs[1].role)
      local lang_pos = msgs[1].content:find("Language: en", 1, true)
      local chap_pos =
        msgs[1].content:find("Chapter: Book I > Part 2 > Chapter 3", 1, true)
      local passage_pos =
        msgs[1].content:find("Highlighted passage:\nFear is the mind-killer.", 1, true)
      assert.is_truthy(msgs[1].content:find('Book: "Dune" by Frank Herbert', 1, true))
      assert.is_truthy(lang_pos)
      assert.is_truthy(chap_pos)
      assert.is_truthy(passage_pos)
      assert.is_true(lang_pos < chap_pos and chap_pos < passage_pos)
      assert.are.equal("user", msgs[2].role)
      assert.are.equal("Explain this.", msgs[2].content)
      -- Failed/pending calls must not leave uncommitted turns behind.
      assert.are.equal(0, #conv.turns)

      local single_chapter_conv = Conversation:new({
        mode = "highlight",
        system_prompt = "Be concise.",
        chapters = { "Prologue" },
      })
      assert.are.equal("Chapter: Prologue", single_chapter_conv:buildContextText())

      local blank_chapter_conv = Conversation:new({
        mode = "highlight",
        system_prompt = "Be concise.",
        title = "Dune",
        chapters = { "   ", "" },
      })
      assert.are.equal('Book: "Dune"', blank_chapter_conv:buildContextText())
      assert.is_nil(blank_chapter_conv:buildContextText():find("Chapter:", 1, true))

      conv:addExchange("Explain this.", "It is the Bene Gesserit litany.", "Explain")
      assert.is_true(conv:hasAnswer())

      local follow_up = conv:buildMessages("Who says it?")
      assert.are.equal(4, #follow_up)
      assert.are.equal("user", follow_up[2].role)
      assert.are.equal("Explain this.", follow_up[2].content)
      assert.are.equal("assistant", follow_up[3].role)
      assert.are.equal("It is the Bene Gesserit litany.", follow_up[3].content)
      assert.are.equal("user", follow_up[4].role)
      assert.are.equal("Who says it?", follow_up[4].content)

      local book_conv = Conversation:new({
        mode = "book",
        system_prompt = "Be concise.",
        title = "Solaris",
        language = "   ",
        highlighted_text = "ignored in book mode",
      })
      local book_ctx = book_conv:buildContextText()
      assert.are.equal('Book: "Solaris"', book_ctx)
      assert.is_nil(book_ctx:find("Language:", 1, true))
      assert.is_nil(book_ctx:find("Chapter:", 1, true))
      assert.is_nil(book_ctx:find("ignored", 1, true))

      local chapter_book_conv = Conversation:new({
        mode = "book",
        system_prompt = "Be concise.",
        title = "Solaris",
        language = "pl",
        chapters = { "  Book One ", "Part II  " },
        highlighted_text = "ignored in book mode",
      })
      assert.are.equal(
        'Book: "Solaris"\n\nLanguage: pl\n\nChapter: Book One > Part II',
        chapter_book_conv:buildContextText()
      )

      local general_conv = Conversation:new({
        mode = "general",
        system_prompt = "Be concise.",
        highlighted_text = "ignored in general mode",
      })
      assert.are.equal("", general_conv:buildContextText())
      assert.are.same({
        { role = "system", content = "Be concise." },
        { role = "user", content = "What is E Ink?" },
      }, general_conv:buildMessages("What is E Ink?"))
      assert.are.equal("", general_conv:renderHtml())
      assert.is_nil(general_conv:renderHtml():find('class="context"', 1, true))
      assert.is_nil(general_conv:renderHtml():find("<blockquote>", 1, true))
      general_conv:addExchange("What is E Ink?", "Electronic paper.")
      local general_html = general_conv:renderHtml()
      assert.is_nil(general_html:find('class="context"', 1, true))
      assert.is_nil(general_html:find("<blockquote>", 1, true))
      assert.is_truthy(general_html:find("What is E Ink?", 1, true))
      assert.is_truthy(general_html:find("Electronic paper.", 1, true))
    end
  )

  it(
    "renders escaped context, authors, typed/pending questions, proxy HTML errors, and Markdown replies",
    function()
      local conv = Conversation:new({
        mode = "highlight",
        system_prompt = "Be concise.",
        title = "A <B> & C",
        authors = "Jane <Doe> & Co",
        highlighted_text = "Line 1\n<tag>",
      })

      local initial = conv:renderHtml()
      assert.is_truthy(initial:find("A &lt;B&gt; &amp; C", 1, true))
      assert.is_truthy(initial:find("Jane &lt;Doe&gt; &amp; Co", 1, true))
      assert.is_truthy(initial:find("Line 1<br/>&lt;tag&gt;", 1, true))
      assert.is_nil(initial:find('class="hint"', 1, true))
      assert.is_nil(
        initial:find(gettext("Choose a quick prompt below or tap Ask…"), 1, true)
      )

      local thinking = conv:renderHtml({
        label = "Explain <1> & 2",
        status = gettext("Thinking…") .. " <wait> &",
      })
      assert.is_truthy(thinking:find("Explain &lt;1&gt; &amp; 2", 1, true))
      assert.is_truthy(
        thinking:find(gettext("Thinking…") .. " &lt;wait&gt; &amp;", 1, true)
      )
      assert.is_nil(thinking:find('class="hint"', 1, true))

      local proxy_err = "[502] <html>502 Bad Gateway &amp;</html>"
      local errored = conv:renderHtml({
        label = "Explain",
        error = proxy_err,
      })
      assert.is_truthy(
        errored:find(
          T(
            gettext("Error: %1"),
            "[502] &lt;html&gt;502 Bad Gateway &amp;amp;&lt;&#47;html&gt;"
          ),
          1,
          true
        )
      )
      assert.is_nil(errored:find('class="hint"', 1, true))

      local errored_with_hint = conv:renderHtml({
        label = "What does <this> mean?",
        error = "[429] Rate limited",
        hint = T(
          gettext("You can tap %1 again to resend the request."),
          gettext("Ask…")
        ) .. " <retry> &",
      })
      assert.is_truthy(errored_with_hint:find('class="hint"', 1, true))
      assert.is_truthy(
        errored_with_hint:find(
          T(
            gettext("You can tap %1 again to resend the request."),
            gettext("Ask…")
          ) .. " &lt;retry&gt; &amp;",
          1,
          true
        )
      )

      conv:addExchange("Why <x> & y?", "This has **bold** text.")
      local answered = conv:renderHtml()
      assert.is_truthy(answered:find("Why &lt;x&gt; &amp; y?", 1, true))
      assert.is_truthy(answered:find("<strong>bold</strong>", 1, true))
    end
  )
end)
