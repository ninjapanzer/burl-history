# 07. Skinparam and style -- the claims of ../formal-spec/07-skinparam-and-style.md.
#
# Numbering: "element <n>" counts every element PlantUML.parse produces,
# 1-based, @startuml excluded; "message <n>" counts only Message
# elements, 1-based.
#
# Transcripts (Tn) are in 07-skinparam-and-style.md, run under PlantUML
# 1.2026.3, which lays out with puma unless `!pragma teoz true` is given.
# Geometry numbers in comments are SVG user units read by the probe
# directory's geo.pl; "canvas" is the SVG viewBox.
#
# @differs scenarios assert what burl's parser does TODAY where it
# departs from the oracle. Each names its row in the spec's "Where burl
# differs" (D1..D18 for the layout? list, the "Other departures" table
# otherwise). Most are gaps rather than decisions and flip when closed.

Feature: Skinparam and style

  # ---------------------------------------------------------------- parser

  # CONFORMANCE.md: `separates the layout-affecting skinparams from the cosmetic ones`; T12
  @parser
  Scenario: A skinparam line records its key and value
    Given the diagram:
      """
      @startuml
      skinparam sequenceMessageAlign right
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then element 1 is a Skinparam
    And skinparam "sequenceMessageAlign" is "right"

  # CONFORMANCE.md: `separates the layout-affecting skinparams from the cosmetic ones`; T12: 'ok' label x 44.39 -> 97.71
  @parser
  Scenario: sequenceMessageAlign is a layout skinparam
    Given the diagram:
      """
      @startuml
      skinparam sequenceMessageAlign right
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "sequenceMessageAlign" affects layout

  # CONFORMANCE.md: `separates the layout-affecting skinparams from the cosmetic ones`; T2: label wraps, reply y 104.48 -> 122.19
  @parser
  Scenario: maxMessageSize is a layout skinparam
    Given the diagram:
      """
      @startuml
      skinparam maxMessageSize 40
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "maxMessageSize" affects layout

  # CONFORMANCE.md: `separates the layout-affecting skinparams from the cosmetic ones`; T77: geometry identical to T1
  @parser
  Scenario: ArrowColor is not a layout skinparam
    Given the diagram:
      """
      @startuml
      skinparam ArrowColor red
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then skinparam "ArrowColor" does not affect layout

  # CONFORMANCE.md: `flattens a skinparam block into prefixed keys`; T16
  @parser
  Scenario: A skinparam block prefixes its name to each key inside it
    Given the diagram:
      """
      @startuml
      skinparam sequence {
        MessageAlign right
      }
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "sequenceMessageAlign" is "right"

  # T1 vs T31: the block form strokes the arrow exactly as the flat key does
  @parser
  Scenario: A flattened block key keeps its layout classification
    Given the diagram:
      """
      @startuml
      skinparam sequence {
        ArrowThickness 4
      }
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "sequenceArrowThickness" affects layout

  # CONFORMANCE.md: `reads the hide footbox directive`; T94: canvas 110x130 -> 110x91
  @parser
  Scenario: hide footbox hides the footbox
    Given the diagram:
      """
      @startuml
      hide footbox
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the footbox is hidden

  # T95: participant-tail count 0 -> 2
  @parser
  Scenario: show footbox after hide footbox shows it again
    Given the diagram:
      """
      @startuml
      hide footbox
      show footbox
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the footbox is shown

  # T101
  @parser
  Scenario: hide footbox is case-insensitive
    Given the diagram:
      """
      @startuml
      HIDE FOOTBOX
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the footbox is hidden

  # T102
  @parser
  Scenario: hide footbox applies from the last line of the source
    Given the diagram:
      """
      @startuml
      Alice -> Bob : hi
      hide footbox
      @enduml
      """
    When it is parsed
    Then the footbox is hidden

  # CONFORMANCE.md: `hide`/`show` of anything else -- not yet; T104
  @parser
  Scenario: hide unlinked is refused by name
    Given the diagram:
      """
      @startuml
      hide unlinked
      participant Alice
      participant Bob
      participant Idle
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "hide unlinked"

  # T109
  @parser
  Scenario: hide stereotype is refused by name
    Given the diagram:
      """
      @startuml
      hide stereotype
      participant Alice <<Svc>>
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "hide stereotype"

  # CONFORMANCE.md scope table: `!pragma` refused as a preprocessor directive; T115
  @parser
  Scenario: A pragma is refused as a preprocessor directive
    Given the diagram:
      """
      @startuml
      !pragma teoz true
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then line 2 is unsupported as "!pragma"

  # T89: the oracle refuses it too, exit 200
  @parser
  Scenario: A skinparam with no value is not renderable
    Given the diagram:
      """
      @startuml
      skinparam maxMessageSize
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then it is not renderable

  # T35: the only value of `style` that acts
  @parser
  Scenario: style strictuml is recorded as a layout skinparam
    Given the diagram:
      """
      @startuml
      skinparam style strictuml
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "style" is "strictuml"
    And skinparam "style" affects layout

  # ---------------------------------------------------------------- differs

  # D1; T22: Alice x 5 and Bob x 99.42 unchanged; only a warning banner
  @parser @differs
  Scenario: ParticipantPadding is classed as layout though the oracle ignores it
    Given the diagram:
      """
      @startuml
      skinparam ParticipantPadding 40
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "ParticipantPadding" affects layout

  # D2; T28: nothing moves
  @parser @differs
  Scenario: sequenceBoxPadding is classed as layout though the oracle ignores it
    Given the diagram:
      """
      @startuml
      skinparam sequenceBoxPadding 30
      box "B1"
      participant Alice
      participant Bob
      end box
      participant Carol
      Alice -> Carol : hi
      @enduml
      """
    When it is parsed
    Then skinparam "sequenceBoxPadding" affects layout

  # D3; T33: geometry identical to T32, dasharray still 5,5
  @parser @differs
  Scenario: lifelineStrategy is classed as layout though the oracle ignores it
    Given the diagram:
      """
      @startuml
      skinparam lifelineStrategy solid
      Alice -> Bob : go
      activate Bob
      Bob --> Alice : done
      deactivate Bob
      @enduml
      """
    When it is parsed
    Then skinparam "lifelineStrategy" affects layout

  # D4; T38: ref text x 78.59 in both
  @parser @differs
  Scenario: sequenceReferenceAlign is classed as layout though the oracle ignores it
    Given the diagram:
      """
      @startuml
      skinparam sequenceReferenceAlign right
      participant Alice
      participant Bob
      participant Carol
      Alice -> Carol : hi
      ref over Alice, Carol : x
      @enduml
      """
    When it is parsed
    Then skinparam "sequenceReferenceAlign" affects layout

  # D7; T4: wraps exactly as maxMessageSize does
  @parser @differs
  Scenario: wrapMessageWidth is classed as cosmetic though it wraps labels
    Given the diagram:
      """
      @startuml
      skinparam wrapMessageWidth 40
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "wrapMessageWidth" does not affect layout

  # D8; T55: participant boxes 44.79 -> 114 wide
  @parser @differs
  Scenario: MinClassWidth is classed as cosmetic though it widens participants
    Given the diagram:
      """
      @startuml
      skinparam MinClassWidth 100
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "MinClassWidth" does not affect layout

  # D11; T67: canvas 150x162 -> 300x324
  @parser @differs
  Scenario: dpi is classed as cosmetic though it scales the image
    Given the diagram:
      """
      @startuml
      skinparam dpi 192
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "dpi" does not affect layout

  # D17; T14 = T12: the oracle normalises the spelling
  @parser @differs
  Scenario: SequenceMessageAlignment is classed as cosmetic though it is sequenceMessageAlign
    Given the diagram:
      """
      @startuml
      skinparam SequenceMessageAlignment right
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "SequenceMessageAlignment" does not affect layout

  # D17; T15 = T12
  @parser @differs
  Scenario: sequence_message_align is classed as cosmetic though it is sequenceMessageAlign
    Given the diagram:
      """
      @startuml
      skinparam sequence_message_align right
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "sequence_message_align" does not affect layout

  # D17; T30 = T29: arrow stroke 1 -> 4 either way
  @parser @differs
  Scenario: ArrowThickness is classed as cosmetic though it is sequenceArrowThickness
    Given the diagram:
      """
      @startuml
      skinparam ArrowThickness 4
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "ArrowThickness" does not affect layout

  # D17; T25: the flattened key normalises to participantpadding, as ParticipantPadding does
  @parser @differs
  Scenario: A sequence block's ParticipantPadding is classed differently from the flat key
    Given the diagram:
      """
      @startuml
      skinparam sequence {
        ParticipantPadding 40
      }
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then skinparam "sequenceParticipantPadding" does not affect layout

  # D12; T100: the oracle hides the footbox, 110x130 -> 110x91
  @parser @differs
  Scenario: skinparam footbox hide leaves the footbox shown
    Given the diagram:
      """
      @startuml
      skinparam footbox hide
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then the footbox is shown

  # Other departures, strictuml row; T35: canvas height 162 -> 123, no participant-tail
  @parser @differs
  Scenario: style strictuml leaves the footbox shown
    Given the diagram:
      """
      @startuml
      skinparam style strictuml
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then the footbox is shown

  # Other departures, nameless and nested blocks; T17: the oracle applies MessageAlign right
  @parser @differs
  Scenario: A nameless skinparam block with a nested block is refused
    Given the diagram:
      """
      @startuml
      skinparam {
        sequence {
          ' a comment
          MessageAlign right
        }
      }
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then it is not renderable

  # Other departures, skinparamlocked; T19 = T12
  @parser @differs
  Scenario: skinparamlocked is refused
    Given the diagram:
      """
      @startuml
      skinparamlocked sequenceMessageAlign right
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then it is not renderable

  # Other departures, footbox off/on/hidefootbox; T96: the oracle hides the footbox
  @parser @differs
  Scenario: footbox off is refused
    Given the diagram:
      """
      @startuml
      footbox off
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then it is not renderable

  # Other departures, one-line block; T91: the oracle exits 200
  @parser @differs
  Scenario: A one-line skinparam block is read as a single parameter
    Given the diagram:
      """
      @startuml
      skinparam sequence { MessageAlign right }
      Alice -> Bob : hi
      @enduml
      """
    When it is parsed
    Then skinparam "sequence" is "{ MessageAlign right }"

  # Other departures, <style>; T82: the oracle widens each head by 26
  @parser @differs
  Scenario: A style block is refused
    Given the diagram:
      """
      @startuml
      <style>
      sequenceDiagram {
        participant {
          Padding 20
        }
      }
      </style>
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is parsed
    Then it is not renderable

  # ---------------------------------------------------------------- renderer

  # T2: 'hello' at y 66.96 and 'world' at y 84.67
  @renderer
  Scenario: maxMessageSize wraps a label that is wider than it
    Given the diagram:
      """
      @startuml
      skinparam maxMessageSize 40
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is laid out
    Then message 1's label is drawn on 2 lines

  # T5 = T2
  @renderer
  Scenario: A style MaximumWidth on arrows wraps a label as maxMessageSize does
    Given the diagram:
      """
      @startuml
      <style>
      sequenceDiagram {
        arrow {
          MaximumWidth 40
        }
      }
      </style>
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is laid out
    Then message 1's label is drawn on 2 lines

  # T1: 'ok' label x 44.39, near the arrow's left end
  @renderer
  Scenario: A message label is left-aligned by default
    Given the diagram:
      """
      @startuml

      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is laid out
    Then message 2's label is aligned left

  # T12: 'ok' label x 44.39 -> 97.71
  @renderer
  Scenario: sequenceMessageAlign right puts the label at the arrow's right end
    Given the diagram:
      """
      @startuml
      skinparam sequenceMessageAlign right
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is laid out
    Then message 2's label is aligned right

  # T8: 'hi' 34.39 -> 75.13
  @renderer
  Scenario: sequenceMessageAlign center centres the label
    Given the diagram:
      """
      @startuml
      skinparam sequenceMessageAlign center
      participant Alice
      participant Bob
      participant Carol
      Alice -> Carol : hi
      Carol -> Alice : yo
      Alice <-- Carol : back
      @enduml
      """
    When it is laid out
    Then message 1's label is aligned center

  # T9: L-to-R 'hi' stays at 34.39
  @renderer
  Scenario: sequenceMessageAlign direction puts a left-to-right label at its left end
    Given the diagram:
      """
      @startuml
      skinparam sequenceMessageAlign direction
      participant Alice
      participant Bob
      participant Carol
      Alice -> Carol : hi
      Carol -> Alice : yo
      Alice <-- Carol : back
      @enduml
      """
    When it is laid out
    Then message 1's label is aligned left

  # T9: R-to-L 'yo' 44.39 -> 112.75
  @renderer
  Scenario: sequenceMessageAlign direction puts a right-to-left label at its right end
    Given the diagram:
      """
      @startuml
      skinparam sequenceMessageAlign direction
      participant Alice
      participant Bob
      participant Carol
      Alice -> Carol : hi
      Carol -> Alice : yo
      Alice <-- Carol : back
      @enduml
      """
    When it is laid out
    Then message 2's label is aligned right

  # T10: L-to-R 'hi' 34.39 -> 105.86
  @renderer
  Scenario: sequenceMessageAlign reverseDirection puts a left-to-right label at its right end
    Given the diagram:
      """
      @startuml
      skinparam sequenceMessageAlign reverseDirection
      participant Alice
      participant Bob
      participant Carol
      Alice -> Carol : hi
      Carol -> Alice : yo
      Alice <-- Carol : back
      @enduml
      """
    When it is laid out
    Then message 1's label is aligned right

  # T11: the reverse-defined 'back' stays at 44.39 while R-to-L 'yo' goes to 112.75
  @renderer
  Scenario: sequenceMessageAlign first counts a reverse-defined arrow from the side it was written
    Given the diagram:
      """
      @startuml
      skinparam sequenceMessageAlign first
      participant Alice
      participant Bob
      participant Carol
      Alice -> Carol : hi
      Carol -> Alice : yo
      Alice <-- Carol : back
      @enduml
      """
    When it is laid out
    Then message 3's label is aligned left

  # T21: arrow y 104.48 -> 84.77, label y 98.67 -> 99.67
  @renderer
  Scenario: responseMessageBelowArrow puts a reverse-defined arrow's label below it
    Given the diagram:
      """
      @startuml
      skinparam responseMessageBelowArrow true
      Alice -> Bob : ask
      Alice <-- Bob : answer
      @enduml
      """
    When it is laid out
    Then message 2's label is drawn below its arrow

  # T104: 3 heads -> 2, canvas 159 -> 110 wide
  @renderer
  Scenario: hide unlinked drops a participant no message touches
    Given the diagram:
      """
      @startuml
      hide unlinked
      participant Alice
      participant Bob
      participant Idle
      Alice -> Bob : hi
      @enduml
      """
    When it is laid out
    Then the columns are, left to right: Alice, Bob

  # T59: 'hi' x 34.39 -> 71.74
  @renderer
  Scenario: defaultTextAlignment center centres message labels
    Given the diagram:
      """
      @startuml
      skinparam defaultTextAlignment center
      Alice -> Bob : hi
      Alice -> Bob : a longer line\nx
      @enduml
      """
    When it is laid out
    Then message 1's label is aligned center

  # ---------------------------------------------------------------- oracle

  # T2: canvas 150x162 -> 117x180, Bob x 99.42 -> 66.10
  @oracle
  Scenario: maxMessageSize wraps and pulls the columns together
    Given the diagram:
      """
      @startuml
      skinparam maxMessageSize 40
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 2 of 07-skinparam-and-style.md

  # T13 = T12: 'ok' at 97.71
  @oracle
  Scenario: skinparam is case-insensitive in keyword, key and value
    Given the diagram:
      """
      @startuml
      SKINPARAM SEQUENCEMESSAGEALIGN RIGHT
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 13 of 07-skinparam-and-style.md

  # T17: a nameless block with a nested block and a comment; 'ok' at 97.71
  @oracle
  Scenario: A nameless skinparam block flattens a nested block
    Given the diagram:
      """
      @startuml
      skinparam {
        sequence {
          ' a comment
          MessageAlign right
        }
      }
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output matches transcript 17 of 07-skinparam-and-style.md

  # T19 = T12
  @oracle
  Scenario: skinparamlocked acts as skinparam
    Given the diagram:
      """
      @startuml
      skinparamlocked sequenceMessageAlign right
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 19 of 07-skinparam-and-style.md

  # T21: arrow y 104.48 -> 84.77
  @oracle
  Scenario: responseMessageBelowArrow moves a reverse-defined arrow above its label
    Given the diagram:
      """
      @startuml
      skinparam responseMessageBelowArrow true
      Alice -> Bob : ask
      Alice <-- Bob : answer
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 21 of 07-skinparam-and-style.md

  # T22: canvas 150x162 -> 387x184 from the banner; heads at x 5 and 99.42 as in T1
  @oracle
  Scenario: ParticipantPadding moves no participant and draws a warning banner
    Given the diagram:
      """
      @startuml
      skinparam ParticipantPadding 40
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 22 of 07-skinparam-and-style.md

  # T27: everything +30 right, canvas 169 -> 229
  @oracle
  Scenario: BoxPadding adds room outside a box
    Given the diagram:
      """
      @startuml
      skinparam BoxPadding 30
      box "B1"
      participant Alice
      participant Bob
      end box
      participant Carol
      Alice -> Carol : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 27 of 07-skinparam-and-style.md

  # T33 = T32
  @oracle
  Scenario: lifelineStrategy solid changes nothing
    Given the diagram:
      """
      @startuml
      skinparam lifelineStrategy solid
      Alice -> Bob : go
      activate Bob
      Bob --> Alice : done
      deactivate Bob
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 33 of 07-skinparam-and-style.md

  # T35: canvas height 162 -> 123, 3-point arrowheads
  @oracle
  Scenario: style strictuml drops the footbox and opens the arrowheads
    Given the diagram:
      """
      @startuml
      skinparam style strictuml
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 35 of 07-skinparam-and-style.md

  # T36: participant-tail count 0
  @oracle
  Scenario: style strictuml overrides show footbox
    Given the diagram:
      """
      @startuml
      skinparam style strictuml
      show footbox
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 36 of 07-skinparam-and-style.md

  # T38: ref text x 78.59 as in T37
  @oracle
  Scenario: sequenceReferenceAlign changes nothing
    Given the diagram:
      """
      @startuml
      skinparam sequenceReferenceAlign right
      participant Alice
      participant Bob
      participant Carol
      Alice -> Carol : hi
      ref over Alice, Carol : x
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 38 of 07-skinparam-and-style.md

  # T42: Alice head 44.79x33.07 -> 84.79x73.07, text inset 7 -> 27
  @oracle
  Scenario: Padding pads every textual component
    Given the diagram:
      """
      @startuml
      skinparam Padding 20
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 42 of 07-skinparam-and-style.md

  # T55: participant boxes 114 wide
  @oracle
  Scenario: MinClassWidth widens every participant box
    Given the diagram:
      """
      @startuml
      skinparam MinClassWidth 100
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 55 of 07-skinparam-and-style.md

  # T63: rects become polygons; text x unchanged
  @oracle
  Scenario: handwritten jitters shapes without moving text
    Given the diagram:
      """
      @startuml
      skinparam handwritten true
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 63 of 07-skinparam-and-style.md

  # T65: every coordinate as in T1
  @oracle
  Scenario: monochrome changes colours only
    Given the diagram:
      """
      @startuml
      skinparam monochrome true
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 65 of 07-skinparam-and-style.md

  # T67: canvas 150x162 -> 300x324
  @oracle
  Scenario: dpi 192 doubles every coordinate
    Given the diagram:
      """
      @startuml
      skinparam dpi 192
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 67 of 07-skinparam-and-style.md

  # T69 = T67
  @oracle
  Scenario: scale 2 doubles every coordinate as dpi 192 does
    Given the diagram:
      """
      @startuml
      scale 2
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 69 of 07-skinparam-and-style.md

  # T73
  @oracle
  Scenario: scale 0 is refused
    Given the diagram:
      """
      @startuml
      scale 0
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle reports "Scale cannot be zero" on line 2

  # T80: geometry as in T1
  @oracle
  Scenario: An unknown skinparam key is accepted silently
    Given the diagram:
      """
      @startuml
      skinparam fooBarBaz 12
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0

  # T89: utxt names line 3
  @oracle
  Scenario: A skinparam with no value is refused
    Given the diagram:
      """
      @startuml
      skinparam maxMessageSize
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200

  # T91
  @oracle
  Scenario: A skinparam block written on one line is refused
    Given the diagram:
      """
      @startuml
      skinparam sequence { MessageAlign right }
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200

  # T92: utxt names line 2
  @oracle
  Scenario: An unterminated skinparam block is refused
    Given the diagram:
      """
      @startuml
      skinparam sequence {
        MessageAlign right
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200
    And the oracle reports a syntax error on line 2

  # T82: Alice head 44.79x33.07 -> 70.79x59.07
  @oracle
  Scenario: A style block is accepted in a sequence diagram and pads participants
    Given the diagram:
      """
      @startuml
      <style>
      sequenceDiagram {
        participant {
          Padding 20
        }
      }
      </style>
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 82 of 07-skinparam-and-style.md

  # T84: a second <style> closes the block
  @oracle
  Scenario: A style block may be closed by a second style tag
    Given the diagram:
      """
      @startuml
      <style>
      participant {
        Padding 20
      }
      <style>
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output matches transcript 84 of 07-skinparam-and-style.md

  # T85: utxt names line 2
  @oracle
  Scenario: A one-line style element is refused
    Given the diagram:
      """
      @startuml
      <style>participant { Padding 20 }</style>
      participant Alice
      participant Bob
      Alice -> Bob : hello world
      Bob --> Alice : ok
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 200

  # T94: canvas 110x130 -> 110x91
  @oracle
  Scenario: hide footbox drops the repeated participant boxes
    Given the diagram:
      """
      @startuml
      hide footbox
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 94 of 07-skinparam-and-style.md

  # T96
  @oracle
  Scenario: footbox off hides the footbox
    Given the diagram:
      """
      @startuml
      footbox off
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 96 of 07-skinparam-and-style.md

  # T98: NullPointerException in CommandFootbox, then data-diagram-type CLASS
  @oracle
  Scenario: A bare footbox line reclassifies the diagram as a class diagram
    Given the diagram:
      """
      @startuml
      footbox
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 98 of 07-skinparam-and-style.md

  # T99
  @oracle
  Scenario: hidefootbox with no space hides the footbox
    Given the diagram:
      """
      @startuml
      hidefootbox
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 99 of 07-skinparam-and-style.md

  # T100
  @oracle
  Scenario: skinparam footbox hide hides the footbox
    Given the diagram:
      """
      @startuml
      skinparam footbox hide
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 100 of 07-skinparam-and-style.md

  # T104
  @oracle
  Scenario: hide unlinked drops the participant nobody talks to
    Given the diagram:
      """
      @startuml
      hide unlinked
      participant Alice
      participant Bob
      participant Idle
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle draws, left to right: Alice, Bob

  # T107
  @oracle
  Scenario: hide unlinked applies from the last line of the source
    Given the diagram:
      """
      @startuml
      participant Alice
      participant Bob
      participant Idle
      Alice -> Bob : hi
      hide unlinked
      @enduml
      """
    When it is run through the oracle
    Then the oracle draws, left to right: Alice, Bob

  # T109: canvas 113x168 -> 110x130
  @oracle
  Scenario: hide stereotype removes the stereotype line from the head
    Given the diagram:
      """
      @startuml
      hide stereotype
      participant Alice <<Svc>>
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 109 of 07-skinparam-and-style.md

  # T113: data-diagram-type CLASS
  @oracle
  Scenario: hide of an unknown portion reclassifies the diagram as a class diagram
    Given the diagram:
      """
      @startuml
      hide foo
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
    And the oracle's output matches transcript 113 of 07-skinparam-and-style.md

  # T115: canvas 110x130 -> 115x138, no classed groups
  @oracle
  Scenario: pragma teoz true switches the layout engine
    Given the diagram:
      """
      @startuml
      !pragma teoz true
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 115 of 07-skinparam-and-style.md

  # T117 = T115
  @oracle
  Scenario: pragma teoz with no value turns teoz on
    Given the diagram:
      """
      @startuml
      !pragma teoz
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 117 of 07-skinparam-and-style.md

  # T120: 296x170 -> 245x170
  @oracle
  Scenario: pragma sequence_message_span narrows a teoz diagram
    Given the diagram:
      """
      @startuml
      !pragma teoz true
      !pragma sequence_message_span true
      Alice -> Bob : hi
      Bob -> Carol : a much longer label here
      @enduml
      """
    When it is run through the oracle
    Then the oracle's output matches transcript 120 of 07-skinparam-and-style.md

  # ---------------------------------------------------------------- unmeasured

  # Open question 7: no probe ordered two values
  @renderer @unmeasured
  Scenario: A later skinparam value replaces an earlier one
    Given the diagram:
      """
      @startuml
      skinparam maxMessageSize 40
      skinparam maxMessageSize 400
      Alice -> Bob : hello world
      @enduml
      """
    When it is laid out
    Then message 1's label is drawn on 1 lines

  # Open question 8: COMMENT_SINGLE_LINE admits /' ... '/ inside a block
  @oracle @unmeasured
  Scenario: A block comment on one line is accepted inside a skinparam block
    Given the diagram:
      """
      @startuml
      skinparam sequence {
        /' a comment '/
        MessageAlign right
      }
      Alice -> Bob : hi
      @enduml
      """
    When it is run through the oracle
    Then the oracle exits 0
