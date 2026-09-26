# The shared vocabulary: the enums every area names, `Element` (the base
# class every line of a diagram becomes) and `Diagram`.

module PlantUML
  # What kind of column a participant is drawn as.
  #
  # The kind changes the head and foot glyph and nothing else about
  # layout: every one of these occupies a column and has a lifeline.
  enum ParticipantKind
    Participant
    Actor
    Boundary
    Control
    Entity
    Database
    Collections
    Queue

    # The keyword that declares this kind.
    #
    # ```
    # PlantUML::ParticipantKind::Database.keyword # => "database"
    # ```
    def keyword : String
      to_s.downcase
    end
  end

  # Whether an arrow's line is drawn solid or dotted.
  enum LineStyle
    Solid
    Dotted
  end

  # Which way a message travels between its two columns.
  #
  # `x` and `o` decorate an *end* without saying anything about
  # direction; `<`, `\` and `/` on the left, and `>`, `\` and `/` on the
  # right, are what set it.
  enum Direction
    LeftToRight
    RightToLeft
    Bidirectional
  end

  # The glyph drawn where an arrow meets a lifeline.
  enum Head
    None
    # `>` or `<` -- the ordinary open arrowhead.
    Open
    # `>>` or `<<` -- the thin head PlantUML draws for an async message.
    Thin
    # `\` -- the top half of an arrowhead.
    HalfTop
    # `/` -- the bottom half of an arrowhead.
    HalfBottom
    # `x` -- a lost or destroyed message.
    Cross
    # `o` -- a circle at the end of the line.
    Circle
  end

  # Where a note sits relative to the columns it names.
  enum NotePosition
    # `note left` / `note right`, with no participant -- placed against
    # the previous message.
    Left
    Right
    # `note left of A` / `note right of A`.
    LeftOf
    RightOf
    # `note over A` or `note over A, B`.
    Over
  end

  # The outline a note is drawn with: `note`, `hnote`, `rnote`.
  enum NoteShape
    Folded
    Hexagon
    Rectangle
  end

  # The kinds of `... end` block a sequence diagram can open.
  enum GroupKind
    Alt
    Opt
    Loop
    Par
    Par2
    Break
    Critical
    Group

    def keyword : String
      to_s.downcase
    end
  end

  # Anything a line of a diagram body becomes.
  #
  # Every line becomes exactly one of these, `Unsupported` included --
  # there is no path through the parser that discards a line.
  abstract class Element
    getter line_number : Int32
    getter source : String

    def initialize(@line_number, @source)
    end
  end

  # A parsed sequence diagram.
  class Diagram
    # The name after `@startuml`, if the block gave one.
    getter name : String?
    getter title : String?
    getter header : String?
    getter footer : String?
    getter caption : String?
    getter elements : Array(Element)
    getter skinparams : Hash(String, String)
    # `hide footbox`.
    getter? footbox : Bool
    # `false` when the source never closed its `@startuml` with an
    # `@enduml`, or never opened one.
    getter? complete : Bool

    def initialize(@name, @title, @header, @footer, @caption, @elements,
                   @participants : Array(Participant), @skinparams,
                   @footbox, @complete)
    end

    # Columns in the order they are drawn: **a stable sort, by `order`,
    # of the participants in the order they were last inserted, where a
    # participant with no `order` counts as 0.**
    #
    # That is the oracle's `addWithOrder`, which inserts before the first
    # participant whose order is strictly greater. "Inserted" is first
    # mention, first declaration, or any re-declaration, which moves a
    # participant to the end of its order group and ignores the `order`
    # it gives. So `participant Big order 99` written first still draws
    # last, `order 0` keeps its place among the unordered, and a
    # negative order draws before all of them (`02-participants.md`,
    # *Column order*, transcripts 23-36).
    #
    # ```
    # d = PlantUML.parse("participant Big order 99\nZed -> Amy : x")
    # d.participants.map(&.id) # => ["Zed", "Amy", "Big"]
    # d = PlantUML.parse("Zed -> Amy : x\nparticipant Neg order -1")
    # d.participants.map(&.id) # => ["Neg", "Zed", "Amy"]
    # ```
    def participants : Array(Participant)
      @participants.each_with_index.to_a
        .sort_by! { |(p, i)| {p.order || 0, i} }
        .map(&.[0])
    end

    def participant?(id : String) : Participant?
      @participants.find { |p| p.id == id }
    end

    def messages : Array(Message)
      elements.compact_map(&.as?(Message))
    end

    def notes : Array(Note)
      elements.compact_map(&.as?(Note))
    end

    # Every line this shard will not draw, in source order.
    def unsupported : Array(Unsupported)
      elements.compact_map(&.as?(Unsupported))
    end

    # True when nothing in the diagram is unsupported and the block is
    # closed -- the only condition under which a renderer may draw it
    # without also telling the reader something is missing.
    def renderable? : Bool
      complete? && unsupported.empty?
    end
  end
end
