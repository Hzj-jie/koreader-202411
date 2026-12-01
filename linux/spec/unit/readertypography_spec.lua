describe("ReaderTypography module", function()
  local ReaderTypography, DocumentRegistry, ReaderUI, Screen, UIManager

  setup(function()
    require("commonrequire")
    ReaderTypography = require("apps/reader/modules/readertypography")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
    UIManager = require("ui/uimanager")
  end)

  it(
    "should initialize ReaderTypography class and fix language tags",
    function()
      assert.is_table(ReaderTypography)
      assert.is_nil(ReaderTypography:fixLangTag(""))
      assert.is_nil(ReaderTypography:fixLangTag(nil))
      assert.are.equal("en-US", ReaderTypography:fixLangTag("en-US"))
      assert.are.equal("en-US", ReaderTypography:fixLangTag("eng"))
      assert.are.equal("fr", ReaderTypography:fixLangTag("fre"))
      assert.are.equal("zh-CN", ReaderTypography:fixLangTag("zh-Hans"))
      assert.are.equal("custom-xyz", ReaderTypography:fixLangTag("custom-xyz"))
    end
  )

  it(
    "should handle typography settings, menu, and floating punctuation",
    function()
      local sample_epub = "spec/front/unit/data/leaves.epub"
      local orig_show = UIManager.show
      local orig_fp = G_reader_settings:read("floating_punctuation")
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      local fp_spy = spy.on(readerui.document, "setFloatingPunctuation")
      finally(function()
        fp_spy:revert()
        UIManager.show = orig_show
        G_reader_settings:save("floating_punctuation", orig_fp)
        readerui:onExit()
        readerui:onClose()
      end)

      local typo = readerui.typography
      assert.is_table(typo)

      local menu_items = {}
      typo:addToMainMenu(menu_items)
      assert.is_table(menu_items.typography)
      assert.is_string(menu_items.typography.text_func())

      -- Floating punctuation toggles
      typo:onToggleFloatingPunctuation(true)
      assert.spy(fp_spy).was_called_with(match.ref(readerui.document), 1)
      typo:onToggleFloatingPunctuation(false)
      assert.spy(fp_spy).was_called_with(match.ref(readerui.document), 0)
      typo:onToggleFloatingPunctuation(1)
      assert.spy(fp_spy).was_called(3)

      -- Make default floating punctuation
      local shown_widget
      UIManager.show = function(self, w)
        shown_widget = w
      end

      typo:makeDefaultFloatingPunctuation()
      assert.is_not_nil(shown_widget)
      shown_widget.choice1_callback()
      assert.is_false(G_reader_settings:read("floating_punctuation"))
      shown_widget.choice2_callback()
      assert.is_true(G_reader_settings:read("floating_punctuation"))

      -- Default hyph dict language
      local hyph_lang = typo:getCurrentDefaultHyphDictLanguage()
      assert.is_string(hyph_lang)

      -- Settings persistence
      typo:onSaveSettings()
      typo:onReadSettings(readerui.doc_settings)
    end
  )

  it(
    "should exercise all menu items, submenus, and dialog callbacks",
    function()
      local sample_epub = "spec/front/unit/data/leaves.epub"
      local setting_keys = {
        "text_lang_default",
        "text_lang_fallback",
        "text_lang_embedded_langs",
        "hyphenation",
        "hyph_left_hyphen_min",
        "hyph_right_hyphen_min",
        "hyph_trust_soft_hyphens",
        "hyph_force_algorithmic",
        "hyph_soft_hyphens_only",
      }
      local orig_settings = {}
      for _, key in ipairs(setting_keys) do
        orig_settings[key] = G_reader_settings:read(key)
      end
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      finally(function()
        while #UIManager._window_stack > 0 do
          local top = UIManager._window_stack[#UIManager._window_stack].widget
          if top and top ~= readerui then
            UIManager:close(top)
          else
            break
          end
        end
        for _, key in ipairs(setting_keys) do
          G_reader_settings:save(key, orig_settings[key])
        end
        readerui:onExit()
        readerui:onClose()
      end)

      local typo = readerui.typography
      local update_calls = 0
      local dummy_menu = {
        updateItems = function()
          update_calls = update_calls + 1
        end,
      }
      local callback_count = 0
      local hold_count = 0
      local dialog_count = 0

      local function walkMenu(items)
        for _, item in ipairs(items) do
          if item.text_func then
            local label = item.text_func()
            assert.is_string(label)
            assert.is_true(#label > 0)
          end
          if item.checked_func then
            local checked = item.checked_func()
            assert.is_true(checked == nil or type(checked) == "boolean")
          end
          if item.enabled_func then
            assert.is_boolean(item.enabled_func())
          end
          if item.callback then
            callback_count = callback_count + 1
            item.callback(dummy_menu)
            while #UIManager._window_stack > 0 do
              local top =
                UIManager._window_stack[#UIManager._window_stack].widget
              if top and top ~= readerui then
                dialog_count = dialog_count + 1
                if top.callback then
                  top.callback(3, 4)
                end
                UIManager:close(top)
              else
                break
              end
            end
          end
          if item.hold_callback then
            hold_count = hold_count + 1
            item.hold_callback(dummy_menu)
            while #UIManager._window_stack > 0 do
              local top =
                UIManager._window_stack[#UIManager._window_stack].widget
              if top and top ~= readerui then
                dialog_count = dialog_count + 1
                if top.choice1_text_func then
                  assert.is_string(top.choice1_text_func())
                end
                if top.choice2_text_func then
                  assert.is_string(top.choice2_text_func())
                end
                if top.choice1_callback then
                  top.choice1_callback()
                end
                if top.choice2_callback then
                  top.choice2_callback()
                end
                UIManager:close(top)
              else
                break
              end
            end
          end
          if item.sub_item_table then
            walkMenu(item.sub_item_table)
          end
        end
      end

      walkMenu(typo.menu_table)

      assert.is_true(callback_count >= 10)
      assert.is_true(hold_count >= 5)
      assert.is_true(dialog_count >= 5)
      assert.is_true(update_calls >= 1)
      assert.are.equal(3, G_reader_settings:read("hyph_left_hyphen_min"))
      assert.are.equal(4, G_reader_settings:read("hyph_right_hyphen_min"))
    end
  )

  it(
    "should exercise onReadSettings migration and fallback branches",
    function()
      local sample_epub = "spec/front/unit/data/leaves.epub"
      local orig_default = G_reader_settings:read("text_lang_default")
      local orig_fallback = G_reader_settings:read("text_lang_fallback")
      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      finally(function()
        while #UIManager._window_stack > 0 do
          local top = UIManager._window_stack[#UIManager._window_stack].widget
          if top and top ~= readerui then
            UIManager:close(top)
          else
            break
          end
        end
        G_reader_settings:save("text_lang_default", orig_default)
        G_reader_settings:save("text_lang_fallback", orig_fallback)
        readerui:onExit()
        readerui:onClose()
      end)

      local typo = readerui.typography

      -- Test hyph_alg migrations
      local dummy_config = {
        _data = {
          hyph_alg = "@none",
        },
        has = function(self, k)
          return self._data[k] ~= nil
        end,
        hasNot = function(self, k)
          return self._data[k] == nil
        end,
        read = function(self, k)
          return self._data[k]
        end,
        save = function(self, k, v)
          self._data[k] = v
        end,
        makeFalse = function(self, k)
          self._data[k] = false
        end,
        makeTrue = function(self, k)
          self._data[k] = true
        end,
        isTrue = function(self, k)
          return self._data[k] == true
        end,
        nilOrTrue = function(self, k)
          return self._data[k] ~= false
        end,
      }
      typo:onReadSettings(dummy_config)
      assert.are.equal("en", dummy_config:read("text_lang"))

      dummy_config._data = { hyph_alg = "@softhyphens" }
      typo:onReadSettings(dummy_config)
      assert.is_true(dummy_config:read("hyph_soft_hyphens_only"))

      dummy_config._data = { hyph_alg = "@algorithm" }
      typo:onReadSettings(dummy_config)
      assert.is_true(dummy_config:read("hyph_force_algorithmic"))

      -- Test text_lang_default and text_lang_fallback
      dummy_config._data = {}
      G_reader_settings:save("text_lang_default", "fr")
      typo:onReadSettings(dummy_config)
      assert.are.equal("fr", typo.text_lang_tag)
      G_reader_settings:delete("text_lang_default")

      dummy_config._data = {}
      G_reader_settings:save("text_lang_fallback", "de")
      typo:onReadSettings(dummy_config)
      assert.are.equal("de", typo.text_lang_tag)
      G_reader_settings:delete("text_lang_fallback")

      -- Test onPreRenderDocument branches
      typo.allow_doc_lang_tag_override = true
      typo:onPreRenderDocument(dummy_config)
      assert.are.equal("en-US", typo.book_lang_tag)
      assert.are.equal("en-US", typo.text_lang_tag)

      typo.allow_doc_lang_tag_override = false
      typo.text_lang_tag = "de"
      typo:onPreRenderDocument(dummy_config)
      assert.are.equal("de", typo.text_lang_tag)

      typo.allow_doc_lang_tag_override = true
      typo.text_lang_tag = "fr"
      typo:onPreRenderDocument(dummy_config)
      assert.are.equal("en-US", typo.text_lang_tag)

      -- Test book language menu item callback in language_submenu
      assert.is_table(typo.language_submenu[1])
      assert.is_function(typo.language_submenu[1].callback)
      typo.text_lang_tag = "fr"
      typo.language_submenu[1].callback()
      assert.are.equal("en-US", typo.text_lang_tag)
    end
  )
end)
