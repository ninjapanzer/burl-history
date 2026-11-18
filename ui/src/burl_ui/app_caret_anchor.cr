require "./app"

module Burl
  module UI
    class App
      # CARETBOUNCE C3 (plan 285, note 1523): when an outside write adds or
      # removes rows above the caret, the view keeps the caret's line where
      # you were looking. C1 and C2 keep the caret on its LINE across the
      # reload; without this the scroll stayed put while that line slid,
      # here ten rows down and off the screen (measured: scroll 20 before
      # and after, the caret's line from row 54 to 64).
      #
      # Only when the caret was on screen: a caret already scrolled out of
      # view has no place on screen to keep, and moving the view to it
      # would be a jump nobody asked for.

      # The caret's visual row in the pane's layout and the layout's row
      # count -- the reading caret in the reading view, the editor's caret
      # in the editor -- or nil when neither is placed.
      private def caret_visual_row : {Int32, Int32}?
        if editing_body?
          layout = body_layout
          wrapped = layout.wrapped_lines(@body_wrap)
          rows = body_rows(wrapped)
          index = layout.visual_index_of(display_pos(@body_editor.cursor), wrapped) || return nil
          {rows.visual_of(index), rows.size}
        elsif (lines = read_caret_lines) && (offset = read_caret) && (stop = read_caret_stop(lines, offset))
          {stop.row, lines.size}
        end
      end

      # Where the caret is on screen, in rows from the top of the pane, or
      # nil when it is off screen or not placed.
      private def caret_screen_row : Int32?
        visual = caret_visual_row || return nil
        screen = visual[0] - @body_scroll.offset
        screen >= 0 && screen < body_visible_rows ? screen : nil
      end

      # After a reload: scroll so the caret's line is back on `screen`.
      private def keep_caret_screen_row!(screen : Int32?) : Nil
        return unless screen
        visual = caret_visual_row || return
        @body_scroll.update(visual[1], body_visible_rows)
        @body_scroll.scroll_to(visual[0] - screen)
      end
    end
  end
end
