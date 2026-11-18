require "json"
require "./app"

module Burl
  module UI
    class App
      # BUG CARETBOUNCE (plan 285, note 1496; Paul, 2026-11-18: "the caret
      # is also rather bouncy between nav and src when there are a lot of
      # elements that change"). Measurement only: `BURL_UI_CARET_TRACE`
      # makes `ui.cr` write this line after every drawn frame, so a
      # scripted run shows, frame by frame, which line the caret is on (by
      # stable id), its column, the mode, and the row y it was painted at.
      #
      # Both carets are reported: the editor's (`src_*`), whose position
      # exists in every mode but is painted only in the editor, and the
      # reading view's (`read_*`), nil when there is none. `*_y` is nil for
      # a caret this frame did not paint.
      @drawn_body_caret_y : Int32? = nil

      def caret_trace_line : String
        JSON.build do |j|
          j.object do
            j.field "frame", @frame
            j.field "note", @body_note_id
            j.field "mode", @mode.to_s
            cursor = @body_editor.cursor
            j.field "src_row", cursor.row
            j.field "src_col", cursor.col
            j.field "src_line_id", @body_editor.line_id(cursor.row)
            j.field "src_y", @drawn_body_caret_y
            if (offset = read_caret)
              pos = body_pos_of(offset)
              j.field "read_row", pos.row
              j.field "read_col", pos.col
              j.field "read_line_id", @body_editor.line_id(pos.row)
            end
            j.field "read_y", @drawn_read_caret.try(&.[1])
            j.field "scroll", @body_scroll.offset
            j.field "lines", @body_editor.line_count
          end
        end
      end
    end
  end
end
