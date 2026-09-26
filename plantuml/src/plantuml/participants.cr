# Area 02 (formal-spec/02-participants.md): participants, their
# declarations, names and quoting.

module PlantUML
  # A declared or implied column.
  #
  # `name` is what is drawn in the box; `id` is the token messages refer
  # to it by. They differ only when the diagram gave an alias, and for an
  # undeclared participant they are the same string.
  class Participant
    getter name : String
    getter id : String
    getter kind : ParticipantKind
    # `order N`, which overrides first-mention order. `nil` means the
    # participant takes its position from the order it was introduced in.
    getter order : Int32?
    # `<<stereotype>>`, kept verbatim including the guillemets' contents.
    getter stereotype : String?
    # A trailing `#colour`, kept as written. This shard reads it and does
    # not interpret it: burl draws in its own theme.
    getter color : String?
    # `false` for a participant that no `participant`/`actor`/... line
    # ever declared -- one PlantUML created because a message mentioned
    # it. The distinction matters to a renderer only in that an implied
    # participant can never carry an explicit `order`.
    getter? declared : Bool
    # The `box "..."` this participant was declared inside, if any.
    getter box : String?
    getter line_number : Int32

    def initialize(@name, @id, @kind = ParticipantKind::Participant,
                   @order = nil, @stereotype = nil, @color = nil,
                   @declared = false, @box = nil, @line_number = 0)
    end
  end

  # A `participant` / `actor` / `database` / ... declaration line.
  class ParticipantDecl < Element
    getter participant : Participant

    def initialize(@line_number, @source, @participant)
    end
  end

  # :nodoc:
  class Parser
    PARTICIPANT_KEYWORDS = {
      "participant" => ParticipantKind::Participant,
      "actor"       => ParticipantKind::Actor,
      "boundary"    => ParticipantKind::Boundary,
      "control"     => ParticipantKind::Control,
      "entity"      => ParticipantKind::Entity,
      "database"    => ParticipantKind::Database,
      "collections" => ParticipantKind::Collections,
      "queue"       => ParticipantKind::Queue,
    }

    # A bare (unquoted) participant reference.
    #
    # The excluded set is the arrow alphabet plus whitespace and the
    # label separator, and it is derived rather than chosen: a name that
    # could be read as part of an arrow is a name PlantUML rejects.
    BARE_NAME = /[^\s\-<>\\\/:,\[\]"]+/
    NAME      = /"[^"]*"|#{BARE_NAME}/
    # `[` and `]` are the diagram's own edges -- a found or a lost
    # message -- and are endpoints without being names.
    ENDPOINT = /\[|\]|#{NAME}/

    # A message line whose only fault is a hyphen in an unquoted name.
    # Worth its own pattern because it is the single most confusing
    # thing the reference implementation does; see `CONFORMANCE.md`.
    HYPHENATED = /\A[^\s:"]*[A-Za-z0-9_.]-[A-Za-z0-9_.][^\s:"]*\s*(?:#{Arrow::PATTERN})/

    DECL = /
      \A(?<name>"[^"]*"|#{BARE_NAME})
      (?:\s+as\s+(?<alias>"[^"]*"|#{BARE_NAME}))?
      (?<tail>.*)\z
    /x

    private def participant_decl(word, rest, raw, number)
      kind = PARTICIPANT_KEYWORDS[word]
      m = DECL.match(rest)
      unless m
        unsupported(number, raw, word, Unsupported::Reason::NotImplemented,
          "unrecognised participant declaration")
        return
      end

      first = unquote(m["name"])
      second = m["alias"]?.try { |a| unquote(a) }
      tail = m["tail"]

      # **The id is always the unquoted token.** `participant "Long
      # Name" as L` and `participant L as "Long Name"` both give a
      # participant whose id is `L`; the quoted half is only ever the
      # drawn label. That is one rule rather than two orderings, and it
      # predicts the case that surprised us: `participant "Foo" as
      # "Bar"` quotes both halves, leaves no id, and the reference
      # implementation rejects it.
      if second
        if m["alias"].starts_with?('"')
          if m["name"].starts_with?('"')
            unsupported(number, raw, word, Unsupported::Reason::OutOfScope,
              "both halves of `as` are quoted, so the declaration names " \
              "no id; the reference implementation rejects this")
            return
          end
          name, id = second, first
        else
          name, id = first, second
        end
      else
        name = id = first
      end

      order = tail.match(/\border\s+(\d+)/i).try { |o| o[1].to_i }
      stereotype = tail.match(/<<(.*)>>/).try { |s| s[1] }
      color = tail.match(/(\#[A-Za-z0-9]+)\s*\z/).try { |c| c[1] }

      participant = Participant.new(
        name: name, id: id, kind: kind, order: order,
        stereotype: stereotype, color: color, declared: true,
        box: @box, line_number: number,
      )

      if existing = @participants.index { |p| p.id == id }
        @participants[existing] = participant
      else
        @participants << participant
      end
      @elements << ParticipantDecl.new(number, raw, participant)
    end

    # Introduce a participant a message mentioned, if it is new.
    private def touch(id : String, number : Int32)
      return if id.empty?
      # `[` and `]` are the diagram's left and right edges -- a found or
      # lost message, not a column.
      return if id == "[" || id == "]"
      return if @participants.any? { |p| p.id == id }
      @participants << Participant.new(
        name: id, id: id, declared: false, box: @box, line_number: number,
      )
    end

    private def unquote(text : String) : String
      if text.size >= 2 && text.starts_with?('"') && text.ends_with?('"')
        text[1..-2]
      else
        text
      end
    end
  end
end
