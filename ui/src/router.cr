# burl-router: the window beside the router service (plan 1629, ROUTER-4;
# ADR-0058). It lists the notebooks the router serves and changes the
# list, by asking the service over its control socket. It is built from
# burl-ui's theme, palette, chrome and fonts and the two widget shards,
# and it names neither `App` nor the serve tree: `router_require_spec.cr`
# reads this file and `burl_ui/router_*.cr` and fails when one of them
# reaches either (ADR-0034 §6, amended 2026-11-21).
require "raylib-cr"
require "raylib-cr/raygui"
require "raylib-widgets/button"
require "raylib-compose"
require "burl-backend/burl"
require "burl-backend/burl/router/control"
require "./burl_ui/settings"
require "./burl_ui/theme"
require "./burl_ui/palette"
require "./burl_ui/chrome"
require "./burl_ui/fonts"

module Burl
  module UI
    module RouterWindow
      TITLE = "burl router"

      # The person's chosen scheme, as `App#settings_theme` resolves it, so
      # the window is drawn in the palette they picked for burl-ui.
      def self.theme(settings : Settings) : Theme
        id = settings.theme
        return Theme.find?(id) || Theme.default unless id == Theme::CUSTOM_ID
        Theme.restore(settings.custom_theme_parent, settings.custom_theme_hexes,
          settings.custom_theme_burl01_hex, settings.custom_theme_burl02_hex,
          settings.custom_theme_behaviour)
      end

      def self.run : Nil
        settings = Settings.load
        Raylib.init_window(640, 480, TITLE)
        Raylib.set_target_fps(60)
        Palette.current = theme(settings)
        font = Fonts.load
        until Raylib.close_window?
          Raylib.begin_drawing
          Raylib.clear_background(Palette.background)
          Raylib.draw_text_ex(font, TITLE, Raylib::Vector2.new(x: 16_f32, y: 16_f32), 20_f32, 1_f32, Palette.heading)
          Raylib.draw_line(0, 48, 640, 48, Chrome.rule)
          Raylib.end_drawing
        end
        Raylib.close_window
      end
    end
  end
end

Burl::UI::RouterWindow.run
