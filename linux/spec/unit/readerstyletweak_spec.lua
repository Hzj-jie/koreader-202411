describe("ReaderStyleTweak module", function()
  local ReaderStyleTweak, DocumentRegistry, ReaderUI, Screen

  setup(function()
    require("commonrequire")
    package.unloadAll()
    require("document/canvascontext"):init(require("device"))

    ReaderStyleTweak = require("apps/reader/modules/readerstyletweak")
    DocumentRegistry = require("document/documentregistry")
    ReaderUI = require("apps/reader/readerui")
    Screen = require("device").screen
  end)

  it("should initialize ReaderStyleTweak class", function()
    assert.is_table(ReaderStyleTweak)
  end)

  describe("Settings & Tweak Operations", function()
    it(
      "should persist global style tweaks when modified from defaults",
      function()
        local CssTweaks = require("ui/data/css_tweaks")
        local LuaSettings = require("luasettings")
        local util = require("util")
        local old_settings = _G.G_reader_settings
        local tmp_base = os.tmpname()
        os.remove(tmp_base)
        local tmp_settings_path = tmp_base .. "_reader_settings.lua"
        finally(function()
          _G.G_reader_settings = old_settings
          os.remove(tmp_settings_path)
        end)
        local dummy_settings = LuaSettings:open(tmp_settings_path)
        dummy_settings:delete("style_tweaks")
        _G.G_reader_settings = dummy_settings

        local default_copy =
          util.tableDeepCopy(CssTweaks.DEFAULT_GLOBAL_STYLE_TWEAKS)

        local mock_ui = {
          document = {
            info = { has_crengine = true },
            setStyleTweaks = function() end,
          },
          menu = { registerToMainMenu = function() end },
          doc_settings = {
            readTableRef = function()
              return {}
            end,
            readTable = function()
              return {}
            end,
            read = function() end,
            nilOrTrue = function()
              return true
            end,
            save = function() end,
            delete = function() end,
          },
        }
        local tweak = ReaderStyleTweak:new({ ui = mock_ui })
        tweak:onReadSettings(mock_ui.doc_settings)

        tweak.global_tweaks["tweak_custom_test"] = true
        tweak:onSaveSettings()

        local saved = _G.G_reader_settings:readTable("style_tweaks")

        assert.is_not_nil(saved)
        assert.is_true(saved["tweak_custom_test"])
        assert.is_nil(
          CssTweaks.DEFAULT_GLOBAL_STYLE_TWEAKS["tweak_custom_test"]
        )
        assert.are.same(default_copy, CssTweaks.DEFAULT_GLOBAL_STYLE_TWEAKS)
      end
    )

    it("should handle reading and saving style tweak settings", function()
      local mock_ui = {
        document = {
          info = { has_crengine = true },
          setStyleTweaks = function() end,
        },
        menu = { registerToMainMenu = function() end },
        doc_settings = {
          readTableRef = function()
            return {}
          end,
          readTable = function()
            return {}
          end,
          read = function() end,
          nilOrTrue = function()
            return true
          end,
          save = function() end,
          delete = function() end,
        },
      }
      local tweak = ReaderStyleTweak:new({ ui = mock_ui })
      tweak:onReadSettings(mock_ui.doc_settings)
      tweak:onSaveSettings()
    end)

    it("should check tweak active status and rebuild CSS", function()
      local mock_ui = {
        document = {
          info = { has_crengine = true },
          setStyleTweaks = function() end,
        },
        menu = { registerToMainMenu = function() end },
        doc_settings = {
          readTableRef = function()
            return {}
          end,
          readTable = function()
            return {}
          end,
          read = function() end,
          nilOrTrue = function()
            return true
          end,
          save = function() end,
          delete = function() end,
        },
      }
      local tweak = ReaderStyleTweak:new({ ui = mock_ui })
      tweak:onReadSettings(mock_ui.doc_settings)

      assert.is_false(tweak:isTweakEnabled("dummy_tweak"))
      local enabled_count = tweak:nbTweaksEnabled({})
      assert.are.equal(0, enabled_count)

      local css = tweak:getCssText()
      assert.is_string(css)

      tweak:updateCssText(false)
      tweak:onToggleStyleTweak("test_tweak", {}, true)
    end)

    it(
      "should resolve conflicts correctly when enabling and making default",
      function()
        local mock_ui = {
          document = {
            info = { has_crengine = true },
            setStyleTweaks = function() end,
          },
          menu = { registerToMainMenu = function() end },
          doc_settings = {
            readTableRef = function()
              return {}
            end,
            readTable = function()
              return {}
            end,
            read = function() end,
            nilOrTrue = function()
              return true
            end,
            save = function() end,
            delete = function() end,
          },
        }
        local tweak = ReaderStyleTweak:new({ ui = mock_ui })
        tweak:onReadSettings(mock_ui.doc_settings)

        tweak.doc_tweaks = { tweak_a = true, tweak_b = true }
        tweak.global_tweaks = { tweak_c = true }

        -- Conflict as string
        tweak:resolveConflictsBeforeEnabling("tweak_x", "tweak_a")
        assert.is_nil(tweak.doc_tweaks.tweak_a)
        assert.is_true(tweak.doc_tweaks.tweak_b)

        -- Conflict as table
        tweak:resolveConflictsBeforeEnabling(
          "tweak_y",
          { "tweak_b", "tweak_c" }
        )
        assert.is_nil(tweak.doc_tweaks.tweak_b)
        assert.is_false(tweak.doc_tweaks.tweak_c)

        -- Conflict as function
        tweak.doc_tweaks = { tweak_1 = true, tweak_2 = true }
        tweak:resolveConflictsBeforeEnabling("tweak_z", function(id)
          return id == "tweak_1"
        end)
        assert.is_nil(tweak.doc_tweaks.tweak_1)
        assert.is_true(tweak.doc_tweaks.tweak_2)

        -- Making default conflict resolution
        tweak.global_tweaks = { tweak_m = true, tweak_n = true }
        tweak.doc_tweaks = { tweak_m = true, tweak_n = false }
        tweak:resolveConflictsBeforeMakingDefault("tweak_new", { "tweak_m" })
        assert.is_nil(tweak.global_tweaks.tweak_m)
        assert.is_true(tweak.global_tweaks.tweak_n)
        assert.is_nil(tweak.doc_tweaks.tweak_m)
      end
    )

    it(
      "should handle onToggleStyleTweak with local and global settings",
      function()
        local mock_ui = {
          document = {
            info = { has_crengine = true },
            setStyleTweaks = function() end,
          },
          menu = { registerToMainMenu = function() end },
          doc_settings = {
            readTableRef = function()
              return {}
            end,
            readTable = function()
              return {}
            end,
            read = function() end,
            nilOrTrue = function()
              return true
            end,
            save = function() end,
            delete = function() end,
          },
        }
        local tweak = ReaderStyleTweak:new({ ui = mock_ui })
        tweak:onReadSettings(mock_ui.doc_settings)

        -- Toggle doc tweak on
        tweak:onToggleStyleTweak("tweak_1", nil, true)
        assert.is_true(tweak.doc_tweaks.tweak_1)

        -- Toggle doc tweak off
        tweak:onToggleStyleTweak("tweak_1", nil, true)
        assert.is_nil(tweak.doc_tweaks.tweak_1)

        -- Global default enabled, toggle doc tweak off overrides to false
        tweak.global_tweaks.tweak_1 = true
        tweak:onToggleStyleTweak("tweak_1", nil, true)
        assert.is_false(tweak.doc_tweaks.tweak_1)

        -- Toggling again sets it to true
        tweak:onToggleStyleTweak("tweak_1", nil, true)
        assert.is_true(tweak.doc_tweaks.tweak_1)
      end
    )

    it(
      "should handle TweakInfoWidget interactions via menu hold callback",
      function()
        local mock_ui = {
          document = {
            info = { has_crengine = true },
            setStyleTweaks = function() end,
          },
          menu = { registerToMainMenu = function() end },
          doc_settings = {
            readTableRef = function()
              return {}
            end,
            readTable = function()
              return {}
            end,
            read = function() end,
            nilOrTrue = function()
              return true
            end,
            save = function() end,
            delete = function() end,
          },
        }
        local tweak = ReaderStyleTweak:new({ ui = mock_ui })
        tweak:onReadSettings(mock_ui.doc_settings)

        local shown_widget
        local UIManager = require("ui/uimanager")
        local orig_show = UIManager.show
        finally(function()
          UIManager.show = orig_show
        end)
        UIManager.show = function(self, w)
          shown_widget = w
        end

        local function findTweakItem(menu_table)
          for _, item in ipairs(menu_table) do
            if item.tweak_id and item.hold_callback then
              return item
            elseif item.sub_item_table then
              local found = findTweakItem(item.sub_item_table)
              if found then
                return found
              end
            end
          end
        end

        local tweak_item = findTweakItem(tweak.tweaks_table)
        assert.is_not_nil(tweak_item)

        tweak_item.hold_callback({})
        assert.is_not_nil(shown_widget)

        local info_widget = shown_widget
        local Blitbuffer = require("ffi/blitbuffer")
        local bb = Blitbuffer.new(800, 600)
        info_widget:paintTo(bb, 0, 0)
        info_widget:registerKeyEvents()
        assert.is_nil(info_widget.onShow)
        assert.is_nil(info_widget.onClose)

        -- Tap inside CSS box
        local Geom = require("ui/geometry")
        local inside_pos = Geom:new({
          x = info_widget.css_frame.dimen.x + 5,
          y = info_widget.css_frame.dimen.y + 5,
        })
        local handled = info_widget:onTap(nil, { pos = inside_pos })
        assert.is_true(handled)

        -- Tap outside
        local outside_pos = Geom:new({
          x = info_widget.movable.dimen.x - 50,
          y = info_widget.movable.dimen.y - 50,
        })
        local handled_out = info_widget:onTap(nil, { pos = outside_pos })
        assert.is_true(handled_out)
      end
    )
  end)

  describe("Menu & Dispatcher Integration", function()
    it("should populate main menu items and sub items", function()
      local mock_ui = {
        document = {
          info = { has_crengine = true },
          setStyleTweaks = function() end,
        },
        menu = { registerToMainMenu = function() end },
        doc_settings = {
          readTableRef = function()
            return {}
          end,
          readTable = function()
            return {}
          end,
          read = function() end,
          nilOrTrue = function()
            return true
          end,
          save = function() end,
          delete = function() end,
        },
      }
      local tweak = ReaderStyleTweak:new({
        ui = mock_ui,
      })
      tweak:onReadSettings(mock_ui.doc_settings)

      local menu_items = {}
      tweak:addToMainMenu(menu_items)
      assert.is_table(menu_items.style_tweaks)
      assert.is_string(menu_items.style_tweaks.text_func())

      local sub_table = menu_items.style_tweaks.sub_item_table
      assert.is_table(sub_table)
    end)

    it("should register dispatcher actions", function()
      local mock_ui = {
        document = {
          info = { has_crengine = true },
          setStyleTweaks = function() end,
        },
        menu = { registerToMainMenu = function() end },
        doc_settings = {
          readTableRef = function()
            return {}
          end,
          readTable = function()
            return {}
          end,
          read = function() end,
          nilOrTrue = function()
            return true
          end,
          save = function() end,
          delete = function() end,
        },
      }
      local tweak = ReaderStyleTweak:new({
        ui = mock_ui,
      })
      tweak:onReadSettings(mock_ui.doc_settings)

      local Dispatcher = require("dispatcher")
      local reg_stub = stub(Dispatcher, "registerAction")
      finally(function()
        reg_stub:revert()
      end)
      tweak.tweaks_in_dispatcher = { my_tweak = "My Tweak" }
      tweak:onDispatcherRegisterActions()
      assert.stub(reg_stub).was_called(1)
      assert.stub(reg_stub).was_called_with(
        match.ref(Dispatcher),
        ReaderStyleTweak.dispatcher_prefix .. "my_tweak",
        match.is_table()
      )
    end)

    it("should exercise user styletweaks directory processing", function()
      local DataStorage = require("datastorage")
      local lfs = require("libs/libkoreader-lfs")
      local user_dir = DataStorage:getDataDir() .. "/styletweaks"
      local test_subdir = user_dir .. "/test_group"
      lfs.mkdir(user_dir)
      lfs.mkdir(test_subdir)
      local f1 = io.open(user_dir .. "/custom1.css", "w")
      if f1 then
        f1:write("p { margin: 0; }")
        f1:close()
      end
      local f2 = io.open(test_subdir .. "/custom2.css", "w")
      if f2 then
        f2:write("div { padding: 0; }")
        f2:close()
      end

      local mock_ui = {
        document = {
          info = { has_crengine = true },
          setStyleTweaks = function() end,
        },
        menu = { registerToMainMenu = function() end },
        doc_settings = {
          readTableRef = function()
            return {}
          end,
          readTable = function()
            return {}
          end,
          read = function() end,
          nilOrTrue = function()
            return true
          end,
          save = function() end,
          delete = function() end,
        },
      }
      local tweak = ReaderStyleTweak:new({ ui = mock_ui })
      tweak:onReadSettings(mock_ui.doc_settings)

      assert.is_table(tweak.tweaks_by_id["custom1.css"])
      assert.is_table(tweak.tweaks_by_id["custom2.css"])

      -- Toggle user tweaks and get CSS
      tweak:onToggleStyleTweak(
        "custom1.css",
        tweak.tweaks_by_id["custom1.css"],
        true
      )
      tweak:updateCssText(false)
      assert.is_string(tweak:getCssText())

      -- Cleanup
      os.remove(user_dir .. "/custom1.css")
      os.remove(test_subdir .. "/custom2.css")
      lfs.rmdir(test_subdir)
    end)

    local UIManager = require("ui/uimanager")

    after_each(function()
      while #UIManager._window_stack > 0 do
        local top = UIManager._window_stack[#UIManager._window_stack].widget
        if top then
          UIManager:close(top)
        else
          table.remove(UIManager._window_stack, #UIManager._window_stack)
        end
      end
    end)

    local function createMockStyleTweak()
      local mock_ui = {
        document = {
          info = { has_crengine = true },
          setStyleTweaks = function() end,
        },
        menu = { registerToMainMenu = function() end },
        doc_settings = {
          readTableRef = function()
            return {}
          end,
          readTable = function()
            return {}
          end,
          read = function() end,
          nilOrTrue = function()
            return true
          end,
          save = function() end,
          delete = function() end,
        },
      }
      local tweak = ReaderStyleTweak:new({ ui = mock_ui })
      tweak:onReadSettings(mock_ui.doc_settings)
      return tweak
    end

    local function getEditorWidget()
      for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w and w.button_table then
          return w
        end
      end
      return nil
    end

    it(
      "should open editBookTweak and handle view pos and reset callbacks",
      function()
        local tweak = createMockStyleTweak()
        local mock_menu =
          { closeMenu = function() end, updateItems = function() end }

        tweak.book_style_tweak = nil
        tweak.book_style_tweak_enabled = false
        tweak:editBookTweak(mock_menu)

        local editor = getEditorWidget()
        assert.is_not_nil(editor)

        if editor.view_pos_callback then
          editor.view_pos_callback(5, 10)
          local l, c = editor.view_pos_callback()
          assert.are.equal(5, l)
          assert.are.equal(10, c)
        end

        if editor.reset_callback then
          local _, reset_msg = editor.reset_callback("")
          assert.is_string(reset_msg)
        end
      end
    )

    it(
      "should handle editBookTweak formatting buttons and input edits",
      function()
        local tweak = createMockStyleTweak()
        local mock_menu =
          { closeMenu = function() end, updateItems = function() end }

        tweak:editBookTweak(mock_menu)
        local editor = getEditorWidget()
        assert.is_not_nil(editor)

        if editor.button_table then
          local tweak_btn =
            editor.button_table:getButtonById("editBookTweakButton")
          if tweak_btn and tweak_btn.callback then
            tweak_btn.callback()
            tweak_btn.callback()
            tweak_btn.callback()
          end
        end

        if editor.edited_callback then
          editor:setInputText("")
          editor.edited_callback()
          editor:setInputText("p { color: red; }")
          editor.edited_callback()
        end
      end
    )

    it(
      "should handle CSS suggestions buttons and popups in editBookTweak",
      function()
        local tweak = createMockStyleTweak()
        local mock_menu =
          { closeMenu = function() end, updateItems = function() end }

        local Blitbuffer = require("ffi/blitbuffer")
        local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
        tweak:editBookTweak(mock_menu)
        local editor = getEditorWidget()
        assert.is_not_nil(editor)
        editor:paintTo(bb, 0, 0)

        local css_btn =
          editor.button_table:getButtonById("css_suggestions_button_id")
        assert.is_table(css_btn)

        local function openSuggestionsPopup()
          css_btn.callback()
          for i = #UIManager._window_stack, 1, -1 do
            local w = UIManager._window_stack[i].widget
            if w and w.buttons and w ~= editor then
              w:paintTo(bb, 0, 0)
              return w
            end
          end
          return nil
        end

        local popup = openSuggestionsPopup()
        assert.is_table(popup)
        assert.is_table(popup.buttons)

        for row_idx = 1, #popup.buttons do
          for col_idx = 1, #popup.buttons[row_idx] do
            if not UIManager:isWindowWidget(popup) then
              popup = openSuggestionsPopup()
              assert.is_table(popup)
            end
            local btn = popup.buttons[row_idx][col_idx]
            if btn.hold_callback then
              btn.hold_callback()
              local sub_info = UIManager:getTopmostVisibleWidget()
              if sub_info and sub_info ~= popup and sub_info ~= editor then
                UIManager:close(sub_info)
              end
            end
            if btn.callback then
              btn.callback()
              local sub_pop = UIManager:getTopmostVisibleWidget()
              if sub_pop and sub_pop ~= popup and sub_pop ~= editor then
                if sub_pop.buttons then
                  sub_pop:paintTo(bb, 0, 0)
                  for _, s_row in ipairs(sub_pop.buttons) do
                    for _, s_btn in ipairs(s_row) do
                      if s_btn.hold_callback then
                        s_btn.hold_callback()
                        local s_info = UIManager:getTopmostVisibleWidget()
                        if
                          s_info
                          and s_info ~= sub_pop
                          and s_info ~= popup
                          and s_info ~= editor
                        then
                          UIManager:close(s_info)
                        end
                      end
                    end
                  end
                end
                UIManager:close(sub_pop)
              end
            end
          end
        end
        UIManager:closeIfShown(popup)
      end
    )

    it("should handle editBookTweak save and close callbacks", function()
      local tweak = createMockStyleTweak()
      local mock_menu =
        { closeMenu = function() end, updateItems = function() end }

      tweak.book_style_tweak = nil
      tweak.book_style_tweak_enabled = false
      tweak:editBookTweak(mock_menu)

      local editor = getEditorWidget()
      assert.is_not_nil(editor)

      if editor.save_callback then
        local ok, _ = editor.save_callback("body { font-size: 16px; }", false)
        assert.is_true(ok)
        assert.is_true(tweak.book_style_tweak_enabled)

        ok, _ = editor.save_callback("body { font-size: 18px; }", false)
        assert.is_true(ok)

        ok, _ = editor.save_callback("body { font-size: 18px; }", false)
        assert.is_true(ok)

        ok, _ = editor.save_callback("", false)
        assert.is_true(ok)
        assert.is_false(tweak.book_style_tweak_enabled)
      end

      if editor.close_callback then
        editor.save_callback_called = false
        editor.close_callback(true)
        editor.close_callback(false)
      end
    end)

    it("should exercise all menu items and sub-item callbacks", function()
      local UIManager = require("ui/uimanager")
      local mock_ui = {
        document = {
          info = { has_crengine = true },
          setStyleTweaks = function() end,
        },
        menu = { registerToMainMenu = function() end },
        doc_settings = {
          readTableRef = function()
            return {}
          end,
          readTable = function()
            return {}
          end,
          read = function() end,
          nilOrTrue = function()
            return true
          end,
          save = function() end,
          delete = function() end,
        },
      }
      local tweak = ReaderStyleTweak:new({ ui = mock_ui })
      tweak:onReadSettings(mock_ui.doc_settings)

      local mock_menu = {
        closeMenu = function() end,
        updateItems = function() end,
      }

      local function walkMenu(items)
        for _, item in ipairs(items) do
          if item.text_func then
            assert.is_string(item.text_func())
          end
          if item.checked_func then
            item.checked_func()
          end
          if item.enabled_func then
            item.enabled_func()
          end
          if item.callback then
            item.callback(mock_menu)
            while #UIManager._window_stack > 0 do
              UIManager:close(
                UIManager._window_stack[#UIManager._window_stack].widget
              )
            end
          end
          if item.hold_callback then
            item.hold_callback(mock_menu)
            local info_w = UIManager._window_stack[#UIManager._window_stack]
            if info_w and info_w.widget then
              local w = info_w.widget
              if w.toggle_global_default_callback then
                w.toggle_global_default_callback()
              end
              if w.toggle_tweak_in_dispatcher_callback then
                w.toggle_tweak_in_dispatcher_callback()
              end
            end
            while #UIManager._window_stack > 0 do
              UIManager:close(
                UIManager._window_stack[#UIManager._window_stack].widget
              )
            end
          end
          if item.sub_item_table then
            walkMenu(item.sub_item_table)
          end
        end
      end

      walkMenu(tweak.tweaks_table)
    end)
  end)

  it(
    "closes CSS suggestions popup before opening each submenu and inserts sub-items cleanly",
    function()
      local Blitbuffer = require("ffi/blitbuffer")
      local UIManager = require("ui/uimanager")
      local gettext = require("gettext")
      local logger = require("logger")

      local base = os.tmpname()
      os.remove(base)
      local epub_copy = base .. ".epub"
      require("ffi/util").copyFile("spec/front/unit/data/leaves.epub", epub_copy)

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(epub_copy),
      })
      local warn_spy = spy.on(logger, "warn")
      local editor, popup, sub_popup
      finally(function()
        if sub_popup then
          UIManager:closeIfShown(sub_popup)
        end
        if popup then
          UIManager:closeIfShown(popup)
        end
        if editor then
          UIManager:closeIfShown(editor)
        end
        if UIManager:isWindowWidget(readerui) then
          readerui:onExit()
        end
        warn_spy:revert()
        require("docsettings"):open(epub_copy):purge()
        os.remove(epub_copy)
      end)

      local bb = Blitbuffer.new(Screen:getWidth(), Screen:getHeight())
      readerui.styletweak:editBookTweak({
        closeMenu = function() end,
        updateItems = function() end,
      })
      for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w and w.button_table then
          editor = w
          break
        end
      end
      assert.is_table(editor)
      editor:paintTo(bb, 0, 0)

      local css_btn = editor.button_table:getButtonById("css_suggestions_button_id")
      assert.is_table(css_btn)

      for _, submenu_id in ipairs({
        gettext("Matching elements"),
        gettext("Common classic properties"),
        gettext("Private CSS properties"),
        gettext("Useful 'content:' values"),
      }) do
        css_btn.callback()
        popup = UIManager:getTopmostVisibleWidget()
        assert.is_table(popup)
        assert.are_not.equal(editor, popup)
        popup:paintTo(bb, 0, 0)

        local submenu_btn = popup:getButtonById(submenu_id)
        assert.is_table(submenu_btn)
        submenu_btn.callback()

        assert.is_false(UIManager:isWindowWidget(popup))
        sub_popup = UIManager:getTopmostVisibleWidget()
        assert.is_table(sub_popup)
        assert.are_not.equal(popup, sub_popup)
        assert.are_not.equal(editor, sub_popup)
        assert.is_table(sub_popup.buttons)
        sub_popup:paintTo(bb, 0, 0)

        if submenu_id == gettext("Private CSS properties") then
          sub_popup.buttons[1][1].callback()
          assert.is_false(UIManager:isWindowWidget(sub_popup))
          assert.is_truthy(
            editor:getInputText():find("-cr-hint: footnote-inpage;", 1, true)
          )
        else
          UIManager:close(sub_popup)
          assert.is_false(UIManager:isWindowWidget(sub_popup))
        end
      end

      for _, call in ipairs(warn_spy.calls) do
        for _, arg in ipairs(call.vals) do
          if type(arg) == "string" then
            assert.is_nil(arg:find("has been closed already", 1, true))
          end
        end
      end
    end
  )
end)
