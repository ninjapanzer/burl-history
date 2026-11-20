require "./app"

module Burl
  module UI
    # Plan 285 HARNESSPOINTER: raylib's pointer in a harness run.
    #
    # Unpinned, raylib's mouse at screenshot time is wherever Xvfb's
    # screen-centre pointer lands in the window, which depends on the
    # window and screen sizes and on event timing (285 measured it). Most
    # hover reads go straight to raylib (`Raylib.get_mouse_*`, about 45 of
    # them), so only a pin of raylib's own pointer reaches them all. A
    # harness run pins it at the top of every frame, before input is read:
    # at `mouse-at:x:y` when a step set one, else off the window, so no
    # frame hovers anything by accident.
    class App
      # Off the window: no surface is under it.
      HARNESS_POINTER_OFF = {-1, -1}

      # The step's pointer, window coordinates; nil for the default.
      @harness_pointer : {Int32, Int32}? = nil

      # Raylib's pointer on the photographed frame, for the manifest.
      @photographed_pointer : {Int32, Int32}? = nil

      # Called each frame from `ui.cr`, in a harness run only, but pins
      # only when the target changes, and never before frame 2.
      #
      # Not every frame: raylib's `SetMousePosition` sets the previous
      # position to the new one, so a frame it runs on has a mouse delta of
      # 0, and burl reads the delta (`Composite`'s repaint decision, the
      # bars' reveal). A pin each frame changed 51 frames whose pointer was
      # exactly where it pinned (plan 285, arm A). Not frame 1: Xvfb's
      # pointer entering the window moves it after a pin made earlier
      # (attempt (b) above).
      @last_pinned : {Int32, Int32}? = nil

      def pin_harness_pointer! : Nil
        return if @frame < PIN_FROM_FRAME
        target = @harness_pointer || harness_pointer_default
        return if target == @last_pinned
        Raylib.set_mouse_position(target[0], target[1]) # rule:harnesspointer
        @last_pinned = target
      end

      PIN_FROM_FRAME = 2

      def harness_pointer_default : {Int32, Int32}
        HARNESS_POINTER_OFF
      end

      # "mouse-at:x:y", or "mouse-at:off" for the default again.
      def mouse_at_step!(arg : String) : Nil
        if arg == "off"
          @harness_pointer = nil
        else
          x, y = arg.split(':').map(&.to_i)
          @harness_pointer = {x, y}
        end
      end

      # Everything the manifest reports about the photographed frame and
      # records at the screenshot: the body's text, and the pointer.
      def record_photographed! : Nil
        record_photographed_body!
        @photographed_pointer = {Raylib.get_mouse_x, Raylib.get_mouse_y}
      end

      def photographed_pointer : {Int32, Int32}?
        @photographed_pointer
      end
    end
  end
end
