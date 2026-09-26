# Area 01 of ../formal-spec/: the frame, comments, line joining, case,
# whitespace, the diagram-type dispatch, newpage, and
# title/header/footer/caption/legend.
#
# Every transcript number (Tnn) is in ../formal-spec/01-lexical-and-frame.md,
# measured under PlantUML 1.2026.3 / 208af3a. Every Dnn is a row of that
# document's "Where burl differs".
#
# Numbering: "message <n>" counts messages only; "element <n>" and
# "line <n>" count as PlantUML.parse does -- elements in stream order,
# lines as 1-based source lines.
#
# A @differs scenario asserts what src/plantuml.cr does TODAY. Unless its
# comment says "deliberate", the departure is a finding with no recorded
# reason: the scenario pins current behaviour so that a change to it is
# seen, and the paired @oracle scenario states what the oracle does.

Feature: The lexical layer and the frame of a PlantUML sequence diagram

  # ---------------------------------------------------------------- the frame

  # CONFORMANCE.md: "parses a bare body with no @startuml frame at all"
  @parser
  Scenario: A bare body with no frame parses and is renderable
    Given the diagram:
      """
      Alice -> Bob : hi
      """
    When it is parsed
    Then it is renderable
    And there are 1 messages

  # T2
  @oracle
  Scenario: Pipe mode draws a bare body as if it were framed
    Given the diagram:
      """
      Alice -> Bob : hi
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle draws, left to right: Alice, Bob

  # T3
  @oracle
  Scenario: File mode finds no diagram in a bare body
    Given the diagram:
      """
      Alice -> Bob : hi
      """
    When it is run through the oracle in file mode
    Then the oracle exits 100
    And the oracle writes 0 files
    And the oracle's output contains "No diagram found"

  # CONFORMANCE.md: "reads the name a @startuml line carries"
  @parser
  Scenario: The text after @startuml is the diagram's name
    Given the diagram:
      """
      @startuml my-diagram
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is named "my-diagram"
    And it is renderable

  # T4
  @oracle
  Scenario: The name after @startuml names the output file in file mode
    Given the diagram:
      """
      @startuml my-diagram
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle in file mode
    Then the oracle exits 0
    And the oracle writes a file named "my-diagram.utxt"

  # CONFORMANCE.md: "is incomplete when @startuml is never closed"
  # Agrees with file mode (T6), not with pipe mode (T5); open question Q2.
  @parser
  Scenario: A @startuml that is never closed is not renderable
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      """
    When it is parsed
    Then it is not renderable

  # T5
  @oracle
  Scenario: Pipe mode closes an unclosed @startuml and draws it
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle draws, left to right: Alice, Bob

  # T6
  @oracle
  Scenario: File mode draws nothing for an unclosed @startuml
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      """
    When it is run through the oracle in file mode
    Then the oracle exits 100
    And the oracle writes 0 files

  # CONFORMANCE.md: "refuses a second @startuml in one source". Deliberate.
  @differs
  Scenario: A second diagram in one source is refused
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      @enduml
      @startuml
      Carol -> Dave : two
      @enduml
      """
    When it is parsed
    Then line 4 is unsupported as "a second @startuml in one source"
    And it is not renderable

  # T7
  @oracle
  Scenario: Pipe mode draws every diagram in the source, one after another
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      @enduml
      @startuml
      Carol -> Dave : two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "Alice"
    And the oracle's output contains "Carol"

  # T8
  @oracle
  Scenario: File mode writes one file per diagram
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      @enduml
      @startuml
      Carol -> Dave : two
      @enduml
      """
    When it is run through the oracle in file mode
    Then the oracle exits 0
    And the oracle writes 2 files

  # D19. Deliberate: the same rule as a second diagram.
  @differs
  Scenario: A @startuml inside an open diagram is refused
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      @startuml
      Carol -> Dave : two
      @enduml
      """
    When it is parsed
    Then line 3 is unsupported as "a second @startuml in one source"

  # T9
  @oracle
  Scenario: A second @startuml restarts the diagram and discards what came before
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      @startuml
      Carol -> Dave : two
      @enduml
      """
    When it is run through the oracle
    Then the oracle draws, left to right: Carol, Dave
    And the oracle's output does not contain "Alice"

  # D1. Finding, not deliberate.
  @differs
  Scenario: A line before @startuml is parsed as part of the diagram
    Given the diagram:
      """
      Zed -> Yan : before
      @startuml
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then there are 4 participants
    And it is renderable

  # T10
  @oracle
  Scenario: A line before @startuml is ignored
    Given the diagram:
      """
      Zed -> Yan : before
      @startuml
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle draws, left to right: Alice, Bob
    And the oracle's output does not contain "Zed"

  # D1. Finding, not deliberate.
  @differs
  Scenario: A line after @enduml is parsed as part of the diagram
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      @enduml
      Zed -> Yan : after
      """
    When it is parsed
    Then there are 4 participants

  # T11
  @oracle
  Scenario: A line after @enduml is ignored
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      @enduml
      Zed -> Yan : after
      """
    When it is run through the oracle
    Then the oracle draws, left to right: Alice, Bob
    And the oracle's output does not contain "Zed"

  # D2. Finding, not deliberate.
  @differs
  Scenario: Parsing continues past a mismatched @end directive
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      @endmindmap
      Carol -> Dave : after
      """
    When it is parsed
    Then there are 2 messages
    And it is renderable

  # T12
  @oracle
  Scenario: Any @end directive closes a @startuml diagram
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      @endmindmap
      Carol -> Dave : after
      """
    When it is run through the oracle
    Then the oracle draws, left to right: Alice, Bob
    And the oracle's output does not contain "Carol"

  # Agrees with T13 in outcome: neither draws it.
  @parser
  Scenario: An upper-case @STARTUML is not a start directive
    Given the diagram:
      """
      @STARTUML
      Alice -> Bob : hi
      @ENDUML
      """
    When it is parsed
    Then line 1 is unsupported as "@STARTUML"
    And it is not renderable

  # T13 -- line 2, because pipe mode wrapped the unmarked input
  @oracle
  Scenario: The oracle rejects an upper-case @STARTUML as a syntax error
    Given the diagram:
      """
      @STARTUML
      Alice -> Bob : hi
      @ENDUML
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle reports a syntax error on line 2

  @parser
  Scenario: Leading whitespace before @startuml and @enduml is allowed
    Given the diagram:
      """
         @startuml
      Alice -> Bob : hi
         @enduml
      """
    When it is parsed
    Then it is renderable
    And there are 1 messages

  # T14
  @oracle
  Scenario: The oracle accepts indented @startuml and @enduml
    Given the diagram:
      """
         @startuml
      Alice -> Bob : hi
         @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle draws, left to right: Alice, Bob

  # D3. Finding, not deliberate.
  @differs
  Scenario: A backslash start directive is not recognised
    Given the diagram:
      """
      \startuml
      Alice -> Bob : hi
      \enduml
      """
    When it is parsed
    Then line 1 is unsupported as "\startuml"
    And it is not renderable

  # T15
  @oracle
  Scenario: The oracle accepts \startuml and \enduml
    Given the diagram:
      """
      \startuml
      Alice -> Bob : hi
      \enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle draws, left to right: Alice, Bob

  # ---------------------------------------------------------------- dispatch

  # CONFORMANCE.md: "refuses a diagram type that is not a sequence diagram"
  @parser
  Scenario: Another diagram type is refused by its start directive
    Given the diagram:
      """
      @startmindmap
      * root
      ** child
      @endmindmap
      """
    When it is parsed
    Then line 1 is unsupported as "@startmindmap"
    And it is not renderable

  # T16
  @oracle
  Scenario: The oracle draws another diagram type with its own factory
    Given the diagram:
      """
      @startmindmap
      * root
      ** child
      @endmindmap
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "root"

  # T17
  @oracle
  Scenario: An unknown type word is refused by the oracle
    Given the diagram:
      """
      @startfoo
      Alice -> Bob : hi
      @endfoo
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle's output contains "Diagram not supported by this release of PlantUML"

  # T18, row t01
  @oracle
  Scenario: A @startuml body with a message is a sequence diagram
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      @enduml
      """
    When it is syntax-checked by the oracle
    Then the oracle exits 0
    And the oracle's output contains "SEQUENCE"

  # T18, row t65; T19
  @oracle
  Scenario: A @startuml body the sequence grammar rejects is dispatched to another type
    Given the diagram:
      """
      @startuml
      class Foo
      @enduml
      """
    When it is syntax-checked by the oracle
    Then the oracle's output contains "CLASS"

  # CONFORMANCE.md "Where this shard differs": a rejected line stays one
  # Unsupported element. Deliberate.
  @differs
  Scenario: A line of another diagram type is one unsupported element, not a reclassification
    Given the diagram:
      """
      @startuml
      class Foo
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "class"
    And it is not renderable

  # T18, row t67; T20
  @oracle
  Scenario: A body with no participants is not a sequence diagram
    Given the diagram:
      """
      @startuml
      title Only
      @enduml
      """
    When it is syntax-checked by the oracle
    Then the oracle's output contains "CLASS"

  # D4. Finding, not deliberate.
  @differs
  Scenario: A body with a title and no participants is renderable
    Given the diagram:
      """
      @startuml
      title Only
      @enduml
      """
    When it is parsed
    Then the diagram is titled "Only"
    And there are 0 participants
    And it is renderable

  # T18, row t64; T21
  @oracle
  Scenario: A line starting with the word Title is a title, and the diagram is then not a sequence diagram
    Given the diagram:
      """
      @startuml
      Title -> Bob : hi
      @enduml
      """
    When it is syntax-checked by the oracle
    Then the oracle's output contains "CLASS"

  # D4. The title reading agrees with the oracle (G19 comes first);
  # renderable with no participants does not.
  @differs
  Scenario: A line starting with the word Title is read as a title
    Given the diagram:
      """
      @startuml
      Title -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "-> Bob : hi"
    And there are 0 participants
    And it is renderable

  # T22
  @oracle
  Scenario: An empty frame draws the welcome screen and exits 0
    Given the diagram:
      """
      @startuml
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "Welcome to PlantUML!"

  # D4. Finding, not deliberate.
  @differs
  Scenario: An empty frame is renderable
    Given the diagram:
      """
      @startuml
      @enduml
      """
    When it is parsed
    Then there are 0 participants
    And it is renderable

  # T23
  @oracle
  Scenario: A frame holding only a blank line is an empty-description error
    Given the diagram:
      """
      @startuml

      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle's output contains "Empty description"

  # T24
  @oracle
  Scenario: A frame holding only a comment draws the welcome screen
    Given the diagram:
      """
      @startuml
      ' only a comment
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "Welcome to PlantUML!"

  # ---------------------------------------------------------------- comments

  # CONFORMANCE.md: "drops a ' line comment and a /' block '/ comment"
  @parser
  Scenario: A line comment is dropped, indented or not
    Given the diagram:
      """
      @startuml
      ' a line comment
          ' an indented comment
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then element 1 is a Message
    And there are 1 messages
    And it is renderable

  # T25
  @oracle
  Scenario: The oracle drops line comments, indented or not
    Given the diagram:
      """
      @startuml
      ' a line comment
          ' an indented comment
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle draws, left to right: Alice, Bob

  # CONFORMANCE.md: "drops a ' line comment and a /' block '/ comment"
  # (the trailing-quote half)
  @parser
  Scenario: A quote inside a label is text
    Given the diagram:
      """
      @startuml
      Alice -> Bob : don't ' stop
      @enduml
      """
    When it is parsed
    Then message 1 is labelled "don't ' stop"

  # T26
  @oracle
  Scenario: The oracle draws a quote inside a label
    Given the diagram:
      """
      @startuml
      Alice -> Bob : don't ' stop
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output contains "don't ' stop"

  @parser
  Scenario: A trailing quote is text while a leading quote comments out the whole line
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one ' two
      ' Carol -> Dave : x
      @enduml
      """
    When it is parsed
    Then there are 1 messages
    And message 1 is labelled "one ' two"
    And there are 2 participants

  # T27
  @oracle
  Scenario: The oracle keeps a trailing quote and drops a commented-out message
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one ' two
      ' Carol -> Dave : x
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output contains "one ' two"
    And the oracle's output does not contain "Carol"

  @parser
  Scenario: A multi-line block comment is dropped with everything inside it
    Given the diagram:
      """
      @startuml
      /' a block
      Alice -> Bob : hidden
      comment '/
      Alice -> Bob : shown
      @enduml
      """
    When it is parsed
    Then there are 1 messages
    And message 1 is labelled "shown"

  # T28
  @oracle
  Scenario: The oracle drops a multi-line block comment
    Given the diagram:
      """
      @startuml
      /' a block
      Alice -> Bob : hidden
      comment '/
      Alice -> Bob : shown
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output contains "shown"
    And the oracle's output does not contain "hidden"

  # T29
  @parser
  Scenario: A one-line block comment is dropped
    Given the diagram:
      """
      @startuml
      /' one line block '/
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then element 1 is a Message
    And there are 1 messages

  # D5. Finding: the line is discarded, which src/plantuml.cr's own design
  # says cannot happen.
  @differs
  Scenario: A leading inline block comment drops the rest of its line
    Given the diagram:
      """
      @startuml
      /' lead '/ Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then there are 0 messages
    And it is renderable

  # T30
  @oracle
  Scenario: The oracle keeps the text after a leading inline block comment
    Given the diagram:
      """
      @startuml
      /' lead '/ Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle draws, left to right: Alice, Bob
    And the oracle's output contains "hi"

  # D6. Finding, not deliberate.
  @differs
  Scenario: A trailing inline block comment stays in the label
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi /' tail '/
      @enduml
      """
    When it is parsed
    Then message 1 is labelled "hi /' tail '/"

  # T31
  @oracle
  Scenario: The oracle removes a trailing inline block comment
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi /' tail '/
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output does not contain "tail"

  @parser
  Scenario: A block comment in the middle of a line is text
    Given the diagram:
      """
      @startuml
      Alice -> Bob : a /' mid '/ b
      @enduml
      """
    When it is parsed
    Then message 1 is labelled "a /' mid '/ b"

  # T32
  @oracle
  Scenario: The oracle draws a mid-line block comment verbatim
    Given the diagram:
      """
      @startuml
      Alice -> Bob : a /' mid '/ b
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output contains "a /' mid '/ b"

  # D7. Finding, not deliberate.
  @differs
  Scenario: A close marker followed by text ends a block comment
    Given the diagram:
      """
      @startuml
      /' open
      '/ Carol -> Dave : after close
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then there are 1 messages
    And it is renderable

  # T33
  @oracle
  Scenario: A close marker that does not end its line does not close the comment
    Given the diagram:
      """
      @startuml
      /' open
      '/ Carol -> Dave : after close
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle's output contains "Empty description"

  # T34
  @parser
  Scenario: A close marker at the end of a line with text before it ends the comment
    Given the diagram:
      """
      @startuml
      /' open
      close '/
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then there are 1 messages
    And message 1 is labelled "hi"

  # Agrees with T35 in outcome: neither draws a diagram.
  @parser
  Scenario: An unclosed block comment makes the diagram not renderable
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      /' never closed
      Carol -> Dave : x
      @enduml
      """
    When it is parsed
    Then it is not renderable

  # T35
  @oracle
  Scenario: An unclosed block comment eats @enduml, leaving the welcome screen
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      /' never closed
      Carol -> Dave : x
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "Welcome to PlantUML!"

  # ---------------------------------------------------------------- joining

  # D8. Finding, not deliberate.
  @differs
  Scenario: A trailing backslash does not join the next line
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one \
      two
      @enduml
      """
    When it is parsed
    Then line 3 is unsupported as "two"
    And it is not renderable

  # T36
  @oracle
  Scenario: A trailing backslash joins the next line with nothing between
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one \
      two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "one two"

  # D8
  @differs
  Scenario: A message split after its arrow is two unsupported lines
    Given the diagram:
      """
      @startuml
      Alice -> \
      Bob : hi
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "Alice"
    And line 3 is unsupported as "Bob"

  # T37
  @oracle
  Scenario: Line joining works in the middle of a message
    Given the diagram:
      """
      @startuml
      Alice -> \
      Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle draws, left to right: Alice, Bob

  @parser
  Scenario: A line ending in an even run of backslashes stands alone
    Given the diagram:
      """
      @startuml
      Alice -> Bob : ends in two \\\\
      Carol -> Dave : next
      @enduml
      """
    When it is parsed
    Then there are 2 messages

  # T38
  @oracle
  Scenario: The oracle does not join a line ending in an even run of backslashes
    Given the diagram:
      """
      @startuml
      Alice -> Bob : ends in two \\\\
      Carol -> Dave : next
      @enduml
      """
    When it is run through the oracle
    Then the oracle draws, left to right: Alice, Bob, Carol, Dave

  # T39
  @oracle
  Scenario: A comment line between the halves of a joined line is skipped
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one \
      ' a comment between
      two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "one two"

  # ---------------------------------------------------------------- whitespace and case

  # T40
  @parser
  Scenario: Blank and whitespace-only lines are ignored
    Given the diagram:
      """
      @startuml


      Alice -> Bob : hi


      @enduml
      """
    When it is parsed
    Then element 1 is a Message
    And there are 1 messages
    And it is renderable

  # T41 (the transcript also has leading and trailing tabs)
  @parser
  Scenario: Leading and trailing whitespace on a line changes nothing
    Given the diagram:
      """
      @startuml
          Alice -> Bob : hi
              Bob -> Alice : back
      @enduml
      """
    When it is parsed
    Then there are 2 messages
    And message 1 is labelled "hi"
    And message 2 is labelled "back"

  # T41
  @oracle
  Scenario: The oracle ignores leading and trailing whitespace
    Given the diagram:
      """
      @startuml
          Alice -> Bob : hi
              Bob -> Alice : back
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "back"

  # T42 -- the separator after "title" is U+00A0
  @parser
  Scenario: A non-breaking space separates a keyword from its text
    Given the diagram:
      """
      @startuml
      title NbspTitle
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "NbspTitle"

  # T42
  @oracle
  Scenario: The oracle accepts a non-breaking space as a separator
    Given the diagram:
      """
      @startuml
      title NbspTitle
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle exits 0
    And the oracle's output contains "NbspTitle"

  # CONFORMANCE.md "Where this shard differs": case of a keyword. T60.
  @parser
  Scenario: The title keyword is case-insensitive
    Given the diagram:
      """
      @startuml
      TITLE Upper
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "Upper"

  # T60
  @oracle
  Scenario: The oracle reads TITLE as title
    Given the diagram:
      """
      @startuml
      TITLE Upper
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output contains "Upper"

  # T75 minus the legend, which burl refuses
  @parser
  Scenario: The header, footer and caption keywords are case-insensitive
    Given the diagram:
      """
      @startuml
      HEADER Up
      Footer Mixed
      CAPTION Cap
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's header is "Up"
    And the diagram's footer is "Mixed"
    And the diagram's caption is "Cap"

  # T75
  @oracle
  Scenario: The oracle reads header, footer, caption and legend in any case
    Given the diagram:
      """
      @startuml
      HEADER Up
      Footer Mixed
      CAPTION Cap
      LEGEND
      Leg
      END LEGEND
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle exits 0
    And the oracle's output contains "Up"
    And the oracle's output contains "Mixed"
    And the oracle's output contains "Cap"
    And the oracle's output contains "Leg"

  # ---------------------------------------------------------------- newpage

  # D9. Finding: refused, but as OutOfScope rather than NotImplemented.
  @differs
  Scenario: newpage is refused
    Given the diagram:
      """
      @startuml
      Alice -> Bob : page one
      newpage
      Carol -> Dave : page two
      @enduml
      """
    When it is parsed
    Then line 3 is unsupported as "newpage"
    And it is not renderable

  # T43
  @oracle
  Scenario: The utxt backend draws a newpage as a rule across every lifeline
    Given the diagram:
      """
      @startuml
      Alice -> Bob : page one
      newpage
      Carol -> Dave : page two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle draws, left to right: Alice, Bob, Carol, Dave
    And the oracle's output contains "═"

  # T43
  @oracle
  Scenario: File mode writes one file per page
    Given the diagram:
      """
      @startuml
      Alice -> Bob : page one
      newpage
      Carol -> Dave : page two
      @enduml
      """
    When it is run through the oracle in file mode
    Then the oracle exits 0
    And the oracle writes 2 files

  # T43
  @oracle
  Scenario: Pipe-mode svg emits only the first page
    Given the diagram:
      """
      @startuml
      Alice -> Bob : page one
      newpage
      Carol -> Dave : page two
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output contains "page one"
    And the oracle's output does not contain "page two"

  # T44; open question Q1
  @oracle
  Scenario: A newpage title is not drawn by 1.2026.3
    Given the diagram:
      """
      @startuml
      Alice -> Bob : page one
      newpage Second Page
      Alice -> Bob : page two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output does not contain "Second Page"

  # D9
  @differs
  Scenario: @newpage is refused
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      @newpage
      Alice -> Bob : two
      @enduml
      """
    When it is parsed
    Then line 3 is unsupported as "@newpage"

  # T46
  @oracle
  Scenario: @newpage is newpage
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      @newpage
      Alice -> Bob : two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "═"

  # T47
  @oracle
  Scenario: NEWPAGE in upper case is newpage
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      NEWPAGE
      Alice -> Bob : two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output contains "═"

  # D9
  @differs
  Scenario: ignore newpage is refused
    Given the diagram:
      """
      @startuml
      ignore newpage
      Alice -> Bob : one
      newpage
      Alice -> Bob : two
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "ignore"
    And line 4 is unsupported as "newpage"

  # T45
  @oracle
  Scenario: ignore newpage makes every later newpage a no-op
    Given the diagram:
      """
      @startuml
      ignore newpage
      Alice -> Bob : one
      newpage
      Alice -> Bob : two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output does not contain "═"

  # D9
  @differs
  Scenario: autonewpage is refused
    Given the diagram:
      """
      @startuml
      autonewpage 1
      Alice -> Bob : one
      Alice -> Bob : two
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "autonewpage"

  # T48
  @oracle
  Scenario: autonewpage parses and does nothing
    Given the diagram:
      """
      @startuml
      autonewpage 1
      Alice -> Bob : one
      Alice -> Bob : two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output does not contain "═"

  # ---------------------------------------------------------------- title

  # CONFORMANCE.md: "reads title, header, footer and caption". T49 minus
  # the one-line legend (D17).
  @parser
  Scenario: title, header, footer and caption each take the rest of their line
    Given the diagram:
      """
      @startuml
      title Hello
      header Head
      footer Foot
      caption Cap
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "Hello"
    And the diagram's header is "Head"
    And the diagram's footer is "Foot"
    And the diagram's caption is "Cap"
    And it is renderable

  # T49
  @oracle
  Scenario: The utxt backend draws the title and nothing else of the five
    Given the diagram:
      """
      @startuml
      title Hello
      header Head
      footer Foot
      caption Cap
      legend Leg
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output contains "Hello"
    And the oracle's output does not contain "Head"
    And the oracle's output does not contain "Foot"

  # T49
  @oracle
  Scenario: The svg backend draws all five
    Given the diagram:
      """
      @startuml
      title Hello
      header Head
      footer Foot
      caption Cap
      legend Leg
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output matches transcript 49 of 01-lexical-and-frame.md

  # D10. Finding, not deliberate.
  @differs
  Scenario: A colon after title stays in the title text
    Given the diagram:
      """
      @startuml
      title: Colon Title
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled ": Colon Title"

  # T50
  @oracle
  Scenario: A colon after title is a separator
    Given the diagram:
      """
      @startuml
      title: Colon Title
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output contains "Colon Title"
    And the oracle's output does not contain ": Colon Title"

  # D11. Finding, not deliberate.
  @differs
  Scenario: A quoted title keeps its quotes
    Given the diagram:
      """
      @startuml
      title "Quoted Title"
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's title reads:
      """
      "Quoted Title"
      """

  # T51
  @oracle
  Scenario: A quoted title loses its quotes
    Given the diagram:
      """
      @startuml
      title "Quoted Title"
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output matches transcript 51 of 01-lexical-and-frame.md

  # CONFORMANCE.md: "reads a multi-line title terminated by end title". T52.
  @parser
  Scenario: A bare title line opens a block that end title closes
    Given the diagram:
      """
      @startuml
      title
        First line
        Second line
      end title
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's title reads:
      """
      First line
      Second line
      """
    And there are 1 messages

  # T52
  @oracle
  Scenario: The oracle draws a block title line by line
    Given the diagram:
      """
      @startuml
      title
        First line
        Second line
      end title
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output contains "First line"
    And the oracle's output contains "Second line"

  # T53
  @parser
  Scenario: endtitle closes a title block
    Given the diagram:
      """
      @startuml
      title
      One
      endtitle
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "One"
    And there are 1 messages

  # T54
  @parser
  Scenario: END TITLE in upper case closes a title block
    Given the diagram:
      """
      @startuml
      title
      One
      END TITLE
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "One"

  # D12. Finding: burl is more lenient.
  @differs
  Scenario: Two spaces between end and title still close the block
    Given the diagram:
      """
      @startuml
      title
      One
      end  title
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "One"
    And it is renderable

  # T55
  @oracle
  Scenario: Two spaces between end and title are not a terminator
    Given the diagram:
      """
      @startuml
      title
      One
      end  title
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle reports a syntax error on line 2

  # D18: the outcome agrees with T56
  @parser
  Scenario: An unclosed title block makes the diagram not renderable
    Given the diagram:
      """
      @startuml
      title
      One
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then it is not renderable

  # T56
  @oracle
  Scenario: An unclosed title block is a syntax error on the title line
    Given the diagram:
      """
      @startuml
      title
      One
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle reports a syntax error on line 2

  # D13. Finding, not deliberate.
  @differs
  Scenario: An empty title block gives an empty title
    Given the diagram:
      """
      @startuml
      title
      end title
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's title is empty
    And it is renderable

  # T57
  @oracle
  Scenario: An empty title block is an error
    Given the diagram:
      """
      @startuml
      title
      end title
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle's output contains "No title defined"

  # D14. Finding, not deliberate.
  @differs
  Scenario: A title with no letter or digit is accepted
    Given the diagram:
      """
      @startuml
      title ---
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "---"
    And it is renderable

  # T58
  @oracle
  Scenario: A title with no letter, digit, underscore or dot is a syntax error
    Given the diagram:
      """
      @startuml
      title ---
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle reports a syntax error on line 2

  # T77
  @parser
  Scenario: A title of dots is accepted
    Given the diagram:
      """
      @startuml
      title ...
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "..."

  # T77
  @oracle
  Scenario: The oracle accepts a title of dots
    Given the diagram:
      """
      @startuml
      title ...
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle exits 0
    And the oracle's output contains "..."

  # T59
  @parser
  Scenario: The last title wins
    Given the diagram:
      """
      @startuml
      title First
      title Second
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "Second"

  # T59
  @oracle
  Scenario: The oracle draws only the last title
    Given the diagram:
      """
      @startuml
      title First
      title Second
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output contains "Second"
    And the oracle's output does not contain "First"

  # T61
  @parser
  Scenario: A title may come after the messages
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      title Late
      @enduml
      """
    When it is parsed
    Then the diagram is titled "Late"
    And there are 1 messages

  # T62: the parser keeps \n verbatim; the renderer must break the line there.
  @parser
  Scenario: A backslash-n in a title is kept verbatim by the parser
    Given the diagram:
      """
      @startuml
      title A \n B
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram is titled "A \n B"

  # T62
  @oracle
  Scenario: The oracle breaks a title at backslash-n
    Given the diagram:
      """
      @startuml
      title A \n B
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output matches transcript 62 of 01-lexical-and-frame.md

  # T63
  @parser
  Scenario: Indentation inside a title block is not part of the title
    Given the diagram:
      """
      @startuml
      title
        a
          b
      end title
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's title reads:
      """
      a
      b
      """

  # D15. Finding, not deliberate.
  @differs
  Scenario: A comment line inside a title block becomes title text
    Given the diagram:
      """
      @startuml
      title
      ' hidden
      One
      end title
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's title reads:
      """
      ' hidden
      One
      """

  # T64
  @oracle
  Scenario: A comment line inside a title block is removed
    Given the diagram:
      """
      @startuml
      title
      ' hidden
      One
      end title
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output contains "One"
    And the oracle's output does not contain "hidden"

  # T65
  @parser
  Scenario: A blank line inside a title block is kept
    Given the diagram:
      """
      @startuml
      title
      One

      Two
      end title
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's title reads:
      """
      One

      Two
      """

  # ---------------------------------------------------------------- header, footer, caption

  # D16. Finding, not deliberate.
  @differs
  Scenario: An alignment word before header or footer is refused
    Given the diagram:
      """
      @startuml
      left header Left Head
      right footer Right Foot
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "left"
    And line 3 is unsupported as "right"

  # T66
  @oracle
  Scenario: header and footer take left, right or center
    Given the diagram:
      """
      @startuml
      left header Left Head
      right footer Right Foot
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle exits 0
    And the oracle's output contains "Left Head"
    And the oracle's output contains "Right Foot"

  # D10. Finding, not deliberate.
  @differs
  Scenario: A colon after header, footer or caption stays in the text
    Given the diagram:
      """
      @startuml
      header: Colon Head
      footer: Colon Foot
      caption: Colon Cap
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's header is ": Colon Head"
    And the diagram's footer is ": Colon Foot"
    And the diagram's caption is ": Colon Cap"

  # T67
  @oracle
  Scenario: A colon after header, footer or caption is a separator
    Given the diagram:
      """
      @startuml
      header: Colon Head
      footer: Colon Foot
      caption: Colon Cap
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output does not contain ": Colon"
    And the oracle's output contains "Colon Head"

  # CONFORMANCE.md: "reads a multi-line title terminated by end title"
  # (the "etc." half). T68 without the aligned header.
  @parser
  Scenario: footer and caption open blocks closed by end footer and end caption
    Given the diagram:
      """
      @startuml
      footer
      F1
      end footer
      caption
      C1
      end caption
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's footer is "F1"
    And the diagram's caption is "C1"
    And there are 1 messages

  # D16. Finding, not deliberate.
  @differs
  Scenario: An aligned header block is refused line by line
    Given the diagram:
      """
      @startuml
      center header
      H1
      H2
      endheader
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "center"
    And line 3 is unsupported as "H1"
    And line 5 is unsupported as "endheader"

  # T68
  @oracle
  Scenario: An aligned header block closed by endheader is drawn
    Given the diagram:
      """
      @startuml
      center header
      H1
      H2
      endheader
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle exits 0
    And the oracle's output contains "H2"

  # D13. Finding, not deliberate.
  @differs
  Scenario: An empty caption block gives an empty caption
    Given the diagram:
      """
      @startuml
      caption
      end caption
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's caption is empty
    And it is renderable

  # T69
  @oracle
  Scenario: An empty caption block is an error
    Given the diagram:
      """
      @startuml
      caption
      end caption
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle's output contains "No caption defined"

  # D13. Finding, not deliberate.
  @differs
  Scenario: An empty header block gives an empty header
    Given the diagram:
      """
      @startuml
      header
      end header
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the diagram's header is empty
    And it is renderable

  # T70
  @oracle
  Scenario: An empty header block is an error
    Given the diagram:
      """
      @startuml
      header
      end header
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle's output contains "Empty header"

  # ---------------------------------------------------------------- legend

  # CONFORMANCE.md: legend ... end legend, "not yet". Deliberate: not implemented.
  @parser
  Scenario: A legend block is refused by name and the rest still parses
    Given the diagram:
      """
      @startuml
      legend
      L1
      L2
      end legend
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "legend"
    And there are 1 messages
    And it is not renderable

  # T71
  @oracle
  Scenario: The oracle draws a legend block below the diagram
    Given the diagram:
      """
      @startuml
      legend
      L1
      L2
      end legend
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle exits 0
    And the oracle's output contains "L2"

  # T72
  @oracle
  Scenario: A legend block takes an alignment and closes with endlegend
    Given the diagram:
      """
      @startuml
      legend right
      L1
      endlegend
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle exits 0
    And the oracle's output matches transcript 72 of 01-lexical-and-frame.md

  # T73
  @oracle
  Scenario: legend top puts the legend above the diagram
    Given the diagram:
      """
      @startuml
      legend top left
      L1
      end legend
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle's output matches transcript 73 of 01-lexical-and-frame.md

  # D17. Finding: a parser bug -- the one-line form is taken for a block
  # opener and the rest of the source is skipped.
  @differs
  Scenario: A one-line legend swallows the rest of the source
    Given the diagram:
      """
      @startuml
      legend Single Line Legend
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "legend"
    And there are 0 messages
    And it is not renderable

  # T74
  @oracle
  Scenario: A one-line legend is drawn
    Given the diagram:
      """
      @startuml
      legend Single Line Legend
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle as svg
    Then the oracle exits 0
    And the oracle's output contains "Single Line Legend"
    And the oracle's output contains "hi"

  # ---------------------------------------------------------------- pausing

  # Agrees with the out-of-scope rule for ! lines.
  @parser
  Scenario: !exit is refused by name
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      !exit
      Carol -> Dave : two
      @enduml
      """
    When it is parsed
    Then line 3 is unsupported as "!exit"

  # T76
  @oracle
  Scenario: !exit ends the diagram
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      !exit
      Carol -> Dave : two
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle draws, left to right: Alice, Bob
    And the oracle's output does not contain "Carol"

  # G25; UNMEASURED (open question Q5)
  @unmeasured
  Scenario: Lines between @pause and @unpause are not part of the diagram
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      @pause
      Carol -> Dave : two
      @unpause
      Alice -> Bob : three
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output does not contain "Carol"
    And the oracle's output contains "three"

  # G25; UNMEASURED (open question Q5)
  @unmeasured
  Scenario: An @append line inside a pause is part of the diagram
    Given the diagram:
      """
      @startuml
      Alice -> Bob : one
      @pause
      @append Carol -> Dave : two
      @unpause
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output contains "Carol"
