describe("Readerfooter module", function()
  local DocumentRegistry, ReaderUI, ReaderFooter, DocSettings, UIManager
  local purgeDir, Screen, copyFile
  local footer_sample_pdf, footer_sample_epub, footer_sample_txt
  local tapFooterMenu

  local original_os_date = os.date

  local function is_am()
    -- Technically only an issue for 1 digit results from %-H, e.g., anything below 10:00 AM
    return tonumber(os.date("%H")) < 10
  end

  local function get_isolated_file(original_path, test_id)
    local docsettings_dir = DocSettings.getSidecarStorage("dir")
    require("util").makePath(docsettings_dir)
    local ext = original_path:match("%.([^.]+)$")
    local name = original_path:match("([^/]+)%.[^.]+$")
    local isolated_path = docsettings_dir
      .. "/"
      .. name
      .. "_"
      .. test_id
      .. "."
      .. ext
    copyFile(original_path, isolated_path)
    return isolated_path
  end

  local function cleanup_isolated_file(isolated_path)
    purgeDir(DocSettings:open(isolated_path).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(isolated_path))
    os.remove(isolated_path)
  end

  setup(function()
    -- Mock os.time and os.date to return a fixed 09:00 AM time
    -- to ensure 100% deterministic clock widths regardless of host time/timezone!
    os.time = function()
      return 1700000000
    end
    os.date = function(format, time)
      local t = time or 1700000000
      if format == "%H" then
        return "09"
      elseif format == "%p" then
        return "AM"
      elseif
        format:find("%%%-I")
        or format:find("%%_I")
        or format:find("%%I")
      then
        local res =
          format:gsub("%%%-I", "9"):gsub("%%_I", " 9"):gsub("%%I", "09")
        res = res:gsub("%%M", "00")
        res = res:gsub("%%p", "AM")
        return res
      elseif
        format:find("%%%-H")
        or format:find("%%_H")
        or format:find("%%H")
      then
        local res =
          format:gsub("%%%-H", "9"):gsub("%%_H", " 9"):gsub("%%H", "09")
        res = res:gsub("%%M", "00")
        return res
      end
      return original_os_date(format, t)
    end
    require("commonrequire")
    package.unloadAll()
    local Device = require("device")
    -- Override powerd for running tests on devices with batteries.
    Device.powerd.isChargingHW = function()
      return false
    end
    Device.powerd.getCapacityHW = function()
      return 0
    end
    require("document/canvascontext"):init(Device)
    DocumentRegistry = require("document/documentregistry")
    DocSettings = require("docsettings")
    ReaderUI = require("apps/reader/readerui")
    ReaderFooter = require("apps/reader/modules/readerfooter")
    UIManager = require("ui/uimanager")
    copyFile = require("ffi/util").copyFile
    purgeDir = require("ffi/util").purgeDir
    Screen = require("device").screen

    local DataStorage = require("datastorage")
    footer_sample_pdf = DataStorage:getDataDir() .. "/readerfooter_2col.pdf"
    footer_sample_epub = DataStorage:getDataDir() .. "/readerfooter_juliet.epub"
    footer_sample_txt = DataStorage:getDataDir() .. "/readerfooter_sample.txt"
    copyFile("spec/front/unit/data/2col.pdf", footer_sample_pdf)
    copyFile("spec/front/unit/data/juliet.epub", footer_sample_epub)
    copyFile("spec/front/unit/data/sample.txt", footer_sample_txt)

    function tapFooterMenu(menu_items, menu_title)
      local status_bar = menu_items.status_bar

      if status_bar then
        for _, subitem in ipairs(status_bar.sub_item_table) do
          if subitem.text_func and subitem.text_func() == menu_title then
            subitem.callback()
            return
          end
          if subitem.text == menu_title then
            subitem.callback()
            return
          end
          if subitem.sub_item_table then
            local status_bar_sub_item = subitem.sub_item_table
            for _, sub_subitem in ipairs(status_bar_sub_item) do
              if
                sub_subitem.text_func
                and sub_subitem.text_func() == menu_title
              then
                sub_subitem.callback()
                return
              end
              if sub_subitem.text == menu_title then
                sub_subitem.callback()
                return
              end
            end
          end
        end
        error('Menu item not found: "' .. menu_title .. '"!')
      end
      error('Menu item not found: "Status bar"!')
    end
  end)

  teardown(function()
    -- Clean up global settings we played with
    G_reader_settings:delete("reader_footer_mode")
    G_reader_settings:delete("footer")
    G_reader_settings:flush()

    if footer_sample_pdf then
      purgeDir(DocSettings:open(footer_sample_pdf).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(footer_sample_pdf))
      os.remove(footer_sample_pdf)
    end
    if footer_sample_epub then
      purgeDir(DocSettings:open(footer_sample_epub).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(footer_sample_epub))
      os.remove(footer_sample_epub)
    end
    if footer_sample_txt then
      purgeDir(DocSettings:open(footer_sample_txt).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(footer_sample_txt))
      os.remove(footer_sample_txt)
    end
  end)

  before_each(function()
    local settings = {}
    for k, v in pairs(ReaderFooter.default_settings) do
      settings[k] = v
    end
    -- Enforce Battery, the real default is dynamic (Device:hasBattery())
    settings.battery = true
    G_reader_settings:save("footer", settings)

    -- NOTE: Forcefully disable the statistics plugin, as lj-sqlite3 is horribly broken under Busted,
    --       causing it to erratically fail to load, affecting the results of this test...
    G_reader_settings:save("plugins_disabled", {
      statistics = true,
    })
    UIManager:run()
  end)

  after_each(function()
    if ReaderUI and ReaderUI.instance then
      local doc_path = ReaderUI.instance.document
        and ReaderUI.instance.document.file
      if ReaderUI.instance.document then
        ReaderUI.instance:onExit()
      else
        ReaderUI.instance:onClose()
      end
      if doc_path then
        DocSettings:open(doc_path):purge()
        os.remove(DocSettings:getHistoryPath(doc_path))
      end
    end
  end)

  it("should setup footer as visible in all_at_once mode", function()
    G_reader_settings:save("reader_footer_mode", 1)
    local settings = G_reader_settings:read("footer")
    settings.all_at_once = true
    G_reader_settings:save("footer", settings)

    local sample_pdf = footer_sample_pdf
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
    assert.is.same(true, readerui.view.footer_visible)
    G_reader_settings:delete("reader_footer_mode")
    readerui:onExit()
    readerui:onClose()
  end)

  it("should setup footer as visible not in all_at_once", function()
    G_reader_settings:save("reader_footer_mode", 1)
    -- default settings

    local sample_pdf = footer_sample_pdf
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
    assert.is.same(true, readerui.view.footer_visible)
    assert.is.same(1, readerui.view.footer.mode, 1)
    G_reader_settings:delete("reader_footer_mode")
    readerui:onExit()
    readerui:onClose()
  end)

  it("should setup footer as invisible in full screen mode", function()
    G_reader_settings:save("reader_footer_mode", 1)
    -- default settings

    local isolated_pdf = get_isolated_file(footer_sample_pdf, "test3")

    local cfg = DocSettings:open(isolated_pdf)
    cfg:save("kopt_full_screen", 0)
    cfg:flush()

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(isolated_pdf),
    })
    assert.is.same(false, readerui.view.footer_visible)
    G_reader_settings:delete("reader_footer_mode")
    readerui:onExit()
    readerui:onClose()

    cleanup_isolated_file(isolated_pdf)
  end)

  it("should setup footer as visible in mini progress bar mode", function()
    G_reader_settings:save("reader_footer_mode", 1)
    -- default settings

    local isolated_pdf = get_isolated_file(footer_sample_pdf, "test4")

    local cfg = DocSettings:open(isolated_pdf)
    cfg:delete("kopt_full_screen")
    cfg:flush()

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(isolated_pdf),
    })
    assert.is.same(true, readerui.view.footer_visible)
    G_reader_settings:delete("reader_footer_mode")
    readerui:onExit()
    readerui:onClose()

    cleanup_isolated_file(isolated_pdf)
  end)

  it("should setup footer as invisible", function()
    G_reader_settings:save("reader_footer_mode", 1)
    -- default settings

    local isolated_epub = get_isolated_file(footer_sample_epub, "test5")

    local cfg = DocSettings:open(isolated_epub)
    cfg:save("copt_status_line", 1)
    cfg:flush()

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(isolated_epub),
    })
    assert.is.same(true, readerui.view.footer_visible)
    G_reader_settings:delete("reader_footer_mode")
    readerui:onExit()
    readerui:onClose()

    cleanup_isolated_file(isolated_epub)
  end)

  it("should setup footer for epub without error", function()
    local settings = G_reader_settings:read("footer")
    settings.all_at_once = true
    G_reader_settings:save("footer", settings)

    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    footer:onPageUpdate(1)
    footer:_updateFooter()
    local timeinfo = footer.textGeneratorMap.time(footer)
    local page_count = readerui.document:getPageCount()
    -- c.f., NOTE above, Statistics are disabled, hence the N/A results
    assert.are.same(
      "1 / "
        .. page_count
        .. " | "
        .. timeinfo
        .. " | ⇒ 0 | 0% | ⤠ 0% | ⏳ N/A | ⤻ N/A",
      footer.footer_text.text
    )
    readerui:onExit()
    readerui:onClose()
  end)

  it("should setup footer for pdf without error", function()
    local settings = G_reader_settings:read("footer")
    settings.all_at_once = true
    G_reader_settings:save("footer", settings)

    local sample_pdf = footer_sample_pdf
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
    local footer = readerui.view.footer
    readerui.view.footer:_updateFooter()
    local timeinfo = readerui.view.footer.textGeneratorMap.time(footer)
    assert.are.same(
      "1 / 2 | " .. timeinfo .. " | ⇒ 1 | 0% | ⤠ 50% | ⏳ N/A | ⤻ N/A",
      readerui.view.footer.footer_text.text
    )
    readerui:onExit()
    readerui:onClose()
  end)

  it("should switch between different modes", function()
    local settings = G_reader_settings:read("footer")
    settings.all_at_once = true
    G_reader_settings:save("footer", settings)

    local sample_pdf = footer_sample_pdf
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
    local fake_menu = { setting = {} }
    local footer = readerui.view.footer
    footer:addToMainMenu(fake_menu)
    footer:resetLayout()
    footer:_updateFooter()
    local timeinfo = footer.textGeneratorMap.time(footer)
    assert.are.same(
      "1 / 2 | " .. timeinfo .. " | ⇒ 1 | 0% | ⤠ 50% | ⏳ N/A | ⤻ N/A",
      footer.footer_text.text
    )

    -- disable show all at once, page progress should be on the first
    tapFooterMenu(fake_menu, "Show all selected items at once")
    assert.are.same("1 / 2", footer.footer_text.text)

    -- disable page progress, time should follow
    tapFooterMenu(fake_menu, "Current page" .. " (/)")
    assert.are.same(timeinfo, footer.footer_text.text)

    -- disable time, page left should follow
    tapFooterMenu(fake_menu, "Current time" .. " (⌚)")
    assert.are.same("⇒ 1", footer.footer_text.text)

    -- disable page left, battery should follow
    tapFooterMenu(fake_menu, "Pages left in chapter" .. " (⇒)")
    assert.are.same("0%", footer.footer_text.text)

    -- disable battery, percentage should follow
    tapFooterMenu(fake_menu, "Battery percentage" .. " ()")
    assert.are.same("⤠ 50%", footer.footer_text.text)

    -- disable percentage, book time to read should follow
    tapFooterMenu(fake_menu, "Progress percentage" .. " (⤠)")
    assert.are.same("⏳ N/A", footer.footer_text.text)

    -- disable book time to read, chapter time to read should follow
    tapFooterMenu(fake_menu, "Time left to finish book" .. " (⏳)")
    assert.are.same("⤻ N/A", footer.footer_text.text)

    -- disable chapter time to read, text should be empty
    tapFooterMenu(fake_menu, "Time left to finish chapter" .. " (⤻)")
    assert.are.same("", footer.footer_text.text)

    -- re-enable chapter time to read, text should be chapter time to read
    tapFooterMenu(fake_menu, "Time left to finish chapter" .. " (⤻)")
    assert.are.same("⤻ N/A", footer.footer_text.text)
    readerui:onExit()
    readerui:onClose()
  end)

  it("should rotate through different modes", function()
    -- default settings (we'll poke at footer.settings directly post-instantiation)

    local sample_pdf = footer_sample_pdf
    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
    local footer = readerui.view.footer
    footer.mode = 0
    footer:TapFooter()
    assert.is.same(1, footer.mode)
    footer:TapFooter()
    -- 2 is pages_left_book, an alternate variant of page_progress, disabled by default (#7047)
    assert.is.same(3, footer.mode)
    footer:TapFooter()
    assert.is.same(4, footer.mode)
    footer:TapFooter()
    assert.is.same(5, footer.mode)
    footer:TapFooter()
    assert.is.same(6, footer.mode)
    footer:TapFooter()
    assert.is.same(7, footer.mode)
    footer:TapFooter()
    assert.is.same(8, footer.mode)
    footer:TapFooter()
    assert.is.same(0, footer.mode)

    footer.settings.all_at_once = true
    footer:_updateFooterTextGenerator()
    footer.mode = 5
    footer:TapFooter()
    assert.is.same(0, footer.mode)
    footer:TapFooter()
    assert.is.same(1, footer.mode)
    footer:TapFooter()
    assert.is.same(0, footer.mode)
    -- Make it visible again to make the following tests behave...
    footer:TapFooter()
    assert.is.same(1, footer.mode)
    readerui:onExit()
    readerui:onClose()
  end)

  it("should pick up screen resize in resetLayout", function()
    local settings = G_reader_settings:read("footer")
    settings.all_at_once = true
    G_reader_settings:save("footer", settings)

    local sample_pdf = footer_sample_pdf
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
    local footer = readerui.view.footer
    local horizontal_margin = Screen:scaleBySize(10) * 2
    footer:_updateFooter()
    -- Account for trimming of the leading 0 in the AM
    local expected = is_am() and 362 or 370
    assert.is.same(expected, footer.text_width)
    assert.is.same(
      600,
      footer.progress_bar.width + footer.text_width + horizontal_margin
    )
    expected = is_am() and 218 or 210
    assert.is.same(expected, footer.progress_bar.width)

    local old_screen_getwidth = Screen.getWidth
    Screen.getWidth = function()
      return 900
    end
    local new_horizontal_margin = Screen:scaleBySize(10) * 2
    footer:resetLayout()
    expected = is_am() and 362 or 370
    assert.is.same(expected, footer.text_width)
    assert.is.same(
      900,
      footer.progress_bar.width + footer.text_width + new_horizontal_margin
    )
    expected = (is_am() and 518 or 510)
      - (new_horizontal_margin - horizontal_margin)
    assert.is.same(expected, footer.progress_bar.width)
    Screen.getWidth = old_screen_getwidth
    readerui:onExit()
    readerui:onClose()
  end)

  it("should update width on PosUpdate event", function()
    local settings = G_reader_settings:read("footer")
    settings.all_at_once = true
    G_reader_settings:save("footer", settings)

    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    footer:onPageUpdate(1)
    local expected = is_am() and 210 or 202
    assert.are.same(expected, footer.progress_bar.width)
    expected = is_am() and 370 or 378
    assert.are.same(expected, footer.text_width)

    footer:onPageUpdate(100)
    expected = is_am() and 186 or 178
    assert.are.same(expected, footer.progress_bar.width)
    expected = is_am() and 394 or 402
    assert.are.same(expected, footer.text_width)
    readerui:onExit()
    readerui:onClose()
  end)

  it("should support chapter markers", function()
    -- default settings (we'll poke at footer.settings directly post-instantiation)

    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    footer:onPageUpdate(1)
    local page_count = readerui.document:getPageCount()
    assert.are.same(28, #footer.progress_bar.ticks)
    assert.are.same(page_count, footer.progress_bar.last)

    -- test toggle TOC markers
    footer.settings.toc_markers = false
    footer:setTocMarkers()
    assert.are.same(nil, footer.progress_bar.ticks)
    readerui:onExit()
    readerui:onClose()
  end)

  it(
    "should support toggle footer through menu if tap zone is disabled",
    function()
      local DTAP_ZONE_MINIBAR = G_defaults:read("DTAP_ZONE_MINIBAR")
      DTAP_ZONE_MINIBAR.w = 0
      DTAP_ZONE_MINIBAR.h = 0
      G_defaults:save("DTAP_ZONE_MINIBAR", DTAP_ZONE_MINIBAR)

      local sample_pdf = footer_sample_pdf
      purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_pdf))
      UIManager:quit()

      assert.are.same(0, #UIManager._task_queue)

      G_reader_settings:save("reader_footer_mode", 1)
      -- default settings

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      local footer = readerui.view.footer
      local fake_menu = { setting = {} }
      footer:addToMainMenu(fake_menu)

      local has_toggle_menu = false

      if fake_menu.status_bar then
        for _, subitem in ipairs(fake_menu.status_bar.sub_item_table) do
          if subitem.text == "Toggle mode" then
            has_toggle_menu = true
            break
          end
        end
      end

      assert.is.truthy(has_toggle_menu)

      assert.is.same(1, footer.mode)
      tapFooterMenu(fake_menu, "Toggle mode")
      assert.is.same(3, footer.mode)

      G_defaults:delete("DTAP_ZONE_MINIBAR")
      readerui:onExit()
      readerui:onClose()
    end
  )

  it(
    "should remove and add modes to footer text in all_at_once mode",
    function()
      local sample_pdf = footer_sample_pdf
      purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_pdf))
      UIManager:quit()

      assert.are.same(0, #UIManager._task_queue)

      local settings = G_reader_settings:read("footer")
      settings.all_at_once = true
      settings.battery = false
      settings.time = false
      settings.percentage = false
      settings.book_time_to_read = false
      settings.chapter_time_to_read = false
      G_reader_settings:save("footer", settings)

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      local footer = readerui.view.footer
      local fake_menu = { setting = {} }
      footer:addToMainMenu(fake_menu)

      assert.are.same("1 / 2 | ⇒ 1", footer.footer_text.text)

      -- remove mode from footer text
      tapFooterMenu(fake_menu, "Pages left in chapter" .. " (⇒)")
      assert.are.same("1 / 2", footer.footer_text.text)

      -- add mode to footer text
      tapFooterMenu(fake_menu, "Progress percentage" .. " (⤠)")
      assert.are.same("1 / 2 | ⤠ 50%", footer.footer_text.text)
      readerui:onExit()
      readerui:onClose()
    end
  )

  it("should initialize text mode in all_at_once mode", function()
    local sample_pdf = footer_sample_pdf
    purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_pdf))
    UIManager:quit()

    assert.are.same(0, #UIManager._task_queue)

    G_reader_settings:save("reader_footer_mode", 0)
    local settings = G_reader_settings:read("footer")
    settings.all_at_once = true
    G_reader_settings:save("footer", settings)

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_pdf),
    })
    local footer = readerui.view.footer

    assert.is.truthy(footer.settings.all_at_once)
    assert.is.truthy(0, footer.mode)
    assert.is.falsy(readerui.view.footer_visible)
    readerui:onExit()
    readerui:onClose()
  end)

  it("should support disabling all the modes", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))
    UIManager:quit()

    assert.are.same(0, #UIManager._task_queue)

    local settings = G_reader_settings:read("footer")
    settings.battery = false
    settings.time = false
    settings.page_progress = false
    settings.pages_left = false
    settings.percentage = false
    settings.book_time_to_read = false
    settings.chapter_time_to_read = false
    G_reader_settings:save("footer", settings)

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    local fake_menu = { setting = {} }
    footer:addToMainMenu(fake_menu)

    assert.is.same(true, footer.has_no_mode)
    assert.is.same(0, footer.text_width)

    tapFooterMenu(fake_menu, "Progress percentage" .. " (⤠)")
    assert.are.same("⤠ 0%", footer.footer_text.text)
    assert.is.same(false, footer.has_no_mode)
    assert.is.same(
      footer.footer_text:getSize().w + footer.horizontal_margin,
      footer.text_width
    )
    tapFooterMenu(fake_menu, "Progress percentage" .. " (⤠)")
    assert.is.same(true, footer.has_no_mode)

    -- test in all at once mode
    tapFooterMenu(fake_menu, "Progress percentage" .. " (⤠)")
    tapFooterMenu(fake_menu, "Show all selected items at once")
    assert.is.same(false, footer.has_no_mode)
    tapFooterMenu(fake_menu, "Progress percentage" .. " (⤠)")
    assert.is.same(true, footer.has_no_mode)
    tapFooterMenu(fake_menu, "Progress percentage" .. " (⤠)")
    assert.is.same(false, footer.has_no_mode)
    readerui:onExit()
    readerui:onClose()
  end)

  it("should return correct footer height in time mode", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))
    UIManager:quit()

    G_reader_settings:save("reader_footer_mode", 2)
    -- default settings

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer

    assert.falsy(footer.has_no_mode)
    assert.truthy(readerui.view.footer_visible)
    assert.is.same(15, footer:getHeight())
    readerui:onExit()
    readerui:onClose()
  end)

  it(
    "should return correct footer height when all modes are disabled",
    function()
      local sample_epub = footer_sample_epub
      purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_epub))
      UIManager:quit()

      G_reader_settings:save("reader_footer_mode", 1)
      local settings = G_reader_settings:read("footer")
      settings.battery = false
      settings.time = false
      settings.page_progress = false
      settings.pages_left = false
      settings.percentage = false
      settings.book_time_to_read = false
      settings.chapter_time_to_read = false
      G_reader_settings:save("footer", settings)

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      local footer = readerui.view.footer

      assert.truthy(footer.has_no_mode)
      assert.truthy(readerui.view.footer_visible)
      assert.is.same(15, footer:getHeight())
      readerui:onExit()
      readerui:onClose()
    end
  )

  it(
    "should disable footer when all modes + progressbar are disabled",
    function()
      local sample_epub = footer_sample_epub
      purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_epub))
      UIManager:quit()

      G_reader_settings:save("reader_footer_mode", 1)
      local settings = G_reader_settings:read("footer")
      settings.battery = false
      settings.time = false
      settings.page_progress = false
      settings.pages_left = false
      settings.percentage = false
      settings.book_time_to_read = false
      settings.chapter_time_to_read = false
      settings.disable_progress_bar = true
      G_reader_settings:save("footer", settings)

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      local footer = readerui.view.footer

      assert.truthy(footer.has_no_mode)
      assert.falsy(readerui.view.footer_visible)
      readerui:onExit()
      readerui:onClose()
    end
  )

  --[[ This toggling behaviour has been removed:
    it("should toggle between full and min progress bar for cre documents", function()
        local sample_txt = footer_sample_txt
        local readerui = ReaderUI:new{
            dimen = Screen:getSize(),
            document = DocumentRegistry:openDocument(sample_txt),
        }
        local footer = readerui.view.footer

        footer:applyFooterMode(0)
        assert.is.same(0, footer.mode)
        assert.falsy(readerui.view.footer_visible)
        readerui.rolling:onSetStatusLine(1)
        assert.is.same(1, footer.mode)
        assert.truthy(readerui.view.footer_visible)

        footer.mode = 1
        readerui.rolling:onSetStatusLine(1)
        assert.is.same(1, footer.mode)
        assert.truthy(readerui.view.footer_visible)

        readerui.rolling:onSetStatusLine(0)
        assert.is.same(0, footer.mode)
        assert.falsy(readerui.view.footer_visible)
        readerui:onExit()
        readerui:onClose()
    end)
    ]]
  --

  it(
    "should update footer when NetworkStateChanged event is broadcasted",
    function()
      local sample_epub = footer_sample_epub
      local settings = G_reader_settings:read("footer")
      settings.wifi_status = true
      settings.item_prefix = "icons"
      settings.all_at_once = true
      G_reader_settings:save("footer", settings)

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      local footer = readerui.view.footer

      -- Mock NetworkMgr status methods
      local NetworkMgr = require("ui/network/manager")
      local original_isWifiOn = NetworkMgr.isWifiOn
      local original_isConnected = NetworkMgr.isConnected
      local original_isOnline = NetworkMgr.isOnline

      NetworkMgr.isWifiOn = function()
        return false
      end
      NetworkMgr.isConnected = function()
        return false
      end
      NetworkMgr.isOnline = function()
        return false
      end

      -- Force update footer to apply mock initial status
      footer:_updateFooter()

      -- Default wifi status should be network_off icon "\u{E71C}"
      assert.truthy(footer.footer_text.text:find("\u{E71C}"))

      -- Now change mock status to online
      NetworkMgr.isWifiOn = function()
        return true
      end
      NetworkMgr.isConnected = function()
        return true
      end
      NetworkMgr.isOnline = function()
        return true
      end

      -- Broadcast NetworkStateChanged event
      UIManager:broadcastEvent("NetworkStateChanged")

      -- Footer text should now contain network_online icon "\u{EC87}"
      assert.truthy(footer.footer_text.text:find("\u{EC87}"))
      assert.falsy(footer.footer_text.text:find("\u{E71C}"))

      -- Restore original NetworkMgr methods
      NetworkMgr.isWifiOn = original_isWifiOn
      NetworkMgr.isConnected = original_isConnected
      NetworkMgr.isOnline = original_isOnline

      readerui:onExit()
      readerui:onClose()
    end
  )

  it("should test frontlight and frontlight_warmth text generators", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    local Device = require("device")
    local powerd = Device:getPowerDevice()

    local orig_isFrontlightOn = powerd.isFrontlightOn
    local orig_frontlightIntensity = powerd.frontlightIntensity
    local orig_frontlightWarmth = powerd.frontlightWarmth

    powerd.isFrontlightOn = function()
      return true
    end
    powerd.frontlightIntensity = function()
      return 50
    end
    powerd.frontlightWarmth = function()
      return 75
    end

    footer.settings.item_prefix = "icons"
    assert.is.same("☼ 50", footer.textGeneratorMap.frontlight(footer))
    assert.is.same(
      "💡 75%",
      footer.textGeneratorMap.frontlight_warmth(footer)
    )

    -- Off state with hide_empty_generators
    powerd.isFrontlightOn = function()
      return false
    end
    footer.settings.all_at_once = true
    footer.settings.hide_empty_generators = true
    assert.is.same("", footer.textGeneratorMap.frontlight(footer))
    assert.is.same("", footer.textGeneratorMap.frontlight_warmth(footer))

    powerd.isFrontlightOn = orig_isFrontlightOn
    powerd.frontlightIntensity = orig_frontlightIntensity
    powerd.frontlightWarmth = orig_frontlightWarmth
    readerui:onExit()
    readerui:onClose()
  end)

  it("should test page_turning_inverted generator and symbols", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    G_reader_settings:save("input_invert_page_turn_keys", true)

    footer.settings.item_prefix = "icons"
    assert.is.same("⇄", footer.textGeneratorMap.page_turning_inverted(footer))

    footer.settings.item_prefix = "letters"
    assert.truthy(
      footer.textGeneratorMap.page_turning_inverted(footer):find("On")
    )

    G_reader_settings:delete("input_invert_page_turn_keys")
    footer.settings.item_prefix = "icons"
    assert.is.same("⇉", footer.textGeneratorMap.page_turning_inverted(footer))

    readerui:onExit()
    readerui:onClose()
  end)

  it("should test book metadata and getFittedText", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    readerui.doc_props = {
      display_title = "A Very Long Title That Will Be Fitted To The Max Width Percent",
      authors = "Author Name",
    }
    footer.settings.book_title_max_width_pct = 10
    local fitted_title = footer.textGeneratorMap.book_title(footer)
    assert.truthy(fitted_title ~= "")

    local fitted_author = footer.textGeneratorMap.book_author(footer)
    assert.truthy(fitted_author ~= "")

    -- Book metadata changed handler
    footer:onBookMetadataChanged({ metadata_key_updated = "title" })
    footer:onBookMetadataChanged({ metadata_key_updated = "authors" })

    readerui:onExit()
    readerui:onClose()
  end)

  it("should test custom_text generator and set_custom_text", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    footer.custom_text = "TEST"
    footer.custom_text_repetitions = 2

    local text, merge = footer.textGeneratorMap.custom_text(footer)
    assert.is.same("TESTTEST", text)
    assert.is.same(false, merge)

    footer.custom_text = "   "
    footer.custom_text_repetitions = 1
    text, merge = footer.textGeneratorMap.custom_text(footer)
    assert.is.same("   ", text)
    assert.is.same(true, merge)

    readerui:onExit()
    readerui:onClose()
  end)

  it("should test add and remove additional footer content", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer

    local my_content = function()
      return "EXTRA"
    end
    assert.is_true(footer:addAdditionalFooterContent(my_content))
    assert.is_false(footer:addAdditionalFooterContent(my_content))

    assert.is_true(footer:removeAdditionalFooterContent(my_content))
    assert.is_false(footer:removeAdditionalFooterContent(my_content))

    readerui:onExit()
    readerui:onClose()
  end)

  it("should test menu item generators", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer

    -- genItemSymbolsMenuItems
    local icons_item = footer:genItemSymbolsMenuItems("icons")
    assert.is.same(true, icons_item.checked_func())
    icons_item.callback()
    assert.is.same("icons", footer.settings.item_prefix)

    -- genItemSeparatorMenuItems
    local bullet_item = footer:genItemSeparatorMenuItems("bullet")
    assert.is.same(false, bullet_item.checked_func())
    bullet_item.callback()
    assert.is.same("bullet", footer.settings.items_separator)

    -- genAlignmentMenuItems
    local left_align = footer:genAlignmentMenuItems("left")
    left_align.callback()
    assert.is.same("left", footer.settings.align)

    -- genProgressBarChapterMarkerWidthMenuItems
    local thin_marker = footer:genProgressBarChapterMarkerWidthMenuItems(1)
    thin_marker.callback()
    assert.is.same(1, footer.settings.toc_markers_width)

    -- genProgressPercentageFormatMenuItems
    local fmt1 = footer:genProgressPercentageFormatMenuItems("1")
    fmt1.callback()
    assert.is.same("1", footer.settings.progress_pct_format)

    -- genProgressBarPositionMenuItems
    local pos_above = footer:genProgressBarPositionMenuItems("above")
    pos_above.callback()
    assert.is.same("above", footer.settings.progress_bar_position)

    readerui:onExit()
    readerui:onClose()
  end)

  it(
    "should test event handlers onResume, onSetPageHorizMargins, flipping mode",
    function()
      local sample_epub = footer_sample_epub
      purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_epub))

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      local footer = readerui.view.footer

      -- onSetPageHorizMargins
      footer.settings.progress_margin = true
      footer:onSetPageHorizMargins({ 20, 20 })
      assert.is.same(20, footer.settings.progress_margin_width)

      -- onTimeFormatChanged
      footer:onTimeFormatChanged()

      -- onSwapPageTurnButtons delays the footer update by 0.5s; cancel it so
      -- it can't fire after this test closes the reader.
      footer.settings.page_turning_inverted = true
      footer:onSwapPageTurnButtons()
      assert.is_true(UIManager:unschedule(footer._updateFooter))

      -- onEnterFlippingMode & onExitFlippingMode
      footer:onEnterFlippingMode()
      assert.is.same(footer.mode_list.page_progress, footer.mode)
      footer:onExitFlippingMode()

      -- onResume and onOutOfScreenSaver
      G_reader_settings:save("screensaver_delay", "5m")
      footer:onResume()
      assert.is_true(footer._delayed_screensaver)
      footer:onOutOfScreenSaver()
      assert.is_nil(footer._delayed_screensaver)
      G_reader_settings:delete("screensaver_delay")

      readerui:onExit()
      readerui:onClose()
    end
  )

  it("should handle hold on footer and flipping tap correctly", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    local Geom = require("ui/geometry")

    -- Hold footer when skim_widget_on_hold is false
    footer.settings.skim_widget_on_hold = false
    assert.is_nil(footer:onHoldFooter({ pos = Geom:new({ x = 10, y = 10 }) }))

    -- Hold footer when skim_widget_on_hold is true but outside footer dimen
    footer.settings.skim_widget_on_hold = true
    footer.footer_content.dimen = Geom:new({ x = 0, y = 500, w = 600, h = 100 })
    assert.is_nil(footer:onHoldFooter({ pos = Geom:new({ x = 10, y = 10 }) }))

    -- Hold footer within footer dimen
    local broadcasted_event = nil
    local orig_broadcast = UIManager.broadcastEvent
    UIManager.broadcastEvent = function(self_ui, ev)
      broadcasted_event = ev
    end
    assert.is_true(footer:onHoldFooter({ pos = Geom:new({ x = 50, y = 550 }) }))
    assert.is_truthy(broadcasted_event)
    assert.is.same(
      "ShowSkimtoDialog",
      broadcasted_event.handler:gsub("^on", "")
    )
    UIManager.broadcastEvent = orig_broadcast

    -- TapFooter when locked
    footer.settings.lock_tap = true
    assert.is_nil(footer:TapFooter())
    footer.settings.lock_tap = false

    -- TapFooter in flipping mode
    readerui.view.flipping_visible = true
    footer.progress_bar.dimen = Geom:new({ x = 100, y = 500, w = 400, h = 20 })
    local goto_pct = nil
    orig_broadcast = UIManager.broadcastEvent
    UIManager.broadcastEvent = function(self_ui, ev)
      if ev.handler == "onGotoPercentage" then
        goto_pct = ev.args[1]
      end
    end
    assert.is_true(footer:TapFooter({ pos = Geom:new({ x = 300, y = 510 }) }))
    assert.is.same(0.5, goto_pct)
    UIManager.broadcastEvent = orig_broadcast
    readerui.view.flipping_visible = false

    readerui:onExit()
    readerui:onClose()
  end)

  it("should handle chapter progress bar and separators", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer

    -- onToggleChapterProgressBar
    footer.settings.chapter_progress_bar = false
    footer:onToggleChapterProgressBar()
    assert.is_true(footer.settings.chapter_progress_bar)
    footer:onToggleChapterProgressBar()
    assert.is_false(footer.settings.chapter_progress_bar)

    -- genSeparator
    footer.settings.items_separator = "bar"
    assert.is.same(" | ", footer:genSeparator())
    footer.settings.items_separator = "bullet"
    assert.is.same(" • ", footer:genSeparator())
    footer.settings.items_separator = "dot"
    assert.is.same(" · ", footer:genSeparator())
    footer.settings.items_separator = "none"
    footer.settings.item_prefix = "icons"
    assert.is.same("  ", footer:genSeparator())
    footer.settings.item_prefix = "compact_items"
    assert.is.same(" ", footer:genSeparator())

    -- onTocReset, onTimesChange_1M, onSetDimensions, onClose
    footer:onTocReset()
    footer.settings.time = true
    footer:onTimesChange_1M()
    footer:onSetDimensions()

    readerui:onExit()
    readerui:onClose()
  end)

  it("should exercise all text generators across all prefix modes", function()
    local sample_epub = footer_sample_epub
    purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
    os.remove(DocSettings:getHistoryPath(sample_epub))

    local readerui = ReaderUI:new({
      dimen = Screen:getSize(),
      document = DocumentRegistry:openDocument(sample_epub),
    })
    local footer = readerui.view.footer
    footer.pageno = 10
    footer.page = 10
    footer.pages = 100
    footer.total_pages = 100
    footer.custom_text = "abc"
    footer.custom_text_repetitions = 1

    local Device = require("device")
    local orig_hasFrontlight = Device.hasFrontlight
    local orig_powerd = Device.powerd
    finally(function()
      Device.hasFrontlight = orig_hasFrontlight
      Device.powerd = orig_powerd
      readerui:onExit()
      readerui:onClose()
    end)

    local prefix_modes = { "icons", "compact_items", "letters" }
    for _, mode in ipairs(prefix_modes) do
      footer.settings.item_prefix = mode
      footer.settings.all_at_once = true
      footer.settings.pages_left_includes_current_page = true

      for _, gen_func in pairs(footer.textGeneratorMap) do
        assert.is_string(gen_func(footer))
      end

      footer.settings.pages_left_includes_current_page = false
      for _, gen_func in pairs(footer.textGeneratorMap) do
        assert.is_string(gen_func(footer))
      end
    end

    -- Test frontlight text generators
    Device.hasFrontlight = function()
      return true
    end
    Device.powerd = {
      isFrontlightOn = function()
        return true
      end,
      frontlightIntensity = function()
        return 50
      end,
      frontlightWarmth = function()
        return 30
      end,
      getCapacity = function()
        return 85
      end,
      getCapacityHW = function()
        return 85
      end,
      isCharging = function()
        return true
      end,
      isChargingHW = function()
        return true
      end,
      isCharged = function()
        return false
      end,
      hasAuxBattery = function()
        return true
      end,
      isAuxBatteryConnected = function()
        return true
      end,
      getAuxCapacity = function()
        return 90
      end,
      isAuxCharging = function()
        return false
      end,
      isAuxCharged = function()
        return true
      end,
      getBatterySymbol = function()
        return "🔋"
      end,
    }

    for _, mode in ipairs(prefix_modes) do
      footer.settings.item_prefix = mode
      assert.is_string(footer.textGeneratorMap.frontlight(footer))
      assert.is_string(footer.textGeneratorMap.frontlight_warmth(footer))
      assert.is_string(footer.textGeneratorMap.battery(footer))
    end
  end)

  it(
    "should exercise main menu items, settings sub-menus, and callbacks",
    function()
      local sample_epub = footer_sample_epub
      purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_epub))

      local readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      local footer = readerui.view.footer
      local fake_menu = { setting = {}, updateItems = function() end }
      footer:addToMainMenu(fake_menu)

      local function walk_menu(tbl)
        for _, item in ipairs(tbl) do
          if item.text_func then
            item.text_func()
          end
          if item.checked_func then
            item.checked_func()
          end
          if item.enabled_func then
            item.enabled_func()
          end
          if item.callback then
            item.callback(fake_menu)
            local top = UIManager._window_stack[#UIManager._window_stack]
            if top and top.widget and top.widget ~= readerui then
              if top.widget.ok_callback then
                top.widget.ok_callback()
              end
              if top.widget.callback then
                top.widget.callback(top.widget)
              end
              UIManager:close(top.widget)
            end
          end
          if item.sub_item_table then
            walk_menu(item.sub_item_table)
          end
        end
      end

      if fake_menu.status_bar and fake_menu.status_bar.sub_item_table then
        walk_menu(fake_menu.status_bar.sub_item_table)
      end

      footer:_updateFooter()

      readerui:onExit()
      readerui:onClose()
    end
  )

  it(
    "validates and repairs corrupted footer settings via LuaSettings.checkSchema",
    function()
      local sample_epub = footer_sample_epub
      local function openFooterWith(raw_footer)
        purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
        os.remove(DocSettings:getHistoryPath(sample_epub))
        if raw_footer == nil then
          G_reader_settings:delete("footer")
        else
          G_reader_settings:save("footer", raw_footer)
        end
        local readerui = ReaderUI:new({
          dimen = Screen:getSize(),
          document = DocumentRegistry:openDocument(sample_epub),
        })
        local settings = readerui.view.footer.settings
        readerui:onExit()
        readerui:onClose()
        return settings
      end

      -- First run: populates missing schema without aliasing default_settings.
      local fresh = openFooterWith(nil)
      assert.is_false(fresh.disable_progress_bar)
      if ReaderFooter.default_settings then
        assert.are_not.equal(ReaderFooter.default_settings, fresh)
      end

      -- Non-table container falls back to valid schema defaults.
      local repaired_container = openFooterWith("corrupt")
      assert.are.equal(
        G_defaults:read("DMINIBAR_CONTAINER_HEIGHT"),
        repaired_container.container_height
      )

      -- Corrupted scalar, NaN, and non-table order are repaired while preserving valid & extra keys.
      local repaired = openFooterWith({
        disable_progress_bar = "bad",
        container_height = 0 / 0,
        time = false,
        order = 123,
        custom_key = "keep",
      })
      assert.is_false(repaired.disable_progress_bar)
      assert.are.equal(
        G_defaults:read("DMINIBAR_CONTAINER_HEIGHT"),
        repaired.container_height
      )
      assert.is_false(repaired.time)
      assert.is_nil(repaired.order)
      assert.are.equal("keep", repaired.custom_key)

      -- Valid order table is preserved.
      local with_order = openFooterWith({
        order = { [0] = "off", "time" },
      })
      assert.are.same({ [0] = "off", "time" }, with_order.order)
    end
  )

  it(
    "omits wifi_status from footer text and menu when Device:hasNetwork() is false",
    function()
      local Device = require("device")
      local gettext = require("gettext")
      local C_ = gettext.pgettext
      local T = require("ffi/util").template
      local orig_has_network = Device.hasNetwork
      local orig_footer = package.loaded["apps/reader/modules/readerfooter"]
      local orig_view = package.loaded["apps/reader/modules/readerview"]
      local orig_readerui = package.loaded["apps/reader/readerui"]
      local no_net_ui
      local sample_epub = footer_sample_epub

      finally(function()
        if no_net_ui and no_net_ui.document then
          no_net_ui:onExit()
          no_net_ui:onClose()
        end
        purgeDir(DocSettings:open(sample_epub).candidates[1].dir)
        os.remove(DocSettings:getHistoryPath(sample_epub))
        Device.hasNetwork = orig_has_network
        package.loaded["apps/reader/modules/readerfooter"] = orig_footer
        package.loaded["apps/reader/modules/readerview"] = orig_view
        package.loaded["apps/reader/readerui"] = orig_readerui
      end)

      Device.hasNetwork = function()
        return false
      end
      package.loaded["apps/reader/modules/readerfooter"] = nil
      package.loaded["apps/reader/modules/readerview"] = nil
      package.loaded["apps/reader/readerui"] = nil

      local FreshReaderUI = require("apps/reader/readerui")
      local settings = G_reader_settings:read("footer")
      settings.wifi_status = true
      settings.item_prefix = "letters"
      settings.all_at_once = true
      G_reader_settings:save("footer", settings)

      no_net_ui = FreshReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_epub),
      })
      local footer = no_net_ui.view.footer
      footer:_updateFooter()
      assert.is_nil(footer.mode_list.wifi_status)
      assert.is_nil(
        footer.footer_text.text:find(C_("FooterLetterPrefix", "W:"), 1, true)
      )

      local fake_menu = { setting = {} }
      footer:addToMainMenu(fake_menu)
      local status_items_submenu
      for _, item in ipairs(fake_menu.status_bar.sub_item_table) do
        if item.text == gettext("Status bar items") then
          status_items_submenu = item.sub_item_table
          break
        end
      end
      assert.is_table(status_items_submenu)

      local wifi_item_title =
        T(gettext("Wi-Fi status (%1)"), C_("FooterLetterPrefix", "W:"))
      for _, item in ipairs(status_items_submenu) do
        assert.are_not.equal(wifi_item_title, item.text)
      end
    end
  )

  it(
    "reuses footer_content across rebuilds without orphaned dirty FixMe warnings",
    function()
      local logger = require("logger")
      local sample_pdf = footer_sample_pdf
      local orig_warn = logger.warn
      local fixme_warnings = {}
      local readerui
      finally(function()
        if readerui and readerui.document then
          readerui:onExit()
          readerui:onClose()
        end
        logger.warn = orig_warn
      end)
      logger.warn = function(...)
        local msg_str = table.concat({ ... })
        if msg_str:find("FixMe", 1, true) then
          table.insert(fixme_warnings, msg_str)
        end
        return orig_warn(...)
      end

      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      UIManager:forceRepaint()

      local footer = readerui.view.footer
      local orig_content = footer.footer_content
      local orig_positioner = footer.footer_positioner
      footer.settings.disable_progress_bar = true
      footer:refreshFooter()
      assert.is_not_nil(footer.footer_content.dimen)
      UIManager:forceRepaint()
      local mini_height = footer:getHeight()

      -- Queue footer_content dirty repaint, then rebuild taller footer before flushing.
      footer:_forceUpdateFooter()
      footer.settings.disable_progress_bar = false
      footer.settings.progress_bar_position = "above"
      footer:refreshFooter()
      assert.is_not_nil(footer.footer_content.dimen)
      UIManager:forceRepaint()

      assert.are.equal(orig_content, footer.footer_content)
      assert.are.equal(orig_positioner, footer.footer_positioner)
      assert.is_true(footer:getHeight() > mini_height)
      assert.are.equal(
        Screen:getHeight() - footer:getHeight(),
        footer.footer_content.dimen.y
      )

      -- Toggle visibility off -> on across two quick taps without intervening forceRepaint.
      footer.mode = 0
      footer:TapFooter()
      footer.mode = 0
      footer:TapFooter()
      UIManager:forceRepaint()

      readerui:onExit()
      readerui:onClose()
      readerui = nil
      assert.are.same({}, fixme_warnings)
    end
  )

  it(
    "removes onUpdateFooter and skips unchanged footer repaints unless forced",
    function()
      local DeviceListener = require("device/devicelistener")
      local Event = require("ui/event")
      local orig_footer_settings = G_reader_settings:read("footer")
      local orig_screensaver_delay = G_reader_settings:read("screensaver_delay")
      local settings = {}
      for k, v in pairs(orig_footer_settings or {}) do
        settings[k] = v
      end
      settings.all_at_once = true
      settings.disable_progress_bar = false
      settings.page_progress = false
      settings.pages_left_book = false
      settings.pages_left = false
      settings.percentage = false
      settings.bookmark_count = false
      settings.time = false
      settings.battery = false
      settings.book_time_to_read = false
      settings.chapter_time_to_read = false
      settings.custom_text = true
      G_reader_settings:save("footer", settings)

      local sample_pdf = footer_sample_pdf
      purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
      os.remove(DocSettings:getHistoryPath(sample_pdf))

      local repaint_calls = 0
      local orig_class_repaint = ReaderFooter._repaint
      ReaderFooter._repaint = function(self_f)
        repaint_calls = repaint_calls + 1
        return orig_class_repaint(self_f)
      end

      local readerui
      local orig_device_full_refresh = DeviceListener.onFullRefresh
      local orig_set_toc_markers
      local orig_reset_layout
      finally(function()
        ReaderFooter._repaint = orig_class_repaint
        DeviceListener.onFullRefresh = orig_device_full_refresh
        if readerui then
          local f = readerui.view and readerui.view.footer
          if f then
            if orig_set_toc_markers then
              f.setTocMarkers = orig_set_toc_markers
            end
            if orig_reset_layout and f.horizontal_group then
              f.horizontal_group.resetLayout = orig_reset_layout
            end
            UIManager:unschedule(f._updateFooter)
          end
          if readerui.document then
            readerui:onExit()
            readerui:onClose()
          end
        end
        if orig_footer_settings == nil then
          G_reader_settings:delete("footer")
        else
          G_reader_settings:save("footer", orig_footer_settings)
        end
        if orig_screensaver_delay == nil then
          G_reader_settings:delete("screensaver_delay")
        else
          G_reader_settings:save("screensaver_delay", orig_screensaver_delay)
        end
        purgeDir(DocSettings:open(sample_pdf).candidates[1].dir)
        os.remove(DocSettings:getHistoryPath(sample_pdf))
      end)

      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(sample_pdf),
      })
      -- onReaderReady forced an initial repaint.
      assert.are.equal(1, repaint_calls)

      local footer = readerui.view.footer
      orig_set_toc_markers = footer.setTocMarkers
      local layout_calls = 0
      orig_reset_layout = footer.horizontal_group.resetLayout
      footer.horizontal_group.resetLayout = function(self_hg)
        layout_calls = layout_calls + 1
        return orig_reset_layout(self_hg)
      end

      assert.is_nil(footer.onUpdateFooter)
      assert.is_nil(ReaderFooter.onUpdateFooter)
      assert.are.equal(
        ReaderFooter._updateFooter,
        ReaderFooter.onTimesChange_1M
      )
      assert.are.equal(
        ReaderFooter._updateFooter,
        ReaderFooter.onNetworkStateChanged
      )
      assert.are.equal(
        ReaderFooter._updateFooter,
        ReaderFooter.onAnnotationsModified
      )
      assert.are.equal(
        ReaderFooter._updateFooter,
        ReaderFooter.onStatisticsStateChanged
      )
      assert.are.equal(
        ReaderFooter._updateFooter,
        ReaderFooter.onFrontlightStateChanged
      )
      assert.are.equal(ReaderFooter._updateFooter, ReaderFooter.onCharging)
      assert.are.equal(ReaderFooter._updateFooter, ReaderFooter.onNotCharging)
      assert.are.equal(
        ReaderFooter._forceUpdateFooter,
        ReaderFooter.onFullRefresh
      )

      -- Unchanged _updateFooter skips layout and repaint.
      repaint_calls = 0
      footer:_updateFooter()
      assert.are.equal(0, repaint_calls)
      assert.are.equal(0, layout_calls)

      -- AnnotationsModified passes a payload arg; with bookmark_count disabled or unchanged text,
      -- it must not falsely trigger a forced layout/repaint.
      readerui.bookmark:onToggleBookmark()
      assert.are.equal(0, repaint_calls)
      assert.are.equal(0, layout_calls)

      footer.settings.bookmark_count = true
      footer:_updateFooterTextGenerator()
      footer:_updateFooter()
      assert.are.equal(1, repaint_calls)
      assert.are.equal(1, layout_calls)
      local with_bookmark_text = footer.footer_text.text

      readerui.bookmark:onToggleBookmark()
      assert.are.equal(2, repaint_calls)
      assert.are.equal(2, layout_calls)
      local without_bookmark_text = footer.footer_text.text
      assert.are_not.equal(with_bookmark_text, without_bookmark_text)

      -- Payload-bearing AnnotationsModified with identical rendered count skips layout and repaint.
      readerui:broadcastEvent(
        Event:new("AnnotationsModified", { dummy = true })
      )
      assert.are.equal(2, repaint_calls)
      assert.are.equal(2, layout_calls)

      readerui.bookmark:onToggleBookmark()
      assert.are.equal(3, repaint_calls)
      assert.are.equal(with_bookmark_text, footer.footer_text.text)

      readerui.bookmark:removeItemByIndex(1)
      assert.are.equal(4, repaint_calls)
      assert.are.equal(without_bookmark_text, footer.footer_text.text)

      -- StatisticsStateChanged repaints only when rendered text actually changes.
      readerui:broadcastEvent(Event:new("StatisticsStateChanged"))
      assert.are.equal(4, repaint_calls)
      footer.settings.book_time_to_read = true
      footer:_updateFooterTextGenerator()
      readerui:broadcastEvent(Event:new("StatisticsStateChanged"))
      assert.are.equal(5, repaint_calls)
      readerui:broadcastEvent(Event:new("StatisticsStateChanged"))
      assert.are.equal(5, repaint_calls)
      footer.settings.chapter_time_to_read = true
      footer:_updateFooterTextGenerator()
      readerui:broadcastEvent(Event:new("StatisticsStateChanged"))
      assert.are.equal(6, repaint_calls)
      footer.settings.book_time_to_read = false
      footer.settings.chapter_time_to_read = false
      footer:_updateFooterTextGenerator()
      footer:_updateFooter()
      assert.are.equal(7, repaint_calls)

      -- TimesChange_1M skips when output is unchanged and repaints when additional content changes.
      local extra_text = "RT 00:05"
      readerui:broadcastEvent(Event:new("TimesChange_1M"))
      assert.are.equal(7, repaint_calls)
      footer:addAdditionalFooterContent(function()
        return extra_text
      end)
      assert.are.equal(8, repaint_calls)
      assert.truthy(footer.footer_text.text:find("RT 00:05", 1, true))
      readerui:broadcastEvent(Event:new("TimesChange_1M"))
      assert.are.equal(8, repaint_calls)
      extra_text = "RT 00:06"
      readerui:broadcastEvent(Event:new("TimesChange_1M"))
      assert.are.equal(9, repaint_calls)
      assert.truthy(footer.footer_text.text:find("RT 00:06", 1, true))

      -- Progress percentage change repaints even when footer text stays identical, then repeats skip.
      local before_page_text = footer.footer_text.text
      footer:onPageUpdate(2)
      assert.are.equal(before_page_text, footer.footer_text.text)
      assert.are.equal(10, repaint_calls)
      footer:_updateFooter()
      assert.are.equal(10, repaint_calls)

      -- Initial percentage change alone (mutated before _updateFooter) triggers repaint.
      footer.progress_bar.initial_pos_marker = true
      footer.progress_bar.initial_percentage = 0.25
      footer:_updateFooter()
      assert.are.equal(11, repaint_calls)
      footer:_updateFooter()
      assert.are.equal(11, repaint_calls)

      -- Forced callers still repaint when text and percentages are unchanged.
      local dev_refresh_calls = 0
      DeviceListener.onFullRefresh = function()
        dev_refresh_calls = dev_refresh_calls + 1
      end
      assert.is_false(
        readerui:handleEvent(Event:new("FullRefresh"):asUserInput())
      )
      assert.are.equal(12, repaint_calls)
      assert.are.equal(1, dev_refresh_calls)
      readerui:broadcastEvent(Event:new("FullRefresh"))
      assert.are.equal(13, repaint_calls)
      assert.are.equal(2, dev_refresh_calls)

      local toc_reset_called = false
      footer.setTocMarkers = function(self_f, reset)
        toc_reset_called = reset
        return orig_set_toc_markers(self_f, reset)
      end
      readerui:broadcastEvent(Event:new("TocReset"))
      assert.is_true(toc_reset_called)
      assert.are.equal(14, repaint_calls)

      footer:refreshFooter()
      assert.are.equal(15, repaint_calls)

      G_reader_settings:save("screensaver_delay", "disable")
      footer:onResume()
      assert.are.equal(16, repaint_calls)

      G_reader_settings:save("screensaver_delay", "1")
      footer:onResume()
      assert.are.equal(16, repaint_calls)
      footer:onOutOfScreenSaver()
      assert.are.equal(17, repaint_calls)
    end
  )

  it(
    "recomputes footer layout on screen resize and hidden-flow changes even when text and percentages match",
    function()
      local Geom = require("ui/geometry")
      local orig_footer_settings = G_reader_settings:read("footer")
      local orig_custom_text =
        G_reader_settings:read("reader_footer_custom_text")
      local settings = {}
      for k, v in pairs(orig_footer_settings or {}) do
        settings[k] = v
      end
      settings.all_at_once = true
      settings.disable_progress_bar = false
      settings.progress_bar_position = "alongside"
      settings.progress_bar_min_width_pct = 20
      settings.page_progress = false
      settings.pages_left_book = false
      settings.pages_left = false
      settings.percentage = false
      settings.bookmark_count = false
      settings.time = false
      settings.battery = false
      settings.book_time_to_read = false
      settings.chapter_time_to_read = false
      settings.custom_text = true
      G_reader_settings:save("footer", settings)
      G_reader_settings:save(
        "reader_footer_custom_text",
        string.rep("WideFooter ", 8)
      )

      local isolated_pdf = get_isolated_file(footer_sample_pdf, "resize_flow")
      local orig_get_width = Screen.getWidth
      local orig_get_height = Screen.getHeight
      local orig_get_size = Screen.getSize
      local cur_w, cur_h = 800, 600
      Screen.getWidth = function()
        return cur_w
      end
      Screen.getHeight = function()
        return cur_h
      end
      Screen.getSize = function()
        return Geom:new({ w = cur_w, h = cur_h })
      end

      local repaint_calls = 0
      local orig_class_repaint = ReaderFooter._repaint
      ReaderFooter._repaint = function(self_f)
        repaint_calls = repaint_calls + 1
        return orig_class_repaint(self_f)
      end

      local readerui
      finally(function()
        ReaderFooter._repaint = orig_class_repaint
        Screen.getWidth = orig_get_width
        Screen.getHeight = orig_get_height
        Screen.getSize = orig_get_size
        if readerui and readerui.document then
          readerui:onExit()
          readerui:onClose()
        end
        if orig_footer_settings == nil then
          G_reader_settings:delete("footer")
        else
          G_reader_settings:save("footer", orig_footer_settings)
        end
        if orig_custom_text == nil then
          G_reader_settings:delete("reader_footer_custom_text")
        else
          G_reader_settings:save("reader_footer_custom_text", orig_custom_text)
        end
        cleanup_isolated_file(isolated_pdf)
      end)

      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(isolated_pdf),
      })
      local footer = readerui.view.footer
      assert.are.equal(1, repaint_calls)

      local wide_max_w = footer.footer_text.max_width
      local wide_text_w = footer.text_width
      local wide_bar_w = footer.progress_bar.width
      assert.is_true(wide_bar_w > 0)

      -- Resizing to narrower portrait screen with identical text & percentage must recompute max_width and widths.
      cur_w, cur_h = 600, 800
      footer:onSetDimensions()
      footer:onPageUpdate(1)
      assert.are.equal(2, repaint_calls)
      assert.is_true(footer.footer_text.max_width < wide_max_w)
      assert.is_true(footer.progress_bar.width > 0)
      assert.are.equal(footer.text_width, footer.text_container.dimen.w)
      footer:_updateFooter()
      assert.are.equal(2, repaint_calls)

      -- Resizing back to landscape expands max_width and bar width again.
      cur_w, cur_h = 800, 600
      footer:onSetDimensions()
      footer:onPageUpdate(1)
      assert.are.equal(3, repaint_calls)
      assert.are.equal(wide_max_w, footer.footer_text.max_width)
      assert.are.equal(wide_text_w, footer.text_width)
      assert.are.equal(wide_bar_w, footer.progress_bar.width)

      -- Hidden-flow transition in onPageUpdate forces repaint even if text and percentage stay identical.
      readerui.document.hasHiddenFlows = function()
        return true
      end
      readerui.document.getPageFlow = function(_, p)
        return p <= 1 and 0 or 1
      end
      readerui.document.getPageNumberInFlow = function()
        return 1
      end
      readerui.document.getTotalPagesInFlow = function()
        return 2
      end
      local toc_reset_called
      local orig_set_toc_markers = footer.setTocMarkers
      footer.setTocMarkers = function(self_f, reset)
        toc_reset_called = reset
        return orig_set_toc_markers(self_f, reset)
      end

      footer:onPageUpdate(1)
      repaint_calls = 0
      toc_reset_called = nil

      footer:onPageUpdate(2)
      assert.is_true(toc_reset_called)
      assert.are.equal(1, repaint_calls)
      assert.is_nil(footer._force_update)

      footer:onPageUpdate(2)
      assert.are.equal(1, repaint_calls)
    end
  )

  it(
    "broadcasts ReaderFooterVisibilityChange and repaints when re-showing footer with unchanged text",
    function()
      local orig_footer_settings = G_reader_settings:read("footer")
      local orig_footer_mode = G_reader_settings:read("reader_footer_mode")
      local isolated_pdf =
        get_isolated_file(footer_sample_pdf, "visibility_repaint")
      local orig_broadcast = UIManager.broadcastEvent
      local readerui

      finally(function()
        UIManager.broadcastEvent = orig_broadcast
        if readerui then
          if readerui.view and readerui.view.footer then
            UIManager:unschedule(readerui.view.footer._updateFooter)
          end
          if readerui.document then
            readerui:onExit()
            readerui:onClose()
          end
        end
        if orig_footer_settings == nil then
          G_reader_settings:delete("footer")
        else
          G_reader_settings:save("footer", orig_footer_settings)
        end
        if orig_footer_mode == nil then
          G_reader_settings:delete("reader_footer_mode")
        else
          G_reader_settings:save("reader_footer_mode", orig_footer_mode)
        end
        cleanup_isolated_file(isolated_pdf)
      end)

      G_reader_settings:delete("reader_footer_mode")
      G_reader_settings:delete("footer")

      readerui = ReaderUI:new({
        dimen = Screen:getSize(),
        document = DocumentRegistry:openDocument(isolated_pdf),
      })

      -- Close any startup overlays above ReaderUI so _repaint() does not bail out.
      while true do
        local top = UIManager:getTopmostVisibleWidget()
        if not top or top == readerui then
          break
        end
        UIManager:close(top)
      end
      assert.are.equal(
        "ReaderUI",
        (UIManager:getTopmostVisibleWidget() or {}).name
      )

      local footer = readerui.view.footer
      footer.settings.all_at_once = true
      footer.settings.time = false
      footer.settings.disable_progress_bar = false
      footer.settings.reclaim_height = false
      footer:_updateFooterTextGenerator()
      footer:refreshFooter()

      assert.is_true(readerui.view.footer_visible)
      assert.is_nil(footer.visibility_change)
      local visible_h = readerui.view.visible_area.h
      local text_before_hide = footer.footer_text.text

      local vis_events = 0
      UIManager.broadcastEvent = function(self_um, ev)
        if ev and ev.handler == "onReaderFooterVisibilityChange" then
          vis_events = vis_events + 1
        end
        return orig_broadcast(self_um, ev)
      end

      -- Hide footer on the same page.
      UIManager._dirty[readerui.dialog] = nil
      assert.is_true(footer:onToggleFooterMode())
      assert.is_false(readerui.view.footer_visible)
      assert.is_nil(footer.visibility_change)
      assert.are.equal(1, vis_events)
      assert.is_true(UIManager._dirty[readerui.dialog])
      assert.is_true(readerui.view.visible_area.h > visible_h)

      -- Re-show footer on the same page with unchanged text and progress.
      UIManager._dirty[readerui.dialog] = nil
      assert.is_true(footer:onToggleFooterMode())
      assert.is_true(readerui.view.footer_visible)
      assert.are.equal(text_before_hide, footer.footer_text.text)
      assert.is_nil(footer.visibility_change)
      assert.are.equal(2, vis_events)
      assert.is_true(UIManager._dirty[readerui.dialog])
      assert.are.equal(visible_h, readerui.view.visible_area.h)
    end
  )
end)
