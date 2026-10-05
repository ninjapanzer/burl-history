require "./message"

module PlantUML::Render
  # A message to or from a diagram edge, `[` on the left and `]` on the
  # right (§8.6, `CommunicationExoTile`). It is drawn exactly as a
  # message between two lifelines, with the edge standing in for one of
  # them, so the tip and shaft offsets are `MessageTile`'s. Measured on
  # 1.2026.3 / 208af3a, 2026-10-05:
  #
  # - the edge end is the diagram's border, whatever set it (`[-> A :
  #   in`: the shaft from 10, the canvas margin; `[<- A : back`: the tip
  #   at 11, the shaft from 15);
  # - a left edge holds the participant's lifeline W = label + 24 right
  #   of body x 0, so a found message pushes the whole diagram right
  #   (T51: 35.388 = 11.388 + 24);
  # - a right edge adds no constraint; its far end is C + W, which grows
  #   the canvas when it passes the last head (`A ->] : out`: the tip at
  #   64.065 = 21.473 + 44.592 - 2).
  class ExoMessageTile < MessageTile
    def left_edge? : Bool
      {@message.from, @message.to}.any?(&.starts_with?('['))
    end

    def participant : String
      {@message.from, @message.to}.find { |e| !e.starts_with?('[') && !e.starts_with?(']') } ||
        raise Refused.new("a message between two edges", @message.line_number)
    end

    def width(ctx : Context) : Float64
      (label(ctx).try(&.width(ctx)) || 0.0) + ARROW_PADDING_X
    end

    def constrain(ctx : Context, x : XSolver) : Nil
      x.at_least_origin(ctx.column(participant).index, XSolver::Anchor::Centre, width(ctx)) if left_edge?
    end

    def extent(ctx : Context) : {Float64, Float64}?
      return nil if left_edge?
      c = ctx.column(participant).centre
      {c, c + width(ctx)}
    end

    def end_x(layout : Layout, id : String) : Float64
      return layout.left_border if id.starts_with?('[')
      return layout.right_border if id.starts_with?(']')
      super
    end
  end
end
