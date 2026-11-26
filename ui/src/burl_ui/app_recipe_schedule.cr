require "./app"

module Burl
  module UI
    # Plan 430, slice 6 (ADR-0061): a recipe's `When` line, run while burl
    # is open. The due-check runs when the window opens and then once a
    # minute: it asks `Recipe::Schedule.run_due` what is due, runs it and
    # records each run in `recipe_runs`, and the RUN bar says where the
    # schedule stands. The closed-app route is `burl-backend recipes
    # run-due`, which is the same function.
    class App
      # The minute the due-check last ran for, as a stamp. Unset until it
      # has run, so the first frame runs it.
      @schedule_checked : String? = nil

      # The wall-clock now, as the fields `Schedule` takes a clock in,
      # pinned under the harness as every dated label is (`BURL_UI_TODAY`,
      # `BURL_UI_CLOCK`).
      def schedule_now : Time
        local = Time.local
        day = TODAY_OVERRIDE.try { |d| Time.parse(d, "%F", Time::Location::UTC) }
        clock = CLOCK_OVERRIDE.try { |c| Time.parse(c, "%H:%M", Time::Location::UTC) }
        Time.utc(day.try(&.year) || local.year, day.try(&.month) || local.month, day.try(&.day) || local.day,
          clock.try(&.hour) || local.hour, clock.try(&.minute) || local.minute)
      end

      # Once a frame: run what is due, at most once a minute. It waits for a
      # frame with nothing half done: not while the notebook cannot be
      # written, and not while a note is being typed in, so a run never
      # writes under an open editor. A frame that waits tries again next
      # frame.
      private def run_due_recipes! : Nil
        return if read_only? || held_elsewhere? || editing_body? || @body_autosaver.dirty?
        now = schedule_now
        stamp = Burl::Recipe::Schedule.stamp(now)
        return if stamp == @schedule_checked
        @schedule_checked = stamp
        refusing("run due recipes") do
          acceptance = Burl::Recipe::Acceptance.new(@db.db, @notes)
          done = Burl::Recipe::Schedule.run_due(@notes, acceptance, Burl::Recipe::Schedule::TableRunLog.new(@db.db), now)
          next if done.empty?
          reload_from_disk!
          say_status!(done.size == 1 ? "Ran #{done[0].title} (#{done[0].scheduled_for[11, 5]})" : "Ran #{done.size} scheduled recipes")
        end
      end

      # What the RUN bar says for the open recipe's schedule, or nil when it
      # has no `When` line (the bar then says only that it is accepted).
      def recipe_schedule_status : String?
        id = @body_note_id || return nil
        note = @notes.find(id) || return nil
        rule = Burl::Recipe::Schedule.rule_of(Burl::Recipe::Document.new(@body_editor.text.split('\n'))) || return nil
        acceptance = Burl::Recipe::Acceptance.new(@db.db, @notes)
        Burl::Recipe::Schedule.status(rule, Burl::Recipe::Schedule::TableRunLog.new(@db.db), note.stable_id,
          Burl::DeviceId.current, schedule_now, acceptance.accepted_at(id))
      end
    end
  end
end
