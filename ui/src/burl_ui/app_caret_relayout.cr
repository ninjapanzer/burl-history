require "./app"

module Burl
  module UI
    class App
      # Plan 285 N1 (note 1523, part two): when the open note is laid out
      # again without being reloaded, the caret's line stays at its height
      # on screen. A re-layout can come from a window resize, a divider
      # drag, a font size, wrap or tab-size change, an image scale, an
      # embedded card or view whose source changed, or an image that
      # arrived. Measured on 52c156f8: narrowing the body moved the caret's
      # line from y 318 to 736, nine font steps down took it off screen,
      # and an image arriving above it took it off screen too.
      #
      # CARETBOUNCE C3 (app_caret_anchor.cr) keeps the caret's height
      # across a reload. This file covers the frames with no reload, so it
      # works from what the previous frame drew. Each frame records where
      # the caret was on screen and what the layout was laid out from. On
      # the next frame, if the layout's inputs changed and nothing else
      # did, it scrolls the caret back to that row. "Nothing else" means:
      # the same note, the same view, the caret in the same place, and the
      # scroll where that frame left it. So a wheel turn, a caret move, a
      # reload (C3's own keep) or a jump to a search result is never
      # undone here.
      #
      # Only layout inputs count, never what the note shows. Three kinds of
      # change are left as they were:
      # - A remark card you open above the caret. Whether the view should
      #   compensate is N2, a question for Paul (note 1523).
      # - A view toggle that shows or hides rows above the caret: a
      #   table's sort or filter, hiding done tasks, the changes view, the
      #   body's view, Ctrl+F revealing lines (burl-support2's break
      #   pass). Item 2 on note 1523, open. Their inputs are in the reading
      #   view's memo key and deliberately not in `#relayout_layout_key`.
      # - A strip opening above the text (the guidance box, the find bar),
      #   which moves the pane's top, not the caret's row in the pane.
      #   Paul ruled it on note 1523 (2026-11-18, "N1 review, item 1"):
      #   "A. It moves down with the text, as today; only re-wraps are
      #   compensated".

      # The previous frame's caret on screen, nil when there was no caret
      # or it was off screen.
      record RelayoutAnchor,
        note : Int64?,
        editing : Bool,
        caret : {Int32, Int32},
        scroll : Int32,
        screen : Int32,
        layout : UInt64

      @relayout_anchor : RelayoutAnchor? = nil

      # Where the caret is in the note's text: the editor's (row, column),
      # or the reading caret's source offset. nil when neither is placed.
      # It is compared between two frames, so any caret move, a reload's
      # re-anchoring included, reads as "the caret moved".
      private def relayout_caret_key : {Int32, Int32}?
        if editing_body?
          cursor = @body_editor.cursor
          {cursor.row, cursor.col}
        elsif offset = read_caret
          {-1, offset}
        end
      end

      # A digest of everything the body's layout depends on except its
      # text. Each one is an input that changes where rows wrap or how
      # tall they are: the width the text may use (window, dividers,
      # context pane, conflict gutter), the font size, the editor's
      # wrap-at, the tab size, the image scale, the visible rows, the notes
      # an embedded card or view quotes (`#embed_writes_key`), the note's
      # attachments, and an SVG raster that has landed.
      #
      # Not `@embed_generation`, though the reading view's memo uses it:
      # it moves on every write of this note's own body (`#write_body!`),
      # and opening a remark card flushes the body. With it in, opening a
      # card above the caret was compensated (y 648 kept, scroll 0 → 4),
      # which is N2's open question, not this.
      private def relayout_layout_key : UInt64
        {body_text_width, @settings.font_size, @settings.wrap_at, @settings.tab_size_clamped,
         @settings.image_scale_percent_clamped, body_visible_rows,
         embed_writes_key, @attachments, svg_generation}.hash
      end

      # At the body's layout point, before anything follows the caret:
      # when only the layout changed since the last frame, put the
      # caret's line back on the row it was on. The row is clamped to the
      # pane, so a pane that got shorter keeps the caret at its last row
      # rather than below it.
      private def keep_caret_across_relayout! : Nil
        anchor = @relayout_anchor || return
        return unless anchor.note == @body_note_id && anchor.editing == editing_body?
        return unless anchor.scroll == @body_scroll.offset && anchor.caret == relayout_caret_key
        return if anchor.layout == relayout_layout_key
        keep_caret_screen_row!({anchor.screen, body_visible_rows - 1}.min)
      end

      # The reading view's layout point (`#draw_body_pane`), before any row
      # is placed: the keep, then the record. The reading view does not
      # follow its caret, so nothing moves the scroll between the two.
      private def keep_read_caret_across_relayout! : Nil
        keep_caret_across_relayout!
        record_caret_for_relayout!
      end

      # After this frame's scroll is settled: what the next frame compares
      # against.
      private def record_caret_for_relayout! : Nil
        @relayout_anchor = nil
        caret = relayout_caret_key || return
        screen = caret_screen_row || return
        @relayout_anchor = RelayoutAnchor.new(@body_note_id, editing_body?, caret,
          @body_scroll.offset, screen, relayout_layout_key)
      end
    end
  end
end
