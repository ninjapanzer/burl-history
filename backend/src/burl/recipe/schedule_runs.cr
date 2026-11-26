module Burl
  module Recipe
    module Schedule
      # One run of one occurrence, as `recipe_runs` keeps it (ADR-0061).
      record RunRecord, recipe_stable_id : String, scheduled_for : String, device : String,
        outcome : String, ran_at : String, detail : String = "{}"

      # Where the runs are kept. The in-memory log below stands in until
      # the table exists; the table's log answers the same two questions.
      abstract class RunLog
        # Whether the occurrence has any record, by any machine.
        abstract def recorded?(recipe_stable_id : String, scheduled_for : String) : Bool
        # Every record of the recipe, newest occurrence first.
        abstract def list(recipe_stable_id : String) : Array(RunRecord)
      end

      class MemoryRunLog < RunLog
        getter records = [] of RunRecord

        def add(record : RunRecord) : Nil
          @records << record
        end

        def recorded?(recipe_stable_id : String, scheduled_for : String) : Bool
          @records.any? { |r| r.recipe_stable_id == recipe_stable_id && r.scheduled_for == scheduled_for }
        end

        def list(recipe_stable_id : String) : Array(RunRecord)
          @records.select { |r| r.recipe_stable_id == recipe_stable_id }
            .sort_by! { |r| {r.scheduled_for, r.device} }.reverse!
        end
      end

      # A recipe with an occurrence due now.
      record Pending, note : Note, due : Due

      # Every accepted recipe with a `When` line whose latest occurrence is
      # due at `now` (wall-clock, as `due_occurrence` takes it): the work
      # of burl-ui's tick and of `recipes run-due`. An unaccepted recipe is
      # never due; lint mark E says so on the todo.txt line that links it.
      def self.pending(notes : Notes, acceptance : Acceptance, log : RunLog, now : Time) : Array(Pending)
        found = [] of Pending
        notes.all.each do |note|
          next unless note.format == FORMAT
          next unless acceptance.accepted?(note.id)
          doc = Document.new(note.body.split('\n'))
          rule = rule_of(doc) || next
          due = due_occurrence(rule, skip_if_missed?(doc), now,
            ->(stamp : String) { log.recorded?(note.stable_id, stamp) }, acceptance.accepted_at(note.id))
          found << Pending.new(note, due) if due
        end
        found
      end
    end
  end
end

module Burl
  module Recipe
    module Schedule
      # `burl-backend recipes due` prints one line per pending occurrence:
      #
      #     2026-11-26T07:00  run   late     Tidy the inbox
      #
      # the occurrence, what would be done (`run` or `skip`), `late` or `on time`, and the title.
      def self.render_pending(list : Array(Pending)) : String
        return "nothing is due\n" if list.empty?
        String.build do |io|
          list.each do |p|
            io << p.due.scheduled_for << "  " << p.due.action.to_s.downcase.ljust(4) << "  "
            io << (p.due.late ? "late   " : "on time") << "  " << p.note.title << '\n'
          end
        end
      end
    end
  end
end

module Burl
  module Recipe
    module Schedule
      # What the RUN bar says on the right for a scheduled recipe (the
      # frames of Slice 6 item 4, approved 2026-11-26), at wall-clock
      # `now`:
      #
      #     next Thu 07:00 - not run yet
      #     ran 07:00 - next Fri 07:00
      #     ran 09:12, due 07:00 - next Fri 07:00
      #     missed 07:00, skipped - next Fri 07:00
      #
      # Today's occurrence speaks when it has a record; otherwise the next
      # one does. An occurrence that is due and not recorded says so. A
      # failed run reads "failed 07:00 - see history" until its own frame
      # is drawn (item 4: "the failed status gets drawn later").
      def self.status(rule : Rule, log : RunLog, recipe_stable_id : String, device : String,
                      now : Time, since : Time? = nil) : String
        latest = rule.latest(now)
        upcoming = rule.next_after(now).try { |t| "next #{t.to_s("%a %H:%M")}" }
        later = upcoming ? " - #{upcoming}" : ""
        return "#{upcoming || "no more occurrences"} - not run yet" unless latest
        stamp = stamp(latest)
        records = log.list(recipe_stable_id).select { |r| r.scheduled_for == stamp }
        record = records.find { |r| r.device == device } || records.first?
        unless record
          return "due #{stamp[11, 5]} - not run yet" unless since && latest < since
          return "#{upcoming || "no more occurrences"} - not run yet"
        end
        return "#{upcoming || "no more occurrences"} - not run yet" unless latest.day == now.day && latest.month == now.month
        ran = record.ran_at.size >= 16 ? record.ran_at[11, 5] : "?"
        case record.outcome
        when "skipped" then "missed #{stamp[11, 5]}, skipped#{later}"
        when "failed"  then "failed #{ran} - see history"
        else
          at = parse_now(record.ran_at[0, 16])
          late = at && at - latest >= LATE_AFTER
          late ? "ran #{ran}, due #{stamp[11, 5]}#{later}" : "ran #{ran}#{later}"
        end
      end
    end
  end
end

module Burl
  module Recipe
    module Schedule
      # One row of the schedule panel (frame sched-5-history).
      record HistoryRow, occurrence : String, outcome : String, who : String, note : String

      # The panel's rows for one recipe, newest occurrence first, one per
      # record: a second machine's run of one occurrence is a row of its own
      # beside the first (item 2). `detail` is the record's JSON:
      # `{"written": N}` for what a run wrote, `{"reason": "..."}` for why it
      # skipped or failed.
      def self.history(log : RunLog, recipe_stable_id : String, device : String) : Array(HistoryRow)
        log.list(recipe_stable_id).map do |r|
          at = parse_now(r.scheduled_for)
          ran = parse_now(r.ran_at[0, Math.min(16, r.ran_at.size)])
          clock = r.ran_at.size >= 16 ? r.ran_at[11, 5] : "?"
          late = at && ran && ran - at >= LATE_AFTER
          detail = (JSON.parse(r.detail) rescue JSON.parse("{}"))
          written = detail["written"]?.try(&.as_i?) || 0
          outcome = case r.outcome
                    when "skipped" then "skipped"
                    when "failed"  then "failed"
                    else                late ? "ran late #{clock}" : "ran #{clock}"
                    end
          note = case r.outcome
                 when "skipped" then detail["reason"]?.try(&.as_s?) || "skip if missed"
                 when "failed"  then written.zero? ? "nothing written" : "#{written} #{written == 1 ? "change" : "changes"} kept"
                 else                written.zero? ? "already done" : "#{written} #{written == 1 ? "change" : "changes"}"
                 end
          who = r.device == device ? "this machine" : "another (#{r.device[0, 4]})"
          HistoryRow.new(at ? at.to_s("%a %Y-%m-%d %H:%M") : r.scheduled_for, outcome, who, note)
        end
      end
    end
  end
end
