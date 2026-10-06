require "./app"

module Burl
  module UI
    class App
      # Plan 185 S2d's core: typing a remark under a line (frames C3 and
      # C5, approved 2026-10-04). The card it sits in is S2c's
      # (`app_annotations.cr`, lane-ann2c); this file is the editor, its
      # keys, its clicks, and the write.
      #
      # ## What was ruled
      #
      # - **One way to add** (Paul, 2026-10-04): every open card ends in
      #   `+ add remark`, which is replaced in place by this editor and
      #   **[add] / [cancel]**; Ctrl+Enter and Esc are their shortcuts,
      #   never the only way. A first remark opens the same card titled
      #   "new remark" with the editor already focused (C5).
      # - **Enter is a newline.** The editor wraps at the card's inner
      #   width and grows with its content, from two rows, capped at the
      #   pane (`content_h - 4`), after which it scrolls inside itself --
      #   the 2026-09-25 panel rules, moved inline.
      # - **[cancel] and Esc discard** the draft (coordinator, 2026-10-06,
      #   from C3: "cancel means cancel"). Cancelling an empty editor on a
      #   line with no remarks closes the card and leaves no mark (C5).
      # - **A click outside hands focus back and keeps the draft** -- the
      #   editor stays open, unfocused, in its card; a click back in
      #   refocuses it. **Leaving the note keeps a non-empty draft** for
      #   the session, keyed by line id, and it comes back when that
      #   line's editor opens again; an empty one is dropped. Nothing is
      #   written until [add] (coordinator, 2026-10-06, on Paul's ruling
      #   for the question field's draft).
      # - **Author is `DeviceId.current`** (Paul, 2026-10-05).
      #
      # ## The invariant
      #
      # While a remark has the keyboard (`Mode::EditRemark`), nothing
      # moves the body's caret or edits its buffer. The mode is the
      # mechanism: the frame dispatch sends `EditRemark` to
      # `#update_edit_remark` and never to `#update_edit_body`
      # (app_kit.cr), and the shared input core's `input_*` arms
      # (app_body.cr) aim at this editor. What the mode does NOT cover by
      # itself is a body mutation guarded by `#editing_body?`, which is
      # true here so the edit view keeps drawing; there were two
      # (`#indent_body_lines!`, `#outdent_body_lines!`), and each now asks
      # for this mode first. `remark_editor_spec.cr` drives every one of
      # these with a spy or a buffer comparison, and each was shown red
      # under a mutant.

      # The editor's box, inside the rectangle S2c's card gives it: the
      # text inset, the button row under the text, and the two buttons
      # (C3: [add] 444-484, [cancel] 492-556, 20 high).
      REMARK_PAD        =  6
      REMARK_MIN_ROWS   =  2
      REMARK_BUTTON_H   = 20
      REMARK_ADD_W      = 40
      REMARK_BUTTON_GAP =  8
      REMARK_CANCEL_W   = 64

      @remark_editor : RaylibWidgets::TextEditor = RaylibWidgets::TextEditor.new
      # The line the open editor belongs to, focused or not; nil when no
      # editor is open.
      @remark_line : String? = nil
      # Session drafts, by line id (the ruling above). Never written.
      @remark_drafts = {} of String => String
      # The first wrapped row shown once the editor is past its cap.
      @remark_top = 0
      # Why the last [add] wrote nothing, while the editor still holds
      # the text.
      @remark_notice : String? = nil

      def remark_editing? : Bool
        @mode == Mode::EditRemark
      end

      def remark_editing_line : String?
        @remark_line
      end

      def remark_notice : String?
        @remark_notice
      end

      # **The seam with S2c**, and a STUB until it lands: the editor's box
      # (x, y, w, h, window pixels) inside the card hung under `line_id`,
      # or nil when that line has no open card or it is scrolled off.
      # S2c's card defines the real one; at integration this stub is
      # DELETED -- two definitions would compile, and the later file
      # would silently win.
      def remark_editor_rect(line_id : String) : {Int32, Int32, Int32, Int32}?
        nil
      end

      # **The other half of the seam**: how many whole rows the card's slot
      # needs for the editor -- its wrapped text, at least two, capped at
      # the pane, plus the button row -- or 0 when no editor is open,
      # which is when the card shows `+ add remark` instead.
      def remark_editor_rows(width : Int32) : Int32
        return 0 unless @remark_line
        remark_text_rows(width) + 1
      end

      private def remark_text_rows(width : Int32) : Int32
        cap = {(content_h - 4) // ROW_HEIGHT - 1, 1}.max
        remark_row_positions(width).size.clamp(REMARK_MIN_ROWS, {cap, REMARK_MIN_ROWS}.max)
      end

      # Every wrapped row of the editor as `{logical_row, from, to}`: the
      # ONE wrap the drawing, the caret's row moves and a click all read
      # (`#guidance_row_positions`' rule). By the editor's rows rather
      # than `text.each_line`, which drops the empty last line a newline
      # just made -- the line the caret is on.
      def remark_row_positions(width : Int32) : Array(Tuple(Int32, Int32, Int32))
        inner = {width - 2 * REMARK_PAD, 1}.max
        size = @settings.font_size
        out = [] of Tuple(Int32, Int32, Int32)
        @remark_editor.line_count.times do |row|
          spans = wrap_source_rows(@remark_editor.line(row), inner, size)
          spans = [{0, 0}] if spans.empty?
          spans.each { |from, to| out << {row, from, to} }
        end
        out
      end

      # [add] and [cancel], laid out on the button row as C3 draws them.
      def remark_button_rects(line_id : String) : { {Int32, Int32, Int32, Int32}, {Int32, Int32, Int32, Int32} }?
        x, y, _, h = remark_editor_rect(line_id) || return nil
        by = y + h - ROW_HEIGHT + (ROW_HEIGHT - REMARK_BUTTON_H) // 2
        add = {x, by, REMARK_ADD_W, REMARK_BUTTON_H}
        cancel = {x + REMARK_ADD_W + REMARK_BUTTON_GAP, by, REMARK_CANCEL_W, REMARK_BUTTON_H}
        {add, cancel}
      end

      # --- the transitions ------------------------------------------------

      # Opens (or refocuses) the editor under `line_id`, with that line's
      # session draft if it has one. Only from the body's edit view: the
      # card's `+ add remark` and the gutter's `+` both live there.
      def begin_remark!(line_id : String) : Nil
        return unless @body_note_id
        return unless @mode == Mode::EditBody || @mode == Mode::EditRemark
        if @remark_line != line_id
          park_remark!
          @remark_editor = RaylibWidgets::TextEditor.new(@remark_drafts[line_id]? || "")
          last = @remark_editor.line_count - 1
          @remark_editor.move_to(RaylibWidgets::TextEditor::Pos.new(row: last, col: @remark_editor.line(last).size))
          @remark_line = line_id
          @remark_top = 0
          @remark_notice = nil
        end
        @mode = Mode::EditRemark
      end

      # The gutter's `+` on a line the database may not know yet: a line
      # typed since the last flush has no id, and `Notes#annotate` refuses
      # a line that is not in `blocks`. The flush mints it.
      def begin_remark_at_row!(row : Int32) : Nil
        return if row < 0 || row >= @body_editor.line_count
        flush_body! if @body_editor.line_id(row).nil?
        id = @body_editor.line_id(row) || return
        begin_remark!(id)
      end

      # A click outside: the keyboard goes back to the body, the editor
      # stays open with its text.
      def blur_remark! : Nil
        @mode = Mode::EditBody if @mode == Mode::EditRemark
      end

      # [cancel] and Esc: the draft is discarded. On a line with no
      # remarks the card was opened for this editor alone, so it closes
      # with it (C5).
      def cancel_remark! : Nil
        line = @remark_line || return
        @remark_drafts.delete(line)
        close_remark_editor!
        close_remark_card!(line) unless line_has_remarks?(line)
      end

      # [add] and Ctrl+Enter. True when the remark was written. A refusal
      # keeps the editor open with the text in it and says why.
      def commit_remark! : Bool
        line = @remark_line || return false
        note_id = @body_note_id || return false
        text = @remark_editor.text
        if text.strip.empty?
          @remark_notice = "remark not added: it is empty"
          return false
        end
        begin
          # The backend snapshots the line's text inside `annotate`, so
          # the body is flushed first: what was annotated is what is on
          # screen, not the last autosave. Unconditionally -- the flush
          # merges line by line and an unchanged line costs nothing, and
          # the autosaver's dirty flag is set by the frame's end-of-frame
          # compare, which is a clock this should not depend on.
          flush_body!
          @notes.annotate(note_id, line, text, Burl::DeviceId.current)
        rescue ex : Burl::Annotations::Error | Burl::NewerFileRefused | Burl::HeldElsewhereRefused
          @remark_notice = "remark not added: #{ex.message} - your text is kept"
          return false
        end
        @remark_drafts.delete(line)
        close_remark_editor!
        true
      end

      # Leaving the note, or opening another line's editor: a non-empty
      # draft is kept for the session, an empty one dropped.
      def park_remark! : Nil
        line = @remark_line || return
        text = @remark_editor.text
        if text.strip.empty?
          @remark_drafts.delete(line)
        else
          @remark_drafts[line] = text
        end
        close_remark_editor!
      end

      private def close_remark_editor! : Nil
        @remark_line = nil
        @remark_editor = RaylibWidgets::TextEditor.new
        @remark_top = 0
        @remark_notice = nil
        @mode = Mode::EditBody if @mode == Mode::EditRemark
      end

      private def line_has_remarks?(line : String) : Bool
        note_id = @body_note_id || return false
        @notes.annotations(note_id).any? { |a| a.line_stable_id == line && !a.retired? }
      end

      # **A stub until S2c**: closes the card hung under `line` (S2c's
      # `close_remark_card!`). Deleted at integration, as above.
      def close_remark_card!(line : String) : Nil
      end

      # **A stub until S2c**: the line whose card's `+ add remark` row is
      # under the point (S2c's `remark_add_line_at`). Deleted at
      # integration, as above.
      def remark_add_line_at(px : Int32, py : Int32) : String?
        nil
      end

      # The line a press in the body's edit view opens a remark editor
      # for: a card's `+ add remark` row, or back into the editor a click
      # outside left open (unfocused). Nil for every other pixel.
      def remark_press_line(px : Int32, py : Int32) : String?
        if (line = @remark_line) && remark_at?(px, py)
          return line
        end
        remark_add_line_at(px, py)
      end

      # --- the frame --------------------------------------------------------

      # The frame's input while a remark has the keyboard. The shortcuts
      # first, then a press (classified by `PressRoute.remark_press`),
      # then the shared input core, whose `input_*` arms aim here.
      private def update_edit_remark : Nil
        line = @remark_line
        unless line && @body_note_id
          close_remark_editor!
          return
        end
        if Raylib::KeyboardKey::Escape.pressed?
          if @remark_editor.cursors.size > 1
            @remark_editor.collapse_to_primary
          else
            cancel_remark!
          end
          return
        end
        if @accel_down.call && Raylib::KeyboardKey::Enter.pressed?
          commit_remark!
          return
        end
        mx, my = Raylib.get_mouse_x, Raylib.get_mouse_y
        if Raylib::MouseButton::Left.pressed? && remark_press!(line, mx, my)
          return
        end
        update_editor_input(mx, my)
      end

      # A left press while the editor has focus. True when the press was
      # answered here and the frame's input is over.
      private def remark_press!(line : String, mx : Int32, my : Int32) : Bool
        buttons = remark_button_rects(line)
        case PressRoute.remark_press(mx, my, remark_editor_rect(line),
          buttons.try(&.[0]), buttons.try(&.[1]))
        in PressRoute::RemarkPress::InEditor then false
        in PressRoute::RemarkPress::Add
          commit_remark!
          true
        in PressRoute::RemarkPress::Cancel
          cancel_remark!
          true
        in PressRoute::RemarkPress::Outside
          # Focus back, and then the press does what it would have done
          # in the body (the guidance box's G2 shape): the body's own
          # frame reads the same press.
          blur_remark!
          update_edit_body
          true
        end
      end

      # --- the caret, by the editor's own wrap -----------------------------

      private def remark_width : Int32
        line = @remark_line || return 1
        _, _, w, _ = remark_editor_rect(line) || return 1
        w
      end

      def remark_position_at(mx : Int32, my : Int32) : RaylibWidgets::TextEditor::Pos?
        line = @remark_line || return nil
        x, y, w, _ = remark_editor_rect(line) || return nil
        rows = remark_row_positions(w)
        index = (@remark_top + (my - y) // ROW_HEIGHT).clamp(0, rows.size - 1)
        row, from, to = rows[index]
        text = @remark_editor.line(row)
        px = mx - (x + REMARK_PAD)
        col = from
        while col < to
          left = measure_text(text[from, col - from], @settings.font_size)
          right = measure_text(text[from, col + 1 - from], @settings.font_size)
          break if px < (left + right) // 2
          col += 1
        end
        RaylibWidgets::TextEditor::Pos.new(row: row, col: col)
      end

      def remark_at?(mx : Int32, my : Int32) : Bool
        line = @remark_line || return false
        x, y, w, h = remark_editor_rect(line) || return false
        mx >= x && mx < x + w && my >= y && my < y + h - ROW_HEIGHT
      end

      private def remark_move_visual(kind : Symbol, extending : Bool) : Nil
        rows = remark_row_positions(remark_width)
        @remark_editor.move_each do |state|
          cur = state.cursor
          here = rows.index { |(r, from, to)| r == cur.row && cur.col >= from && cur.col <= to } || 0
          row, from, to = rows[here]
          target = case kind
                   when :home then RaylibWidgets::TextEditor::Pos.new(row: row, col: from)
                   when :end  then RaylibWidgets::TextEditor::Pos.new(row: row, col: to)
                   else
                     want = (here + (kind == :up ? -1 : 1)).clamp(0, {rows.size - 1, 0}.max)
                     w_row, w_from, w_to = rows[want]
                     into = {cur.col - from, 0}.max
                     RaylibWidgets::TextEditor::Pos.new(row: w_row, col: {w_from + into, w_to}.min)
                   end
          RaylibWidgets::TextEditor::CursorState.new(target, extending ? (state.anchor || cur) : nil)
        end
      end

      # Keeps the caret's row inside the editor once it is past its cap.
      private def follow_remark_caret! : Nil
        width = remark_width
        rows = remark_row_positions(width)
        cur = @remark_editor.cursor
        caret = rows.index { |(r, from, to)| r == cur.row && cur.col >= from && cur.col <= to } || 0
        visible = remark_text_rows(width)
        @remark_top = caret if caret < @remark_top
        @remark_top = caret - visible + 1 if caret >= @remark_top + visible
      end
    end
  end
end
