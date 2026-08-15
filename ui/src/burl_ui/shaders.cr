require "raylib-cr"

module Burl
  module UI
    # Opt-in GPU effects: `BURL_UI_SHADER=fire|fire-full|fire-frame|frost-frame`.
    #
    # A prototype for ticket #5 (a theme system), shaped as *a shader
    # hook that currently has some shaders in it* rather than as a fire
    # feature. Two shapes, and the second is the interesting one:
    #
    #   fire / fire-full  -- a post-process pass over the whole frame.
    #   fire-frame /      -- the window itself becomes the effect: burl
    #   frost-frame          is drawn inset, the border band around it
    #                        holds the effect, and everything the effect
    #                        does not paint is *transparent*, so there is
    #                        no rectangular window edge at all.
    #
    # ## The frame shape, and what it costs
    #
    # A frame effect needs three things the ordinary window does not:
    # `WindowUndecorated` (the WM's title bar and border are the WM's,
    # and no shader in this process can reach them -- so the only way to
    # burn them is to not have them), `WindowTransparent` (an ARGB
    # framebuffer, so unpainted band pixels show the desktop rather than
    # black), and a compositor running. On this machine the WM is Mutter,
    # which composites; on a bare WM with no compositor the band comes
    # out black and the illusion is gone.
    #
    # Losing the decorations means losing what the WM did with them:
    # dragging, resizing, snapping, and the close button. A real feature
    # has to put those back (burl's own footer is the obvious title bar).
    # This prototype does not, deliberately -- it exists to answer "does
    # the frame illusion work", and inheriting window management is a
    # much bigger question that should not ride along on the answer.
    #
    # ## Why the app does not have to know
    #
    # The window is `content + 2 * INSET` pixels, and burl draws into an
    # offscreen target of exactly the content size, which is then blitted
    # inset. Two lines make that invisible to everything else: `App`
    # subtracts the inset when it reads the window size
    # (`#recompute_layout!`), and `Raylib.set_mouse_offset` shifts every
    # pointer coordinate by the same amount, so all the existing hit
    # tests -- tree rows, the body caret, the CONTEXT column, Nuklear's
    # own -- keep working with no changes at all.
    #
    # ## Why the clock is a frame count
    #
    # `frame`, not `GetTime()`. `ui/spec/render/golden/` holds 86
    # pixel-exact frames and a scenario captures a specific one
    # (`BURL_UI_SCREENSHOT_FRAMES`), so a frame-derived animation stays
    # exactly as reproducible as everything else burl draws. A wall-clock
    # uniform would put every effect here permanently out of the
    # harness's reach.
    #
    # ## Off unless asked for
    #
    # With no `BURL_UI_SHADER`, `.load` returns nil, `ui.cr` takes the
    # branch it always took, and not one pixel of the default app
    # changes -- which is what keeps those 86 goldens valid.
    module Shaders
      extend self

      # How wide the effect band is, in pixels, for the frame shapes.
      # Wide enough for a flame to have shape, narrow enough that the
      # window does not become mostly border.
      INSET = 56

      # Set by `.load` and read by `App#recompute_layout!`, which is the
      # one place the app asks how big it is. A module-level value rather
      # than a parameter threaded through `App`'s constructor because it
      # is a property of *this process's window*, decided before the app
      # exists and never changing afterwards -- the same shape as the
      # font, which is also loaded once and read from everywhere.
      class_getter window_inset : Int32 = 0

      # raylib's desktop GL 3.3 path. `texture0`/`colDiffuse`/
      # `fragTexCoord`/`finalColor` are raylib's own default
      # fragment-shader contract, not invented here.
      COMMON = <<-GLSL
        #version 330
        in vec2 fragTexCoord;
        in vec4 fragColor;
        out vec4 finalColor;

        uniform sampler2D texture0;
        uniform vec4 colDiffuse;
        uniform float frame;      // frames since launch, not seconds
        uniform vec2 resolution;
        uniform float inset;      // border band, in pixels (0 = whole window)
        uniform float fullscreen; // overlay shapes only

        float hash(vec2 p) {
          return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
        }

        float noise(vec2 p) {
          vec2 i = floor(p);
          vec2 f = fract(p);
          vec2 u = f * f * (3.0 - 2.0 * f);
          return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
                     mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
        }

        float fbm(vec2 p) {
          float v = 0.0;
          float a = 0.5;
          for (int i = 0; i < 5; i++) {
            v += a * noise(p);
            p *= 2.0;
            a *= 0.5;
          }
          return v;
        }

        // Pixels from the nearest window edge. The band's own coordinate:
        // everything the frame shapes do is a function of this and of
        // position along the edge.
        float edge_px(vec2 uv) {
          vec2 px = uv * resolution;
          return min(min(px.x, resolution.x - px.x), min(px.y, resolution.y - px.y));
        }
        GLSL

      # Flame columns rising in the band, not a particle system: the
      # tongues are a vertical-scrolling noise field sampled in a
      # coordinate that runs *along* the border, so the same shader
      # produces flames climbing the sides and rolling across the top
      # and bottom without four special cases.
      #
      # Alpha is the whole point of the frame shape. Everything outside a
      # flame is `vec4(0)`, and with a transparent framebuffer that is
      # the desktop -- which is what removes the rectangular window edge
      # and leaves fire apparently floating around the app.
      FIRE_FRAME = COMMON + <<-GLSL
        void main() {
          vec2 uv = fragTexCoord;
          float t = frame / 60.0;
          float d = edge_px(uv);

          // Inside the app: draw nothing at all and let the blit that
          // already happened show through untouched.
          if (d > inset) { finalColor = vec4(0.0); return; }

          // How far into the band, 0 at the outer edge and 1 against
          // the app -- flames are rooted at the app and reach outward,
          // which is what makes the app look like the thing on fire
          // rather than a hole in a fire.
          float into = clamp(d / inset, 0.0, 1.0);

          // A coordinate that runs along the border. Using the larger of
          // the two axes keeps it continuous around the corners instead
          // of shearing there.
          vec2 px = uv * resolution;
          float along = (px.x + px.y) * 0.02;

          float n = fbm(vec2(along * 2.2, into * 3.0 - t * 2.3));
          n *= fbm(vec2(along * 5.0 + t * 0.4, into * 6.0 - t * 3.4));

          // Tongues: hot at the root, thinning outward, with a hard
          // enough threshold to read as flame rather than as glow.
          float reach = 1.0 - pow(1.0 - into, 0.65);
          float heat = smoothstep(0.06, 0.34, n * (0.15 + 1.7 * reach));

          vec3 flame = mix(vec3(0.45, 0.03, 0.0), vec3(1.0, 0.36, 0.02),
                           smoothstep(0.0, 0.55, heat));
          flame = mix(flame, vec3(1.0, 0.92, 0.55), smoothstep(0.65, 1.0, heat));
          finalColor = vec4(flame, heat);
        }
        GLSL

      # Ice accreting inward from the window's edge.
      #
      # The animation is *growth*, not motion: a coverage threshold
      # creeps in over time and the crystal field itself barely moves, so
      # what the eye reads is frost forming rather than something
      # flowing. It settles rather than looping, which is the honest
      # behaviour for accretion -- and, unlike the flames, it is legible
      # as a still frame, which matters for a screenshot.
      #
      # Crystals are cell noise with a hard threshold: sharp facets and
      # flat interiors, the opposite of the fire shader's soft ramp.
      FROST_FRAME = COMMON + <<-GLSL
        void main() {
          vec2 uv = fragTexCoord;
          float t = frame / 60.0;
          float d = edge_px(uv);
          if (d > inset) { finalColor = vec4(0.0); return; }

          float into = clamp(d / inset, 0.0, 1.0);
          vec2 px = uv * resolution;

          // Six-fold-ish facets: fold the sampling coordinate so the
          // crystal field has directions in it rather than being blobs.
          vec2 c = px * 0.055;
          vec2 folded = vec2(c.x + c.y * 0.5, c.y * 0.866);
          float crystal = fbm(folded * 1.6);
          crystal += 0.5 * fbm(folded * 4.3 + 11.0);
          // Facet edges: the derivative-ish ridge of the field, which is
          // what gives ice its lines instead of its lumps.
          float facet = 1.0 - abs(crystal - 0.62) * 5.2;

          // Growth: coverage advances from the outer edge inward and
          // then stops, with the crystal field's own value deciding
          // which parts freeze first -- so it accretes unevenly, the way
          // frost does, rather than sweeping like a wipe.
          float grown = clamp(t * 0.22, 0.0, 1.0);
          float front = smoothstep(grown + 0.10, grown - 0.10, 1.0 - into);
          float ice = clamp(facet, 0.0, 1.0) * front;
          ice = smoothstep(0.18, 0.72, ice);

          // Rime toward the outside, clear blue ice at the growing tips.
          vec3 frost = mix(vec3(0.42, 0.62, 0.78), vec3(0.86, 0.95, 1.0),
                           smoothstep(0.2, 0.9, ice));
          finalColor = vec4(frost, ice * 0.95);
        }
        GLSL

      # The overlay shape (`fire` / `fire-full`) kept from the first
      # prototype: burns the frame burl already has rather than replacing
      # it, so it needs no undecorated window, no transparency and no
      # compositor. It is the fallback answer on a machine that cannot
      # do the frame shape.
      FIRE_OVERLAY = COMMON + <<-GLSL
        void main() {
          vec2 uv = fragTexCoord;
          float t = frame / 60.0;
          float n = fbm(vec2(uv.x * 5.0, uv.y * 3.0 - t * 1.7));
          n = n * fbm(vec2(uv.x * 11.0 + t * 0.3, uv.y * 7.0 - t * 2.6));

          float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
          float mask = mix(1.0 - smoothstep(0.0, 0.16, edge), 1.0, fullscreen);
          // `#present` flips the target, so uv.y = 1 is the top of the
          // window -- checked by rendering it, not reasoned about: the
          // first version had every flame pouring down from the ceiling.
          float rise = pow(1.0 - uv.y, 1.6);
          float heat = smoothstep(0.05, 0.40, n * mask * (0.30 + 1.55 * rise));
          heat *= mix(1.0, 0.85, fullscreen);

          vec3 flame = mix(vec3(0.20, 0.02, 0.0), vec3(1.0, 0.36, 0.02),
                           smoothstep(0.0, 0.55, heat));
          flame = mix(flame, vec3(1.0, 0.90, 0.50), smoothstep(0.62, 1.0, heat));
          vec4 src = texture(texture0, fragTexCoord) * colDiffuse;
          finalColor = vec4(mix(src.rgb, flame, clamp(heat * 1.15, 0.0, 1.0)), src.a);
        }
        GLSL

      # One loaded effect: the shader, the offscreen target the app is
      # drawn into, and the uniform locations looked up once.
      class Effect
        def initialize(@shader : Raylib::Shader, @inset : Int32, @fullscreen : Float32)
          @frame_loc = Raylib.get_shader_location(@shader, "frame")
          @resolution_loc = Raylib.get_shader_location(@shader, "resolution")
          @inset_loc = Raylib.get_shader_location(@shader, "inset")
          @fullscreen_loc = Raylib.get_shader_location(@shader, "fullscreen")
          @target = Raylib.load_render_texture(content_w, content_h)
        end

        # Draws one frame. The block draws the app exactly as it would
        # have drawn it to the screen; this only changes where those
        # pixels land first and what happens to them afterwards.
        def frame(frame_number : Int32, background : Raylib::Color, &) : Nil
          resize_target_if_needed
          Raylib.begin_texture_mode(@target)
          # A frame effect wants the app's own background inside the
          # content rect and *nothing* in the band, so the window is
          # cleared to a fully transparent colour and only the blit puts
          # opaque pixels down.
          Raylib.clear_background(background)
          yield
          Raylib.end_texture_mode

          Raylib.begin_drawing
          Raylib.clear_background(@inset.zero? ? background : Raylib::BLANK)
          set_uniforms(frame_number)
          if @inset.zero?
            # Overlay shape: the whole frame goes through the shader.
            Raylib.begin_shader_mode(@shader)
            blit(0, 0)
            Raylib.end_shader_mode
          else
            # Frame shape: the app is drawn untouched and inset, then the
            # effect is drawn over the whole window as an alpha layer.
            # Two draws rather than one shader that has to reproduce the
            # blit, so the app's pixels are never resampled -- text that
            # went through a shader's own texture fetch would soften, and
            # this app is mostly 14px text.
            blit(@inset, @inset)
            Raylib.begin_shader_mode(@shader)
            band
            Raylib.end_shader_mode
          end
          Raylib.end_drawing
        end

        def unload : Nil
          Raylib.unload_render_texture(@target)
          Raylib.unload_shader(@shader)
        end

        private def content_w : Int32
          {Raylib.get_screen_width - @inset * 2, 1}.max
        end

        private def content_h : Int32
          {Raylib.get_screen_height - @inset * 2, 1}.max
        end

        # A render texture is stored bottom-up, so it is drawn through a
        # source rectangle with a negative height -- raylib's own
        # documented idiom.
        private def blit(x : Int32, y : Int32) : Nil
          texture = @target.texture
          source = Raylib::Rectangle.new(x: 0.0_f32, y: 0.0_f32,
            width: texture.width.to_f32, height: -texture.height.to_f32)
          Raylib.draw_texture_rec(texture, source,
            Raylib::Vector2.new(x: x.to_f32, y: y.to_f32), Raylib::WHITE)
        end

        # The full-window quad the band shader runs over. It is the app
        # texture again, stretched -- deliberately, and it does not
        # matter what it contains: the frame shaders never sample
        # `texture0`, they only need a quad with well-defined
        # `fragTexCoord` from (0,0) to (1,1) to compute the band from.
        private def band : Nil
          texture = @target.texture
          source = Raylib::Rectangle.new(x: 0.0_f32, y: 0.0_f32,
            width: texture.width.to_f32, height: texture.height.to_f32)
          dest = Raylib::Rectangle.new(x: 0.0_f32, y: 0.0_f32,
            width: Raylib.get_screen_width.to_f32, height: Raylib.get_screen_height.to_f32)
          Raylib.draw_texture_pro(texture, source, dest,
            Raylib::Vector2.new(x: 0.0_f32, y: 0.0_f32), 0.0_f32, Raylib::WHITE)
        end

        private def set_uniforms(frame_number : Int32) : Nil
          f = frame_number.to_f32
          Raylib.set_shader_value(@shader, @frame_loc, pointerof(f),
            Raylib::ShaderUniformDataType::Float.to_i)
          res = StaticArray[Raylib.get_screen_width.to_f32, Raylib.get_screen_height.to_f32]
          Raylib.set_shader_value(@shader, @resolution_loc, res.to_unsafe.as(Void*),
            Raylib::ShaderUniformDataType::Vec2.to_i)
          ins = @inset.to_f32
          Raylib.set_shader_value(@shader, @inset_loc, pointerof(ins),
            Raylib::ShaderUniformDataType::Float.to_i)
          full = @fullscreen
          Raylib.set_shader_value(@shader, @fullscreen_loc, pointerof(full),
            Raylib::ShaderUniformDataType::Float.to_i)
        end

        # The window is resizable, and a render texture is a fixed-size
        # framebuffer: without this a resized window composites a stale,
        # wrongly-scaled frame.
        private def resize_target_if_needed : Nil
          return if @target.texture.width == content_w && @target.texture.height == content_h
          Raylib.unload_render_texture(@target)
          @target = Raylib.load_render_texture(content_w, content_h)
        end
      end

      # Dragging an undecorated window by its own effect band.
      #
      # This is the first thing a frame effect *takes away* and has to
      # give back: with `WindowUndecorated` there is no title bar, and
      # the WM's drag, snap and close all went with it. The band is the
      # natural replacement -- it is exactly the strip of window that is
      # not the app, which is what a title bar is -- so the flames are
      # the handle.
      #
      # Still missing, and worth naming rather than discovering: resize
      # (a corner grab in the band), snapping, and a close affordance
      # (`F10 > Quit` still works, and is currently the only way out).
      #
      # The arithmetic is raylib's own recipe for this: move the window
      # by however far the pointer has moved *inside* it since the grab.
      # After each move the pointer sits back at the grab point in window
      # coordinates, so the delta is re-measured from the same origin
      # every frame rather than accumulating drift. `SetMouseOffset` is
      # already shifting both readings by the same inset, so it cancels
      # out of the subtraction and none of this has to know about it.
      class Drag
        def initialize(@inset : Int32)
          @dragging = false
          @grab_x = 0
          @grab_y = 0
        end

        # True while a drag owns the pointer.
        def update : Bool
          mx = Raylib.get_mouse_x
          my = Raylib.get_mouse_y
          # The band is everything outside the app's own content rect,
          # which after the mouse offset is exactly "negative, or past
          # the far edge" -- no separate geometry to keep in step.
          content_w = Raylib.get_screen_width - @inset * 2
          content_h = Raylib.get_screen_height - @inset * 2
          in_band = mx < 0 || my < 0 || mx >= content_w || my >= content_h

          if Raylib::MouseButton::Left.pressed? && in_band
            @dragging = true
            @grab_x = mx
            @grab_y = my
          end
          @dragging = false unless Raylib::MouseButton::Left.down?
          return false unless @dragging

          pos = Raylib.get_window_position
          Raylib.set_window_position((pos.x + (mx - @grab_x)).to_i,
            (pos.y + (my - @grab_y)).to_i)
          true
        end
      end

      # A drag handler for a frame effect, or nil for the shapes that
      # keep the window manager's own decorations.
      def drag_handler : Drag?
        @@window_inset.zero? ? nil : Drag.new(@@window_inset)
      end

      # Does this effect name need an undecorated, transparent window?
      # Read by `ui.cr` *before* `InitWindow`, because both flags are
      # `SetConfigFlags` decisions that cannot be taken afterwards.
      def frame_shape?(name : String?) : Bool
        name == "fire-frame" || name == "frost-frame"
      end

      # An unknown name is a warning and no effect rather than a refusal
      # to start: this is a display preference, and a typo in it should
      # not stop someone opening their notes.
      def load(name : String?) : Effect?
        return nil unless name
        source, inset, fullscreen = case name
                                    when "fire"        then {FIRE_OVERLAY, 0, 0.0_f32}
                                    when "fire-full"   then {FIRE_OVERLAY, 0, 1.0_f32}
                                    when "fire-frame"  then {FIRE_FRAME, INSET, 0.0_f32}
                                    when "frost-frame" then {FROST_FRAME, INSET, 0.0_f32}
                                    else
                                      STDERR.puts "burl: unknown BURL_UI_SHADER #{name.inspect} " \
                                                  "(known: fire, fire-full, fire-frame, frost-frame)"
                                      return nil
                                    end

        shader = Raylib.load_shader_from_memory(Pointer(UInt8).null, source)
        # raylib reports a failed compile by logging and handing back the
        # default shader; check rather than trust, since a silently
        # unshaded frame looks like the flag not working.
        unless Raylib.shader_valid?(shader)
          STDERR.puts "burl: the #{name} shader failed to compile; drawing without it"
          return nil
        end
        @@window_inset = inset
        # Every mouse coordinate shifts with the app, so no hit test in
        # the whole codebase has to know it moved.
        Raylib.set_mouse_offset(-inset, -inset) unless inset.zero?
        Effect.new(shader, inset, fullscreen)
      end
    end
  end
end
