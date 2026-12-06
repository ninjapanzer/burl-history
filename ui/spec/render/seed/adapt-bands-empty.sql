-- PROTOTYPE, plan 1857 TEXT-ADAPT frame: a banded ground, no text, floor off.
INSERT INTO shaders (name, source) VALUES ('bands', '#version 330' || char(10) || 'in vec2 fragTexCoord;' || char(10) || 'out vec4 finalColor;' || char(10) || '// burl: for ground' || char(10) || '// PROTOTYPE: hard horizontal bands, dark and pale, for the text-that-adapts review.' || char(10) || 'void main() {' || char(10) || '    float b = mod(floor(fragTexCoord.y * 9.0), 2.0);' || char(10) || '    finalColor = vec4(mix(vec3(0.96, 0.95, 0.90), vec3(0.08, 0.10, 0.22), b), 1.0);' || char(10) || '}' || char(10))
INSERT INTO bindings (region, shader) VALUES ('body', 'bands')
DELETE FROM blocks WHERE note_id = (SELECT id FROM notes WHERE title = 'Getting started')
DELETE FROM links WHERE src_id = (SELECT id FROM notes WHERE title = 'Getting started')
UPDATE notes SET format = 'todotxt', body = '' WHERE title = 'Getting started'
