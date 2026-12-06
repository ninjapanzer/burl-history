require "./app"
require "./ground"

# PROTOTYPE, not for merge: text that adapts (plan 1857, the text-that-adapts
# review, option (a)). Text drawn over a ground is drawn by a program that
# runs the ground's own source at the letter's pixel and moves the letter's
# ink toward black (or, failing that, white) just far enough to keep its
# plain-page contrast, capped at 4.5:1. The ground itself is drawn as before.
module Burl
  module UI
    module Ground
      def self.adapted_text(source : String) : String?
        outs = source.scan(OUT_VEC4).map(&.[1])
        return unless outs.size == 1
        out = outs.first
        s = source.gsub(/\bfragTexCoord\b/, "burl_ground_uv")
        s = s.sub(/^[ \t]*in[ \t]+vec2[ \t]+burl_ground_uv[ \t]*;/m, "vec2 burl_ground_uv;")
        s = s.sub(OUT_VEC4) { "vec4 #{out};" }
        lines = s.lines(chomp: false)
        rename = "#define main burl_ground_main\n"
        if version = lines.index(&.lstrip.starts_with?("#version"))
          lines.insert(version + 1, rename)
          s = lines.join
        else
          s = rename + s
        end
        s += "\n" unless s.ends_with?('\n')
        s += "in vec4 fragColor;\n" unless s =~ /\bin[ \t]+vec4[ \t]+fragColor\b/
        s += "uniform sampler2D texture0;\n" unless s =~ /\bsampler2D[ \t]+texture0\b/
        s += "uniform vec4 colDiffuse;\n" unless s =~ /\bvec4[ \t]+colDiffuse\b/
        s + <<-GLSL
        #undef main
        in vec2 fragTexCoord;
        out vec4 burl_text_out;
        uniform vec4 burl_pane;
        uniform float burl_target_h;
        uniform vec4 burl_fill;
        uniform float burl_cap;
        vec3 burl_t_lin(vec3 c) { c = clamp(c, 0.0, 1.0); return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c)); }
        vec3 burl_t_srgb(vec3 c) { c = max(c, 0.0); return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c)); }
        float burl_t_lum(vec3 l) { return dot(l, vec3(0.2126, 0.7152, 0.0722)); }
        float burl_t_contrast(float a, float b) { return (max(a, b) + 0.05) / (min(a, b) + 0.05); }
        void main() {
            vec4 glyph = texture(texture0, fragTexCoord) * colDiffuse * fragColor;
            burl_ground_uv = vec2((gl_FragCoord.x - burl_pane.x) / burl_pane.z,
                                  ((burl_target_h - gl_FragCoord.y) - burl_pane.y) / burl_pane.w);
            burl_ground_main();
            float lg = burl_t_lum(burl_t_lin(#{out}.rgb));
            vec3 ink = burl_t_lin(fragColor.rgb);
            float li = burl_t_lum(ink);
            float lf = burl_t_lum(burl_t_lin(burl_fill.rgb));
            float target = min(burl_cap, burl_t_contrast(li, lf));
            vec3 c = ink;
            if (burl_t_contrast(li, lg) < target) {
                float dark = (lg + 0.05) / target - 0.05;
                float light = target * (lg + 0.05) - 0.05;
                if (dark >= 0.0) c = ink * (dark / max(li, 1e-4));
                else if (light <= 1.0) c = mix(ink, vec3(1.0), clamp((light - li) / max(1.0 - li, 1e-4), 0.0, 1.0));
                else c = lg > 0.18 ? vec3(0.0) : vec3(1.0);
            }
            burl_text_out = vec4(burl_t_srgb(c), glyph.a);
        }

        GLSL
      end
    end

    class App
      @adapt_locs = {} of LibC::UInt => StaticArray(Int32, 4)

      private def text_adapt_shader(name : String) : Raylib::Shader?
        return nil unless shader_icons_enabled?
        source = @shader_sources[name]? || return
        adapted = Ground.adapted_text(source) || return
        @shader_cache.entry("#{name}#adapt", adapted).shader
      end

      # Draws `text` through the adapt program when (x, y) lies in a ground
      # painted this frame. True when it drew.
      private def adapt_draw(text : String, x : Float32, y : Int32, size : Int32, color : Raylib::Color,
                             face : Fonts::Face) : Bool
        hit = @drawn_grounds.map(&.split).find do |g|
          g.size == 6 && x >= g[2].to_i && x < g[2].to_i + g[4].to_i && y >= g[3].to_i && y < g[3].to_i + g[5].to_i
        end
        return false unless hit
        shader = text_adapt_shader(hit[1]) || return false
        gx, gy, gw, gh = hit[2].to_f32, hit[3].to_f32, hit[4].to_f32, hit[5].to_f32
        RLGL.draw_render_batch_active
        Raylib.begin_shader_mode(shader)
        pending = PendingIcon.new(shader, hit[1], gx, gy, gw, gh, 0f32, 0f32, Palette.text, Palette.background)
        push_icon_uniforms(pending, @frame.to_f32, @elapsed.to_f32)
        locs = (@adapt_locs[shader.id] ||= StaticArray[
          Raylib.get_shader_location(shader, "burl_pane"),
          Raylib.get_shader_location(shader, "burl_target_h"),
          Raylib.get_shader_location(shader, "burl_fill"),
          Raylib.get_shader_location(shader, "burl_cap"),
        ])
        pane = StaticArray[gx, gy, gw, gh]
        target_h = Raylib.get_screen_height.to_f32
        fill = color_vec4(Palette.background)
        cap = 4.5f32
        vec4 = Raylib::ShaderUniformDataType::Vec4.to_i
        float = Raylib::ShaderUniformDataType::Float.to_i
        Raylib.set_shader_value(shader, locs[0], pane.to_unsafe.as(Void*), vec4)
        Raylib.set_shader_value(shader, locs[1], pointerof(target_h), float)
        Raylib.set_shader_value(shader, locs[2], fill.to_unsafe.as(Void*), vec4)
        Raylib.set_shader_value(shader, locs[3], pointerof(cap), float)
        @faces.draw(text, x, y, size, color, face)
        RLGL.draw_render_batch_active
        Raylib.end_shader_mode
        true
      end
    end
  end
end
