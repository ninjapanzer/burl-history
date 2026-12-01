require "./app"
require "./crash_report"

module Burl
  module UI
    # **A notebook whose reads fail, kept open read only** (REVIEW 2026
    # item 2, L2; Paul's answer B, 2026-12-01).
    #
    # A `SQLite3::Exception` raised by a read -- a damaged page, or a
    # crafted file from elsewhere -- used to reach `at_exit`, which wrote
    # the crash report and ended the process: started from a launcher, the
    # window just vanished. Now the first such error marks the notebook
    # damaged (`Database#damage!`), the crash report is written once as the
    # record, and the window stays, showing what still reads. The frame is
    # l2-b-read-only.svg on the review, and its caption is the spec:
    #
    # - the save zone reads `damaged - read only: <SQLite's message>`, in
    #   the error ink (`Footer.damaged`, `#footer_save_state`);
    # - the notebook is read only "as a held file is": an edit is ignored
    #   silently, because the backend refuses every write with a
    #   `DamagedRefused`, which is a `HeldElsewhereRefused`;
    # - each further read that fails says the same in the save zone: the
    #   first message is kept;
    # - a note that cannot be read shows an empty body
    #   (`#readable_body_blocks`).
    #
    # ## The error came from reading, so it comes again
    #
    # That was the review's caveat, and it is the design. Nothing here
    # tries to stop the reads: a pane that reads the broken part of the
    # file raises on every frame it is drawn. So the rescue is placed
    # where each pane is drawn (`#draw_kit_surface`), not around the whole
    # draw: the pane that raised is cut short, its draw modes are ended,
    # and the panes after it -- the footer that explains it among them --
    # draw as usual. Each frame is the same as the last, so the window
    # neither ends nor flickers. The latch makes the repeat cheap: after
    # the first error, a raise only ends the pane, with no second report.
    #
    # ## What is not damage
    #
    # burl's own refusals (`#loop_refusal?`) are answered where they always
    # were. SQLite's BUSY (5), LOCKED (6) and INTERRUPT (9) mean another
    # process holds a lock, not that the file is damaged, so "damaged"
    # would be untrue: they keep today's behavior and reach the crash
    # report (burl-coordinator, 2026-12-01; left on plan 1967's backlog).
    # `#detect_external_change!` keeps its own rescue: a malformed read
    # there is ADR-0011's torn read during another writer's save, and is
    # retried, never latched.
    class App
      NOT_DAMAGE_CODES = {5, 6, 9}

      # Is this notebook marked damaged? Read off the pool, so opening
      # another file leaves it behind (`Database#damaged`).
      def damaged? : Bool
        !@db.damaged.nil?
      end

      # Marks the notebook damaged for `ex` and returns true, or returns
      # false for an error that is not damage, which the caller re-raises.
      # The first error writes the crash report; later ones add nothing.
      def latch_damage?(ex : SQLite3::Exception) : Bool
        return false if loop_refusal?(ex) || NOT_DAMAGE_CODES.includes?(ex.code & 0xff)
        return true if damaged?
        @db.damage!(ex.message || "SQLite error #{ex.code}")
        @damaged_frame = @frame
        context = begin
          crash_context
        rescue
          nil
        end
        CrashReport.write!(ex, context)
        @damage_reports += 1
        true
      end

      # Crash reports written for damage, which is one per notebook. Counted
      # here because the reports cannot count themselves: a folder is named
      # to the second (`CrashReport.stamp`), so a report a frame would
      # overwrite one folder and still look like one.
      @damage_reports = 0
      getter damage_reports : Int32

      # The frame the notebook was marked damaged, so the next frame draws
      # the footer's new line rather than re-presenting an idle one.
      @damaged_frame = -1_000_000

      private def damaged_repaint_hint? : Bool
        @frame - @damaged_frame < 2
      end

      # `#update`, for the frame loop: a read that fails marks the notebook
      # damaged instead of ending the window.
      def update_guarded : Nil
        update
      rescue ex : SQLite3::Exception
        raise ex unless latch_damage?(ex)
      end

      # `#run_script`, for `ui.cr`'s scripted run, on `#update_guarded`'s
      # reason.
      def run_script_guarded(script : String) : Nil
        run_script(script)
      rescue ex : SQLite3::Exception
        raise ex unless latch_damage?(ex)
      end

      # Runs one pane's draw. A read inside it that fails ends that pane
      # only: its scissor and shader modes are ended, as `#draw_guarded`
      # does for a replaced file, and the frame goes on.
      private def survive_damaged_read(&) : Nil
        yield
      rescue ex : SQLite3::Exception
        raise ex unless latch_damage?(ex)
        reset_draw_modes!
      end

      # A note's text, or an empty body when the read fails (the frame's
      # caption: "a note that cannot be read shows an empty body").
      private def readable_body_blocks(row) : {RaylibWidgets::TextEditor, Array(Burl::Blocks::Block)}
        BodyBlocks.load(@notes, @body_note_id, row.try(&.item.body) || "")
      rescue ex : SQLite3::Exception
        raise ex unless latch_damage?(ex)
        BodyBlocks.load(@notes, nil, "")
      end
    end
  end
end
