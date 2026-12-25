# Unit tests for the pure layout module. layout.c must stay free of SDL, so this links it alone.
add_executable(test_layout test_layout.c "${PROJECT_SOURCE_DIR}/src/layout.c")
target_include_directories(test_layout PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME layout COMMAND test_layout)

# Unit tests for the pure UTF-8 helpers (title truncation), likewise linked on their own
add_executable(test_utf8 test_utf8.c "${PROJECT_SOURCE_DIR}/src/utf8.c")
target_include_directories(test_utf8 PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME utf8 COMMAND test_utf8)

# Unit tests for keeping images off the chroma key (a pure module, linked on its own)
add_executable(test_chroma test_chroma.c "${PROJECT_SOURCE_DIR}/src/chroma.c")
target_include_directories(test_chroma PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME chroma COMMAND test_chroma)

# Unit tests for the note the launcher logs after SDL chooses its video driver (a pure module)
add_executable(test_videodriver test_videodriver.c "${PROJECT_SOURCE_DIR}/src/videodriver.c")
target_include_directories(test_videodriver PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME videodriver COMMAND test_videodriver)

# Unit tests for the gamepad battery glyph's rules (pure; the glyph's color is kept off the chroma
# key through chroma.c)
add_executable(test_padpower test_padpower.c "${PROJECT_SOURCE_DIR}/src/padpower.c" "${PROJECT_SOURCE_DIR}/src/chroma.c")
target_include_directories(test_padpower PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME padpower COMMAND test_padpower)

# fileio.c finds the Windows places (Pictures, drives) through the shell
function(link_fileio target)
  if (WIN32)
    target_link_libraries(${target} shell32 ole32 uuid)
  endif ()
endfunction()

# Unit tests for UTF-8 file access (non-ASCII names, the replace and its retry on Windows)
add_executable(test_fileio test_fileio.c "${PROJECT_SOURCE_DIR}/src/fileio.c" "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_fileio PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_fileio)
if (UNIX)
  # The test checks that each thread keeps its own reason
  find_package(Threads REQUIRED)
  target_link_libraries(test_fileio Threads::Threads)
endif ()
add_test(NAME fileio COMMAND test_fileio)

# Unit tests for editing config.ini line by line; the shipped sample config must survive a round trip
add_executable(test_inidoc test_inidoc.c "${PROJECT_SOURCE_DIR}/src/inidoc.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_inidoc PRIVATE "${PROJECT_SOURCE_DIR}/src")
target_compile_definitions(test_inidoc PRIVATE SAMPLE_CONFIG="${PROJECT_BINARY_DIR}/config.ini")
link_fileio(test_inidoc)
add_test(NAME inidoc COMMAND test_inidoc)

# Unit tests for the settings screen's save: fresh read, edits, backup, replace and the Linux fallback
add_executable(test_config_save test_config_save.c "${PROJECT_SOURCE_DIR}/src/config_save.c"
  "${PROJECT_SOURCE_DIR}/src/inidoc.c" "${PROJECT_SOURCE_DIR}/src/fileio.c" "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_config_save PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_config_save)
add_test(NAME config_save COMMAND test_config_save)

# Unit tests for the menus model: its operations, its name and tile rules, and how a save makes the file
# match it (pure; it writes through inidoc.c and numbers lines and notes through config_save.c, which
# reads files through fileio.c)
add_executable(test_menuedit test_menuedit.c "${PROJECT_SOURCE_DIR}/src/menuedit.c" "${PROJECT_SOURCE_DIR}/src/config_save.c"
  "${PROJECT_SOURCE_DIR}/src/inidoc.c" "${PROJECT_SOURCE_DIR}/src/fileio.c" "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_menuedit PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_menuedit)
add_test(NAME menuedit COMMAND test_menuedit)

# Unit tests for the on-screen keyboard's model (pure): its layouts, moves, Shift, UTF-8 editing and the
# real-keyboard rule; the fields' validators come from menuedit.c, as the settings pages give them
add_executable(test_osk test_osk.c "${PROJECT_SOURCE_DIR}/src/osk.c" "${PROJECT_SOURCE_DIR}/src/menuedit.c"
  "${PROJECT_SOURCE_DIR}/src/config_save.c" "${PROJECT_SOURCE_DIR}/src/inidoc.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_osk PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_osk)
add_test(NAME osk COMMAND test_osk)

# Unit tests for the settings table and the settings screen's pages; settings.c reads counts and
# sizes through layout.c's parsers, paths through fileio.c's helpers, the key and gamepad bindings
# through bindings.c's model (whose lines the tests parse with inidoc.c), and names a color through
# colorpick.c's swatches (whose contrast math needs libm). The settings model made again over renamed
# menus is saved through config_save.c with the menus model's own save (menuedit.c), as the screen saves.
# The Media keys pages name the desktop through mediakeys.c.
add_executable(test_settings test_settings.c "${PROJECT_SOURCE_DIR}/src/settings.c" "${PROJECT_SOURCE_DIR}/src/layout.c"
  "${PROJECT_SOURCE_DIR}/src/fileio.c" "${PROJECT_SOURCE_DIR}/src/alloc.c" "${PROJECT_SOURCE_DIR}/src/bindings.c"
  "${PROJECT_SOURCE_DIR}/src/inidoc.c" "${PROJECT_SOURCE_DIR}/src/colorpick.c" "${PROJECT_SOURCE_DIR}/src/menuedit.c"
  "${PROJECT_SOURCE_DIR}/src/config_save.c" "${PROJECT_SOURCE_DIR}/src/mediakeys.c")
target_include_directories(test_settings PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_settings)
if (UNIX)
  target_link_libraries(test_settings m)
endif ()
add_test(NAME settings COMMAND test_settings)

# Unit tests for deriving the values the launcher draws with from the configured ones (pure)
add_executable(test_derive test_derive.c "${PROJECT_SOURCE_DIR}/src/derive.c")
target_include_directories(test_derive PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME derive COMMAND test_derive)

# Unit tests for the shared list picker's model (pure)
add_executable(test_listpick test_listpick.c "${PROJECT_SOURCE_DIR}/src/listpick.c" "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_listpick PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME listpick COMMAND test_listpick)

# Unit tests for the color picker's model and the contrast math (pure; the math needs libm)
add_executable(test_colorpick test_colorpick.c "${PROJECT_SOURCE_DIR}/src/colorpick.c")
target_include_directories(test_colorpick PRIVATE "${PROJECT_SOURCE_DIR}/src")
if (UNIX)
  target_link_libraries(test_colorpick m)
endif ()
add_test(NAME colorpick COMMAND test_colorpick)

# Unit tests for grouping font faces into families (pure; names compare through fileio.c's helpers)
add_executable(test_fontlist test_fontlist.c "${PROJECT_SOURCE_DIR}/src/fontlist.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_fontlist PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_fontlist)
add_test(NAME fontlist COMMAND test_fontlist)

# Unit tests for the bindings model: lists, the safety floor, confirmation and capture (pure)
add_executable(test_bindings test_bindings.c "${PROJECT_SOURCE_DIR}/src/bindings.c" "${PROJECT_SOURCE_DIR}/src/inidoc.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_bindings PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME bindings COMMAND test_bindings)

# Unit tests for the folder browser's model, over a pretend file system
add_executable(test_browser test_browser.c "${PROJECT_SOURCE_DIR}/src/browser.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_browser PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_browser)
add_test(NAME browser COMMAND test_browser)

# Unit tests for the installed apps' list: the .desktop reader, the rules that leave apps out, one app
# found twice, the order, the filter, the data folders and an Exec line's field codes (pure; names compare
# through fileio.c's helpers)
add_executable(test_applist test_applist.c "${PROJECT_SOURCE_DIR}/src/applist.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_applist PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_applist)
add_test(NAME applist COMMAND test_applist)

# Unit tests for plating an app's own icon, its file's name and its folder (plate.c draws on SDL3 surfaces
# and saves through SDL3_image; fileio.c makes the folders). png_roundtrip runs the same program's PNG half:
# the build's SDL3_image writes a PNG it reads back, pixel for pixel
add_executable(test_plate test_plate.c "${PROJECT_SOURCE_DIR}/src/plate.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_plate PRIVATE "${PROJECT_SOURCE_DIR}/src")
target_link_libraries(test_plate SDL3_image::SDL3_image SDL3::SDL3)
link_fileio(test_plate)
add_test(NAME plate COMMAND test_plate)
add_test(NAME png_roundtrip COMMAND test_plate png)

# Unit tests for finding a Linux app's own icon from its Icon= value, over a fixture tree (pure)
add_executable(test_iconfind test_iconfind.c "${PROJECT_SOURCE_DIR}/src/iconfind.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_iconfind PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_iconfind)
add_test(NAME iconfind COMMAND test_iconfind)

# The allocation-failure proof: every allocation in the pure modules made to fail in turn
# (colorpick.c allocates nothing; settings.c names colors through it, and desktops through mediakeys.c,
# which allocates nothing either)
add_executable(test_alloc test_alloc.c "${PROJECT_SOURCE_DIR}/src/alloc.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/inidoc.c" "${PROJECT_SOURCE_DIR}/src/config_save.c" "${PROJECT_SOURCE_DIR}/src/browser.c"
  "${PROJECT_SOURCE_DIR}/src/settings.c" "${PROJECT_SOURCE_DIR}/src/layout.c" "${PROJECT_SOURCE_DIR}/src/listpick.c"
  "${PROJECT_SOURCE_DIR}/src/fontlist.c" "${PROJECT_SOURCE_DIR}/src/bindings.c" "${PROJECT_SOURCE_DIR}/src/colorpick.c"
  "${PROJECT_SOURCE_DIR}/src/menuedit.c" "${PROJECT_SOURCE_DIR}/src/osk.c" "${PROJECT_SOURCE_DIR}/src/mediakeys.c")
target_include_directories(test_alloc PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_alloc)
if (UNIX)
  target_link_libraries(test_alloc m)
endif ()
add_test(NAME alloc COMMAND test_alloc)
target_sources(test_alloc PRIVATE "${PROJECT_SOURCE_DIR}/src/applist.c")   # 3c Task 7: the installed apps' list
target_sources(test_alloc PRIVATE "${PROJECT_SOURCE_DIR}/src/iconfind.c")   # 3c Task 9: the Linux icon lookup
target_sources(test_alloc PRIVATE "${PROJECT_SOURCE_DIR}/src/icongrid.c")   # 3c Task 13: the library grid

# A function to link inih the way the launcher does
function(link_inih target)
  if (UNIX)
    target_link_libraries(${target} PkgConfig::INIH)
  else ()
    target_link_libraries(${target} ${INIH})
    target_include_directories(${target} PRIVATE ${INIH_INCLUDE_DIR})
  endif ()
endfunction()

# Unit tests for the icon library's manifest reader. library.c must stay free of SDL, so it links with inih alone.
add_executable(test_library test_library.c "${PROJECT_SOURCE_DIR}/src/library.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_library PRIVATE "${PROJECT_SOURCE_DIR}/src")
target_compile_definitions(test_library PRIVATE LIBRARY_FIXTURES="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/library")
link_inih(test_library)
link_fileio(test_library)
add_test(NAME library COMMAND test_library)

# Every generic icon in the shipped library must parse with nanosvg, the launcher's own SVG parser
add_executable(test_library_svg test_library_svg.c)
target_include_directories(test_library_svg PRIVATE "${PROJECT_SOURCE_DIR}/src")
# Vendored, so a system include, as the launcher has it: compilers do not warn about its code
target_include_directories(test_library_svg SYSTEM PRIVATE "${PROJECT_SOURCE_DIR}/src/external")
target_compile_definitions(test_library_svg PRIVATE LIBRARY_ROOT="${PROJECT_SOURCE_DIR}/assets/icons/library")
link_inih(test_library_svg)
if (UNIX)
  target_link_libraries(test_library_svg m)
endif ()
add_test(NAME library_svg COMMAND test_library_svg)

# Unit tests for matching an app's name to a library icon (pure), and the shipped manifest's aliases,
# read through library.c, which reads it with inih
add_executable(test_iconmatch test_iconmatch.c "${PROJECT_SOURCE_DIR}/src/iconmatch.c" "${PROJECT_SOURCE_DIR}/src/library.c"
  "${PROJECT_SOURCE_DIR}/src/fileio.c" "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_iconmatch PRIVATE "${PROJECT_SOURCE_DIR}/src")
target_compile_definitions(test_iconmatch PRIVATE LIBRARY_ROOT="${PROJECT_SOURCE_DIR}/assets/icons/library")
link_inih(test_iconmatch)
link_fileio(test_iconmatch)
add_test(NAME iconmatch COMMAND test_iconmatch)

# Unit tests for the library grid's model: its groups, its filter and its arrows (pure)
add_executable(test_icongrid test_icongrid.c "${PROJECT_SOURCE_DIR}/src/icongrid.c" "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_icongrid PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME icongrid COMMAND test_icongrid)

# Unit test 14: the window a background needs and the renderers that may draw it (pure, linked alone)
add_executable(test_winplan test_winplan.c "${PROJECT_SOURCE_DIR}/src/winplan.c")
target_include_directories(test_winplan PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME winplan COMMAND test_winplan)

# The built SDL_ttf shapes text with HarfBuzz (spec section 9, test 5); it needs no window or GPU
add_executable(test_harfbuzz test_harfbuzz.c)
target_link_libraries(test_harfbuzz SDL3_ttf::SDL3_ttf SDL3::SDL3)
add_test(NAME harfbuzz COMMAND test_harfbuzz)

# The Windows exe carries the Vulkan fix of the sdl3 overlay port (spec section 9, test 13). The control
# runs the same script on an exe that links no SDL and must report the string missing, so a script
# that passed anything would show; it passes on that message only, not on any other failure
if (WIN32)
  add_test(NAME vulkan_fix COMMAND ${CMAKE_COMMAND} "-DEXE=$<TARGET_FILE:${EXECUTABLE_TITLE}>"
           -P "${CMAKE_CURRENT_SOURCE_DIR}/check_vulkan_fix.cmake")
  add_test(NAME vulkan_fix_control COMMAND ${CMAKE_COMMAND} "-DEXE=$<TARGET_FILE:test_layout>"
           -P "${CMAKE_CURRENT_SOURCE_DIR}/check_vulkan_fix.cmake")
  # CMake wraps a long error at a space, wherever the exe's path puts the 80th column, so any
  # whitespace may stand between the message's words
  string(REPLACE " " "[ \t\r\n]+" missing_fix "lacks the Vulkan fix's error string")
  set_tests_properties(vulkan_fix_control PROPERTIES PASS_REGULAR_EXPRESSION "${missing_fix}")
endif ()

# The shell's AppsFolder on the runner (3c Task 8): the scan lists apps through COM, an app's image comes
# at 256 px, and the scan's thread does the same with COM started on it. Windows only; it links the scan
# and its list without the launcher (the shell and COM through link_fileio(); IShellItem2::GetString is a
# COM method, so no propsys)
if (WIN32)
  add_executable(test_appsfolder test_appsfolder.c "${PROJECT_SOURCE_DIR}/src/platform/appsfolder_win32.c"
    "${PROJECT_SOURCE_DIR}/src/appscan.c" "${PROJECT_SOURCE_DIR}/src/applist.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
    "${PROJECT_SOURCE_DIR}/src/alloc.c")
  target_include_directories(test_appsfolder PRIVATE "${PROJECT_SOURCE_DIR}/src")
  target_link_libraries(test_appsfolder SDL3::SDL3 gdi32 user32)
  link_fileio(test_appsfolder)
  add_test(NAME appsfolder COMMAND test_appsfolder)
endif ()

# Unit tests for the key codes config.ini stores (SDL2's numbering) against the codes keys send on SDL3 (pure)
add_executable(test_keycodes test_keycodes.c "${PROJECT_SOURCE_DIR}/src/keycodes.c")
target_include_directories(test_keycodes PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME keycodes COMMAND test_keycodes)

# Unit tests for the media-keys codec: the desktops' key names, Plasma's key sequences as text, whether a
# value holds a key, the saved shortcuts merged with the desktop's, the values config.ini cannot hold, and the [Desktop Keys] edits (pure; the edits are
# saved through config_save.c, as the settings screen saves them)
add_executable(test_mediakeys test_mediakeys.c "${PROJECT_SOURCE_DIR}/src/mediakeys.c"
  "${PROJECT_SOURCE_DIR}/src/config_save.c" "${PROJECT_SOURCE_DIR}/src/inidoc.c" "${PROJECT_SOURCE_DIR}/src/fileio.c"
  "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_mediakeys PRIVATE "${PROJECT_SOURCE_DIR}/src")
link_fileio(test_mediakeys)
add_test(NAME mediakeys COMMAND test_mediakeys)

# The Linux media-key backend (src/platform/mediakeys_unix.c): gsettings through a fake the test puts on the
# PATH, kglobalaccel's messages without a bus, no session bus, and the test seam's file. The test includes the
# backend, so its helpers are reached too, and stands in for util.c's copy_string(). Linux only
if (UNIX)
  add_executable(test_mediakeys_unix test_mediakeys_unix.c "${PROJECT_SOURCE_DIR}/src/mediakeys.c")
  target_include_directories(test_mediakeys_unix PRIVATE "${PROJECT_SOURCE_DIR}/src")
  target_compile_definitions(test_mediakeys_unix PRIVATE STREAMFLEX_TEST_HOOKS)
  target_link_libraries(test_mediakeys_unix SDL3::SDL3 PkgConfig::DBUS)
  add_test(NAME mediakeys_unix COMMAND test_mediakeys_unix)
endif ()

# Unit tests for the rule a launched app is judged by (src/platform/unix.h): a launch that failed against a shell
# that still runs. Linux only
if (UNIX)
  add_executable(test_launch test_launch.c)
  target_include_directories(test_launch PRIVATE "${PROJECT_SOURCE_DIR}/src")
  add_test(NAME launch COMMAND test_launch)
endif ()

# 3b's bindings fixtures load to the bindings they held, and their codes read as the same keys on SDL3
add_executable(test_bindings_fixtures test_bindings_fixtures.c "${PROJECT_SOURCE_DIR}/src/bindings.c"
  "${PROJECT_SOURCE_DIR}/src/inidoc.c" "${PROJECT_SOURCE_DIR}/src/fileio.c" "${PROJECT_SOURCE_DIR}/src/alloc.c"
  "${PROJECT_SOURCE_DIR}/src/keycodes.c")
target_include_directories(test_bindings_fixtures PRIVATE "${PROJECT_SOURCE_DIR}/src")
target_compile_definitions(test_bindings_fixtures PRIVATE FIXTURES="${CMAKE_CURRENT_SOURCE_DIR}/headless/fixtures")
link_fileio(test_bindings_fixtures)
add_test(NAME bindings_fixtures COMMAND test_bindings_fixtures)

# Unit test 3: the built SDL has its Vulkan renderer. It links SDL3 as the launcher does (Task 1.1's
# target name), and needs no GPU, so it runs on Windows too, where a missing sdl3[vulkan] fails it.
add_executable(test_render_drivers test_render_drivers.c)
target_include_directories(test_render_drivers PRIVATE "${PROJECT_SOURCE_DIR}/src")
target_link_libraries(test_render_drivers SDL3::SDL3)
add_test(NAME render_drivers COMMAND test_render_drivers)

# Unit tests for the VSync watch: a renderer that reports VSync but presents faster than the display
# is found by measurement (spec section 3; pure, linked alone)
add_executable(test_vsyncwatch test_vsyncwatch.c "${PROJECT_SOURCE_DIR}/src/vsyncwatch.c")
target_include_directories(test_vsyncwatch PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME vsyncwatch COMMAND test_vsyncwatch)

# Unit test 11: the manifest asks for per-monitor v2, read from the source on every platform
add_test(NAME manifest_dpi COMMAND ${CMAKE_COMMAND} -DMANIFEST=${PROJECT_SOURCE_DIR}/config/${EXECUTABLE_TITLE}.manifest.in
         -P ${CMAKE_CURRENT_SOURCE_DIR}/check_manifest.cmake)

# The job table behind parallel icon decode (spec section 8): SDL's threads and atomics, no image code.
# The test hook that keeps every thread from starting is built into this target alone.
add_executable(test_iconload test_iconload.c "${PROJECT_SOURCE_DIR}/src/iconload.c")
target_include_directories(test_iconload PRIVATE "${PROJECT_SOURCE_DIR}/src")
target_compile_definitions(test_iconload PRIVATE STREAMFLEX_TEST_HOOKS)
target_link_libraries(test_iconload SDL3::SDL3)
add_test(NAME iconload COMMAND test_iconload)

# Unit tests 6 and 7's pure half (spec section 9): the fallback fonts' rules, linked alone
add_executable(test_fontrules test_fontrules.c "${PROJECT_SOURCE_DIR}/src/fontrules.c")
target_include_directories(test_fontrules PRIVATE "${PROJECT_SOURCE_DIR}/src")
add_test(NAME fontrules COMMAND test_fontrules)

# Unit test 7's real half: font sets over SDL_ttf and the bundled fonts. The test stands in for
# fontcand.c's candidates and for the launcher's log, so no system font is read
add_executable(test_fontset test_fontset.c "${PROJECT_SOURCE_DIR}/src/fontset.c" "${PROJECT_SOURCE_DIR}/src/fontrules.c"
  "${PROJECT_SOURCE_DIR}/src/fileio.c" "${PROJECT_SOURCE_DIR}/src/alloc.c")
target_include_directories(test_fontset PRIVATE "${PROJECT_SOURCE_DIR}/src")
target_compile_definitions(test_fontset PRIVATE FONTSET_TEST_FONTS="${PROJECT_SOURCE_DIR}/assets/fonts"
  FONTSET_TEST_FIXTURES="${CMAKE_CURRENT_SOURCE_DIR}/fixtures/fonts")
target_link_libraries(test_fontset SDL3_ttf::SDL3_ttf SDL3::SDL3)
link_fileio(test_fontset)
add_test(NAME fontset COMMAND test_fontset)

# The fallback candidates: fontconfig's sort over a fixture file on Linux (its one folder is the
# bundled fonts, its cache the test's own), the runner's Fonts registry key on Windows. The test stands
# in for find_default_font() and the launcher's log
add_executable(test_fontcand test_fontcand.c "${PROJECT_SOURCE_DIR}/src/fontcand.c" "${PROJECT_SOURCE_DIR}/src/fontrules.c")
target_include_directories(test_fontcand PRIVATE "${PROJECT_SOURCE_DIR}/src")
target_compile_definitions(test_fontcand PRIVATE FONTCAND_TEST_FONTS="${PROJECT_SOURCE_DIR}/assets/fonts")
target_link_libraries(test_fontcand SDL3_ttf::SDL3_ttf SDL3::SDL3)
add_test(NAME fontcand COMMAND test_fontcand)
if (UNIX)
  target_link_libraries(test_fontcand Fontconfig::Fontconfig)
  file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/fontcand-fonts.conf"
    "<?xml version=\"1.0\"?>\n<!DOCTYPE fontconfig SYSTEM \"urn:fontconfig:fonts.dtd\">\n<fontconfig>\n"
    "  <dir>${PROJECT_SOURCE_DIR}/assets/fonts</dir>\n"
    "  <cachedir>${CMAKE_CURRENT_BINARY_DIR}/fontcand-cache</cachedir>\n</fontconfig>\n")
  set_tests_properties(fontcand PROPERTIES ENVIRONMENT "FONTCONFIG_FILE=${CMAKE_CURRENT_BINARY_DIR}/fontcand-fonts.conf")
else ()
  target_link_libraries(test_fontcand advapi32)
endif ()
