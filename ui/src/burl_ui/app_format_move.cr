require "raylib-cr/raygui"
require "./app"
require "./footer"

module Burl
  module UI
    class App
      # Plan 1507, DEVICON (Paul, 2026-12-06: burl dev "opens anything, but
      # asks before it moves a notebook to a newer format"; the dialog is
      # REVIEW 2253's frame).
      #
      # burl dev is a build of master installed beside burl. Opening a
      # notebook in an older format moves it to this build's, and the move
      # is one way: on 2026-11-18 a build of master moved burl.burl from v33
      # to v34 and left every installed burl unable to write it. So before
      # burl dev opens a file whose format is behind its own, it says so and
      # waits. The installed burl (`DEV` false) never asks.
      #
      # The question stands in front of an open the way a running export
      # does (`#switch_waits_for_exports?`): the caller hands over the whole
      # action it was doing, and *Move to the newer format* runs it again
      # with this path agreed. A caller that does more after the open -- a
      # link that then goes to its note, an import that then pulls -- asks
      # first itself, so what runs again is all of it.
      #
      # Cancel opens nothing, puts back the mode the open came from, and
      # says in the status line that the file stays as it was.
      record FormatMoveAsk, path : String, from : Int64, resume : Proc(Nil), back : Mode

      FORMAT_MOVE_W        = 600
      FORMAT_MOVE_H        = 300
      FORMAT_MOVE_PAD      =  28
      FORMAT_MOVE_AGREE_W  = 230
      FORMAT_MOVE_CANCEL_W = 100
      FORMAT_MOVE_BUTTON_H =  36
      FORMAT_MOVE_TEXT     =  14
      FORMAT_MOVE_LINE_H   =  22

      FORMAT_MOVE_AGREE  = "Move to the newer format"
      FORMAT_MOVE_CANCEL = "Cancel"

      @format_move : FormatMoveAsk? = nil
      # Paths agreed to, each only while its open runs again.
      @format_move_agreed = Set(String).new
      # Whether this window asks at all: burl dev does and burl does not
      # (`DEV`, baked in at compile time). A property so a spec, which is
      # never built as burl dev, can ask the question of a real file and
      # prove what Cancel leaves on disk (format_move_spec.cr).
      property? asks_before_format_move : Bool = DEV

      private def format_move_actions : Hash(String, Proc(Nil))
        verb_table({
          "format-move-agree"  => -> { agree_format_move!; nil },
          "format-move-cancel" => -> { cancel_format_move!; nil },
        } of String => Proc(Nil))
      end

      # The file's format (`PRAGMA user_version`) when it is older than this
      # build's, or nil: newer, the same, not a notebook, or not there. nil
      # leaves the open to say what is wrong, as it always has.
      #
      # Read through a read-only reader that does not migrate or checkpoint,
      # so asking changes nothing on disk.
      def self.format_behind(path : String) : Int64?
        return nil unless File.file?(path)
        reader = Burl::Database.open_reader(path, query_only: true, checkpoint_on_close: false, read_only: true)
        begin
          version = reader.db.scalar("PRAGMA user_version").as(Int64)
          version < Burl::Migrate::CURRENT_VERSION ? version : nil
        ensure
          reader.close
        end
      rescue
        nil
      end

      # Does burl dev ask before it opens `path`? True when it is asking
      # now, and then `resume` runs if the person agrees. Always false in
      # burl, and for a path agreed to, whose open is the one running again.
      def format_move_asks?(path : String, &resume : -> Nil) : Bool
        return false unless asks_before_format_move?
        ask_format_move?(path, resume)
      end

      # Does a launch with `path` start untitled and ask, rather than open it?
      # Only in burl dev (`asks`), and only for a file behind this build.
      # `ui.cr` decides with this before it opens anything.
      def self.launch_asks?(path : String?, asks : Bool = DEV) : Bool
        asks && !path.nil? && !format_behind(path).nil?
      end

      # The launch's open of a notebook behind this build: burl dev starts
      # on an untitled notebook and asks, and agreeing opens the file.
      def ask_format_move_at_launch!(path : String) : Nil
        ask_format_move?(path, -> { open_database!(path); nil })
      end

      private def ask_format_move?(path : String, resume : Proc(Nil)) : Bool
        full = File.expand_path(path)
        return false if @format_move_agreed.includes?(full)
        # One question at a time: a second open while one is asked is
        # dropped rather than stacked behind it.
        return true if @format_move
        from = App.format_behind(full) || return false
        ask!(full, from, resume)
        true
      end

      # A menu or the file browser the open came from is not put back: it
      # has closed, and Cancel returns to the tree.
      private def ask!(path : String, from : Int64, resume : Proc(Nil)) : Nil
        back = @mode.file_menu? || @mode.file_browser? ? Mode::Tree : @mode
        @format_move = FormatMoveAsk.new(path, from, resume, back)
        enter_format_move_mode!
      end

      # The `format-move-ask` script step: the question about an older
      # notebook, without one on disk, so a scenario can draw it in a build
      # that is not burl dev. Agreeing opens nothing. The path is fixed, not
      # beside the scenario's notebook, whose directory is new each run and
      # would move the golden's pixels.
      def script_format_move_ask! : Nil
        ask!("/home/you/notes/older.burl", Burl::Migrate::CURRENT_VERSION.to_i64 - 1, -> { nil })
      end

      private def agree_format_move! : Nil
        ask = @format_move || return
        @format_move = nil
        leave_format_move_mode!(ask.back)
        @format_move_agreed << ask.path
        begin
          ask.resume.call
        rescue ex
          STDERR.puts "burl: could not open #{ask.path}: #{ex.class}: #{ex.message}"
          say_status!(open_failure_text(ask.path, ex))
        ensure
          @format_move_agreed.delete(ask.path)
        end
      end

      private def cancel_format_move! : Nil
        ask = @format_move || return
        @format_move = nil
        leave_format_move_mode!(ask.back)
        say_status!("#{File.basename(ask.path)} was not opened, and stays in format #{ask.from}.")
      end

      # --- text ------------------------------------------------------------

      def format_move_title(ask : FormatMoveAsk) : String
        "Move #{File.basename(ask.path)} to a newer format?"
      end

      # The two paragraphs of the frame, in order.
      def format_move_paragraphs(ask : FormatMoveAsk) : Array(String)
        name = File.basename(ask.path)
        to = Burl::Migrate::CURRENT_VERSION
        [
          "#{name} is in format #{ask.from}. burl dev uses format #{to}, and it can " \
          "only open the notebook after moving it to format #{to}.",
          "You can't move it back, and an older burl may not be able to save changes to it afterward.",
        ]
      end

      # The question as drawn, for the render manifest
      # (`app_manifest_pickers.cr`).
      private def format_move_manifest(j : JSON::Builder) : Nil
        ask = @format_move || return
        j.field "format_move" do
          j.object do
            j.field "title", format_move_title(ask)
            j.field "paragraphs" do
              j.array { format_move_paragraphs(ask).each { |line| j.string line } }
            end
            j.field "path", ask.path
          end
        end
      end

      # --- geometry --------------------------------------------------------

      def format_move_bounds : Tuple(Int32, Int32, Int32, Int32)
        w = {FORMAT_MOVE_W, @window_w - 2 * FILE_BROWSER_MARGIN}.min
        h = {FORMAT_MOVE_H, content_h - 2 * FILE_BROWSER_MARGIN}.min
        {(@window_w - w) // 2, (content_h - h) // 2, w, h}
      end

      private def format_move_button(index : Int32) : Raylib::Rectangle
        x, y, _, h = format_move_bounds
        bx = index.zero? ? x + FORMAT_MOVE_PAD : x + FORMAT_MOVE_PAD + FORMAT_MOVE_AGREE_W + 14
        bw = index.zero? ? FORMAT_MOVE_AGREE_W : FORMAT_MOVE_CANCEL_W
        Raylib::Rectangle.new(x: bx.to_f32, y: (y + h - FORMAT_MOVE_PAD - FORMAT_MOVE_BUTTON_H).to_f32,
          width: bw.to_f32, height: FORMAT_MOVE_BUTTON_H.to_f32)
      end

      # --- input -----------------------------------------------------------

      private def update_format_move : Nil
        dispatch_keys(Keys::Chain::FormatMoveCommit) { |row| fire!(row); true }
      end

      # --- drawing ---------------------------------------------------------

      # The frame dims the whole window behind the box. No panel here draws
      # outside its own region, and the render rules hold every panel to
      # that, so the box stands out as Held forks' question does: a muted
      # edge one pixel outside its outline.
      private def draw_format_move : Nil
        ask = @format_move || return
        x, y, w, h = format_move_bounds
        Raylib.draw_rectangle(x - 1, y - 1, w + 2, h + 2, Palette.muted)
        Raylib.draw_rectangle(x, y, w, h, Palette.background)
        draw_thin_outline(x, y, w, h, file_browser_border_color)
        record_thin_outline("panel.format_move.border", x, y, w, h)
        left = x + FORMAT_MOVE_PAD
        text_w = w - 2 * FORMAT_MOVE_PAD
        title = Footer.truncate(format_move_title(ask), text_w) { |s| measure_text(s, MENU_FONT_SIZE + 2, Fonts::Face::Bold) }
        draw_text(title, left, y + 26, MENU_FONT_SIZE + 2, Chrome.ink, Fonts::Face::Bold)
        row = y + 70
        format_move_paragraphs(ask).each do |paragraph|
          Footer.wrap(paragraph, text_w, 3) { |s| measure_text(s, FORMAT_MOVE_TEXT) }.each do |line|
            draw_text(line, left, row, FORMAT_MOVE_TEXT, Chrome.ink)
            row += FORMAT_MOVE_LINE_H
          end
          row += 14
        end
        path = Footer.truncate(ask.path, text_w) { |s| measure_text(s, MENU_FONT_SIZE - 4) }
        draw_text(path, left, row, MENU_FONT_SIZE - 4, Palette.muted)
        if Raygui.button(format_move_button(0), FORMAT_MOVE_AGREE) != 0
          @actions["format-move-agree"].call
        elsif Raygui.button(format_move_button(1), FORMAT_MOVE_CANCEL) != 0
          @actions["format-move-cancel"].call
        end
      end
    end
  end
end
