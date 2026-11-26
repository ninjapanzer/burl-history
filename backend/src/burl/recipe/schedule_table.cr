module Burl
  module Recipe
    module Schedule
      # The run log over `recipe_runs` (v38, ADR-0061). Reads see every
      # machine's rows, because a drain unions them in; a write is this
      # machine's own row, `INSERT OR IGNORE` on (recipe, occurrence, device).
      class TableRunLog < RunLog
        def initialize(@db : Merkle::Session)
        end

        def recorded?(recipe_stable_id : String, scheduled_for : String) : Bool
          !@db.query_one?("SELECT 1 FROM recipe_runs WHERE recipe_stable_id = ? AND scheduled_for = ? LIMIT 1",
            recipe_stable_id, scheduled_for, as: Int64).nil?
        end

        def list(recipe_stable_id : String) : Array(RunRecord)
          @db.query_all(<<-SQL, recipe_stable_id, as: {String, String, String, String, String, String}).map do |row|
            SELECT recipe_stable_id, scheduled_for, device, outcome, ran_at, detail
              FROM recipe_runs WHERE recipe_stable_id = ? ORDER BY scheduled_for DESC, device
            SQL
            RunRecord.new(row[0], row[1], row[2], row[3], row[4], row[5])
          end
        end

        # Writes this machine's row; false when it already had one for the
        # occurrence (nothing changes).
        def record!(record : RunRecord, recipe_hash : String) : Bool
          wrote = false
          WriteTransaction.open(@db) do |conn|
            hash = recipe_hash.empty? ? Bytes.empty : Merkle.bin(recipe_hash)
            wrote = conn.exec("INSERT OR IGNORE INTO recipe_runs (recipe_stable_id, scheduled_for, device, outcome, ran_at, recipe_hash, detail) " \
                              "VALUES (?, ?, ?, ?, ?, ?, ?)", record.recipe_stable_id, record.scheduled_for, record.device,
              record.outcome, record.ran_at, hash, record.detail).rows_affected > 0
          end
          wrote
        end
      end

      # What the due-check did with one pending occurrence.
      record Done, title : String, scheduled_for : String, outcome : String, written : Int32, reason : String?

      # Runs what is due at wall-clock `now` and records it: the body of
      # burl-ui's tick and of `recipes run-due`. A late occurrence of a
      # skip-if-missed recipe is recorded as skipped and not run. A run's
      # `{today}` is the occurrence's own date, so a catch-up fills the day
      # it was for (plan 430, backlog (r)). A recipe that cannot be planned,
      # or a step that fails, is recorded as failed, keeping what it wrote,
      # and is not retried: its occurrence has a record.
      def self.run_due(notes : Notes, acceptance : Acceptance, log : TableRunLog, now : Time,
                       device : String = DeviceId.current) : Array(Done)
        done = [] of Done
        pending(notes, acceptance, log, now).each do |p|
          note = p.note
          scheduled = p.due.scheduled_for
          ran_at = stamp(now)
          hash = acceptance.hash_of(note.body)
          if p.due.action.skip?
            log.record!(RunRecord.new(note.stable_id, scheduled, device, "skipped", ran_at, %({"reason": "skip if missed"})), hash)
            done << Done.new(note.title, scheduled, "skipped", 0, "skip if missed")
            next
          end
          vocabulary = Vocabulary.of(notes)
          plan = Run.plan(note.body, FORMAT, vocabulary, note.id)
          if plan.is_a?(String)
            log.record!(RunRecord.new(note.stable_id, scheduled, device, "failed", ran_at, {reason: plan, written: 0}.to_json), hash)
            done << Done.new(note.title, scheduled, "failed", 0, plan)
            next
          end
          day = parse_now(scheduled).not_nil!
          run = Run.new(notes, plan, vocabulary, Time.utc(day.year, day.month, day.day))
          run.run!
          written = run.records.count(&.outcome.written?)
          failed = run.records.find(&.outcome.failed?)
          outcome = failed ? "failed" : "ran"
          reason = failed.try { |r| "line #{r.step.line}: #{r.reason}" }
          detail = {written: written, reason: reason}.to_json
          log.record!(RunRecord.new(note.stable_id, scheduled, device, outcome, ran_at, detail), hash)
          done << Done.new(note.title, scheduled, outcome, written, reason)
        end
        done
      end
    end
  end
end

module Burl
  module Recipe
    module Schedule
      # `recipes run-due` prints one line per occurrence it ran or skipped:
      #
      #     2026-11-26T07:00  ran      Tidy the inbox (2 changes)
      #     2026-11-26T07:00  skipped  Tidy the inbox (skip if missed)
      #     2026-11-26T07:00  failed   Tidy the inbox: 1 problem
      def self.render_done(done : Array(Done)) : String
        return "nothing is due\n" if done.empty?
        String.build do |io|
          done.each do |d|
            io << d.scheduled_for << "  " << d.outcome.ljust(7) << "  " << d.title
            case d.outcome
            when "ran"     then io << " (" << d.written << (d.written == 1 ? " change)" : " changes)")
            when "skipped" then io << " (" << d.reason << ")"
            else                io << ": " << d.reason
            end
            io << '\n'
          end
        end
      end
    end
  end
end
