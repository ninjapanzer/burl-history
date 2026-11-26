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
